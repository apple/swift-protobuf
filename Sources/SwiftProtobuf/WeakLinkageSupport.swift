// Sources/SwiftProtobuf/WeakLinkageSupport.swift - Dynamic lookup for weak linkage
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Dynamic symbol resolution functions to support weak-linked protobuf modules.
///
// -----------------------------------------------------------------------------

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
@preconcurrency import Glibc
#elseif canImport(Musl)
@preconcurrency import Musl
#elseif canImport(Bionic)
@preconcurrency import Bionic
#endif

#if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
// Single-threaded WebAssembly (for example, Embedded Swift): there is nothing to synchronize.
#elseif canImport(Darwin)
private import _SwiftProtobufAtomics
#elseif canImport(Synchronization)
private import Synchronization
#endif

// These constants are equal to the `RTLD_DEFAULT` value from dlfcn.h on each
// platform. That C constant cannot be reliably referenced from Swift because
// Linux only defines it when `_GNU_SOURCE` is defined, so we repeat it here.
#if canImport(Darwin) || os(FreeBSD) || os(OpenBSD)
private var rtldDefault: UnsafeMutableRawPointer? { .init(bitPattern: -2) }
#elseif os(Android) && _pointerBitWidth(_32)
private var rtldDefault: UnsafeMutableRawPointer? { .init(bitPattern: UInt(0xFFFF_FFFF)) }
#elseif os(Linux) || os(Android)
private var rtldDefault: UnsafeMutableRawPointer? { .init(bitPattern: 0) }
#endif

/// A thread-safe cache for dynamic symbol lookups using `dlsym`.
package final class DynamicSymbolCache: @unchecked Sendable {
    package typealias SymbolProvider = @Sendable (String) -> UnsafeMutableRawPointer?

    private enum SymbolResult {
        case resolved(UnsafeMutableRawPointer)
        case missing
    }

    private static let defaultSymbolProvider: SymbolProvider = { symbolName in
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Bionic)
        return dlsym(rtldDefault, symbolName)
        #else
        return nil
        #endif
    }

    private let lock = Lock()
    private var cache = [String: SymbolResult]()
    private var symbolProvider: SymbolProvider = defaultSymbolProvider

    package static let shared = DynamicSymbolCache()

    func lookup(named symbolName: String) -> UnsafeMutableRawPointer? {
        lock.withLock {
            if let result = cache[symbolName] {
                switch result {
                case .resolved(let ptr):
                    return ptr
                case .missing:
                    return nil
                }
            }

            if let symbol = symbolProvider(symbolName) {
                cache[symbolName] = .resolved(symbol)
                return symbol
            } else {
                cache[symbolName] = .missing
                return nil
            }
        }
    }

    package var countForTesting: Int {
        lock.withLock { cache.count }
    }

    package func resetForTesting(symbolProvider: SymbolProvider? = nil) {
        lock.withLock {
            cache.removeAll()
            self.symbolProvider = symbolProvider ?? Self.defaultSymbolProvider
        }
    }
}

/// A per-schema lock-free cache for lazily resolved submessage and enum schemas.
///
/// Each 1-based `submessageIndex` maps to a single pointer slot (`index - 1`). Once resolved,
/// lookups perform an acquiring atomic load with no mutex acquisition or dictionary hashing.
/// Resolver closures are always invoked outside the shared write lock so mutually recursive
/// schemas cannot deadlock.
final class ResolvedSubschemaCache: @unchecked Sendable {
    private static let writeLock = Lock()

    private let count: Int
    private let retained: UnsafeMutablePointer<AnyObject?>

    #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
    // Single-threaded WebAssembly: `retained` needs no synchronization.
    #elseif canImport(Darwin)
    private let slots: UnsafeMutablePointer<UnsafeRawPointer?>
    #elseif canImport(Synchronization)
    private let slots: UnsafeMutablePointer<Atomic<UnsafeRawPointer?>>
    #endif

    init(count: Int) {
        precondition(count > 0)
        self.count = count
        self.retained = UnsafeMutablePointer<AnyObject?>.allocate(capacity: count)
        self.retained.initialize(repeating: nil, count: count)
        #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
        // Single-threaded WebAssembly: no atomic slots needed.
        #elseif canImport(Darwin)
        self.slots = UnsafeMutablePointer<UnsafeRawPointer?>.allocate(capacity: count)
        self.slots.initialize(repeating: nil, count: count)
        #elseif canImport(Synchronization)
        self.slots = UnsafeMutablePointer<Atomic<UnsafeRawPointer?>>.allocate(capacity: count)
        for i in 0..<count {
            (self.slots + i).initialize(to: Atomic(nil))
        }
        #endif
    }

    deinit {
        #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
        #elseif canImport(Darwin)
        slots.deinitialize(count: count)
        slots.deallocate()
        #elseif canImport(Synchronization)
        slots.deinitialize(count: count)
        slots.deallocate()
        #endif
        retained.deinitialize(count: count)
        retained.deallocate()
    }

    func messageSchema(at index: Int, resolve: () -> MessageSchema) -> MessageSchema {
        let slot = index - 1
        assert(slot >= 0 && slot < count, "Submessage index out of range")
        defer { withExtendedLifetime(self) {} }
        #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
        if let existing = retained[slot] {
            return unsafeDowncast(existing, to: MessageSchema.self)
        }
        let resolved = resolve()
        retained[slot] = resolved
        return resolved
        #elseif canImport(Darwin)
        if let ptr = _pb_atomic_load_acquire(UnsafePointer(slots + slot)) {
            return Unmanaged<MessageSchema>.fromOpaque(ptr).takeUnretainedValue()
        }
        return resolveAndStore(slot: slot, resolve: resolve)
        #elseif canImport(Synchronization)
        if let ptr = slots[slot].load(ordering: .acquiring) {
            return Unmanaged<MessageSchema>.fromOpaque(ptr).takeUnretainedValue()
        }
        return resolveAndStore(slot: slot, resolve: resolve)
        #else
        return resolveAndStore(slot: slot, resolve: resolve)
        #endif
    }

    func enumSchema(at index: Int, resolve: () -> EnumSchema) -> EnumSchema {
        let slot = index - 1
        assert(slot >= 0 && slot < count, "Enum index out of range")
        defer { withExtendedLifetime(self) {} }
        #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
        if let existing = retained[slot] {
            return unsafeDowncast(existing, to: EnumSchema.self)
        }
        let resolved = resolve()
        retained[slot] = resolved
        return resolved
        #elseif canImport(Darwin)
        if let ptr = _pb_atomic_load_acquire(UnsafePointer(slots + slot)) {
            return Unmanaged<EnumSchema>.fromOpaque(ptr).takeUnretainedValue()
        }
        return resolveAndStore(slot: slot, resolve: resolve)
        #elseif canImport(Synchronization)
        if let ptr = slots[slot].load(ordering: .acquiring) {
            return Unmanaged<EnumSchema>.fromOpaque(ptr).takeUnretainedValue()
        }
        return resolveAndStore(slot: slot, resolve: resolve)
        #else
        return resolveAndStore(slot: slot, resolve: resolve)
        #endif
    }

    @inline(never)
    private func resolveAndStore<T: AnyObject>(slot: Int, resolve: () -> T) -> T {
        // Resolve outside `writeLock` so mutually recursive schema initialization cannot deadlock.
        let resolved = resolve()
        return Self.writeLock.withLock {
            if let existing = retained[slot] {
                return unsafeDowncast(existing, to: T.self)
            }
            retained[slot] = resolved
            #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
            // Single-threaded WebAssembly: no atomic slots.
            #elseif canImport(Darwin)
            let ptr = UnsafeRawPointer(Unmanaged.passUnretained(resolved).toOpaque())
            _pb_atomic_store_release(slots + slot, ptr)
            #elseif canImport(Synchronization)
            let ptr = UnsafeRawPointer(Unmanaged.passUnretained(resolved).toOpaque())
            slots[slot].store(ptr, ordering: .releasing)
            #endif
            return resolved
        }
    }
}

extension MessageSchema {
    /// Resolves the message schema for a generated message type via its getter thunk,
    /// while retaining the concrete witness and map witness thunks when the nominal
    /// type's `.pb.o` object file is linked.
    @_spi(ForGeneratedCodeOnly)
    @inline(never)
    public static func resolveGenerated(
        getter: DynamicLookupThunk,
        witnessThunk: DynamicLookupThunk,
        mapWitnessThunk: DynamicMapWitnessThunk
    ) -> MessageSchema {
        // Packing `witnessThunk` and `mapWitnessThunk` into the stack tuple passed by
        // pointer to the indirect `getter` call prevents Function Signature Optimization
        // from stripping those parameters while `getter` writes the resolved schema to
        // offset 0 (`context.0`).
        var context: (MessageSchema?, DynamicLookupThunk, DynamicMapWitnessThunk) = (
            nil, witnessThunk, mapWitnessThunk
        )
        withUnsafeMutablePointer(to: &context) { pointer in
            getter(pointer)
        }
        return context.0!
    }

    /// Dynamically looks up a message schema based on the name of a generated
    /// accessor function.
    ///
    /// Returns nil if the symbol is not found (i.e., if it has been dropped by the
    /// linker).
    @_spi(ForGeneratedCodeOnly)
    public static func resolveLazy(named symbolName: String) -> MessageSchema? {
        guard let symbol = DynamicSymbolCache.shared.lookup(named: symbolName) else { return nil }
        let resolver = unsafeBitCast(symbol, to: DynamicLookupThunk.self)
        var schema: MessageSchema? = nil
        withUnsafeMutablePointer(to: &schema) { schemaPointer in resolver(schemaPointer) }
        return schema
    }

    /// Dynamically looks up a message witness function based on the name of a generated
    /// accessor function.
    ///
    /// Returns nil if the symbol is not found (i.e., if it has been dropped by the
    /// linker).
    @_spi(ForGeneratedCodeOnly)
    public static func resolveLazyWitness(named symbolName: StaticString) -> InvokeWitnessFunction? {
        guard symbolName.utf8CodeUnitCount > 0 else { return nil }
        let name = symbolName.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }
        guard let symbol = DynamicSymbolCache.shared.lookup(named: name) else { return nil }
        let resolver = unsafeBitCast(symbol, to: DynamicLookupThunk.self)
        var witness: InvokeWitnessFunction? = nil
        withUnsafeMutablePointer(to: &witness) { witnessPointer in resolver(witnessPointer) }
        return witness
    }

    /// Dynamically looks up a map witness function based on the name of a generated
    /// accessor function.
    ///
    /// Returns nil if the symbol is not found (i.e., if it has been dropped by the
    /// linker).
    @_spi(ForGeneratedCodeOnly)
    public static func resolveLazyMapWitness(
        named symbolName: String,
        keyKind: ProtobufMapKeyKind
    ) -> InvokeWitnessFunction? {
        guard let symbol = DynamicSymbolCache.shared.lookup(named: symbolName) else { return nil }
        let resolver = unsafeBitCast(symbol, to: DynamicMapWitnessThunk.self)
        var witness: InvokeWitnessFunction? = nil
        withUnsafeMutablePointer(to: &witness) { witnessPointer in
            resolver(keyKind.rawValue, witnessPointer)
        }
        return witness
    }

    /// Creates a message schema for a map entry with a lazily-resolved submessage value.
    @_spi(ForGeneratedCodeOnly)
    public static func forLazyMapEntry(
        schema: StaticString,
        keyKind: ProtobufMapKeyKind,
        mapWitnessNamed witnessSymbol: String,
        messageSchemaNamed schemaSymbol: String
    ) -> MessageSchema? {
        let resolvedSchema = resolveLazy(named: schemaSymbol)
        #if arch(wasm32) || hasFeature(Embedded)
        let invokeWitness: InvokeWitnessFunction?
        if let witness = resolveLazyMapWitness(named: witnessSymbol, keyKind: keyKind) {
            invokeWitness = witness
        } else if resolvedSchema != nil {
            preconditionFailure(
                "Missing map witness; implicit weak linkage fallbacks are not supported on this platform"
            )
        } else {
            invokeWitness = nil
        }
        #else
        let invokeWitness =
            resolveLazyMapWitness(named: witnessSymbol, keyKind: keyKind)
            ?? (resolvedSchema != nil
                ? SwiftProtobuf_ImplicitWeakMessage._protobuf_mapWitness(for: keyKind)
                : nil)
        #endif
        let cachedResult = resolvedSchema.map(SubmessageOrEnumSchema.message)
        return forMapEntry(
            schema: schema,
            invokeWitness: invokeWitness,
            submessageOrEnumResolver: { token in
                guard token.index == 1 else {
                    preconditionFailure("This should have been unreachable; this is a generator bug")
                }
                return cachedResult
            }
        )
    }

    /// Creates a message schema for a map entry with a lazily-resolved enum value.
    @_spi(ForGeneratedCodeOnly)
    public static func forLazyMapEntry(
        schema: StaticString,
        keyKind: ProtobufMapKeyKind,
        mapWitnessNamed witnessSymbol: String,
        enumSchemaNamed schemaSymbol: String
    ) -> MessageSchema? {
        let resolvedSchema = EnumSchema.resolveLazy(named: schemaSymbol)
        #if arch(wasm32) || hasFeature(Embedded)
        let invokeWitness: InvokeWitnessFunction?
        if let witness = resolveLazyMapWitness(named: witnessSymbol, keyKind: keyKind) {
            invokeWitness = witness
        } else if resolvedSchema != nil {
            preconditionFailure(
                "Missing map witness; implicit weak linkage fallbacks are not supported on this platform"
            )
        } else {
            invokeWitness = nil
        }
        #else
        let invokeWitness =
            resolveLazyMapWitness(named: witnessSymbol, keyKind: keyKind)
            ?? (resolvedSchema != nil
                ? SwiftProtobuf_ImplicitWeakEnum._protobuf_mapWitness(for: keyKind)
                : nil)
        #endif
        let cachedResult = resolvedSchema.map(SubmessageOrEnumSchema.enum)
        return forMapEntry(
            schema: schema,
            invokeWitness: invokeWitness,
            submessageOrEnumResolver: { token in
                guard token.index == 1 else {
                    preconditionFailure("This should have been unreachable; this is a generator bug")
                }
                return cachedResult
            }
        )
    }
}

extension EnumSchema {
    /// Resolves the enum schema for a generated enum type via its getter thunk,
    /// while retaining the concrete witness and map witness thunks when the nominal
    /// type's `.pb.o` object file is linked.
    @_spi(ForGeneratedCodeOnly)
    @inline(never)
    public static func resolveGenerated(
        getter: DynamicLookupThunk,
        witnessThunk: DynamicLookupThunk,
        mapWitnessThunk: DynamicMapWitnessThunk
    ) -> EnumSchema {
        // Packing `witnessThunk` and `mapWitnessThunk` into the stack tuple passed by
        // pointer to the indirect `getter` call prevents Function Signature Optimization
        // from stripping those parameters while `getter` writes the resolved schema to
        // offset 0 (`context.0`).
        var context: (EnumSchema?, DynamicLookupThunk, DynamicMapWitnessThunk) = (
            nil, witnessThunk, mapWitnessThunk
        )
        withUnsafeMutablePointer(to: &context) { pointer in
            getter(pointer)
        }
        return context.0!
    }

    /// Dynamically looks up an enum schema based on the name of a generated
    /// accessor function.
    ///
    /// Returns nil if the symbol is not found (i.e., if it has been dropped by the
    /// linker).
    @_spi(ForGeneratedCodeOnly)
    public static func resolveLazy(named symbolName: String) -> EnumSchema? {
        guard let symbol = DynamicSymbolCache.shared.lookup(named: symbolName) else { return nil }
        let resolver = unsafeBitCast(symbol, to: DynamicLookupThunk.self)
        var schema: EnumSchema? = nil
        withUnsafeMutablePointer(to: &schema) { schemaPointer in resolver(schemaPointer) }
        return schema
    }

    /// Dynamically looks up an enum witness function based on the name of a generated
    /// accessor function.
    ///
    /// Returns nil if the symbol is not found (i.e., if it has been dropped by the
    /// linker).
    @_spi(ForGeneratedCodeOnly)
    public static func resolveLazyWitness(named symbolName: StaticString) -> InvokeWitnessFunction? {
        guard symbolName.utf8CodeUnitCount > 0 else { return nil }
        let name = symbolName.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }
        guard let symbol = DynamicSymbolCache.shared.lookup(named: name) else { return nil }
        let resolver = unsafeBitCast(symbol, to: DynamicLookupThunk.self)
        var witness: InvokeWitnessFunction? = nil
        withUnsafeMutablePointer(to: &witness) { witnessPointer in resolver(witnessPointer) }
        return witness
    }
}

#if canImport(Darwin)
/// Dynamically looks up the compressed reflection data string based on the name of a
/// generated accessor function.
///
/// On Darwin, generated `live_support` stubs in `.pbschema.swift` reference both this
/// function and their type's `_getReflection` thunk by storing their function pointers
/// into an output buffer. Under `-dead_strip`, those `live_support` stubs (and the
/// reflection thunks they reference) are retained if and only if this function is live
/// in the binary.
@_spi(ForGeneratedCodeOnly)
@inline(never)
@Sendable
public func _protobuf_resolveReflection(named symbolName: StaticString) -> StaticString? {
    guard symbolName.utf8CodeUnitCount > 0 else { return nil }
    let name = symbolName.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }
    guard let symbol = DynamicSymbolCache.shared.lookup(named: name) else { return nil }
    let resolver = unsafeBitCast(symbol, to: MessageSchema.DynamicLookupThunk.self)
    var reflection: StaticString? = nil
    withUnsafeMutablePointer(to: &reflection) { reflectionPointer in
        resolver(reflectionPointer)
    }
    return reflection
}
#endif
