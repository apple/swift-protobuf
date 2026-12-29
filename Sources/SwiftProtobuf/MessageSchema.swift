// Sources/SwiftProtobuf/MessageSchema.swift - Table-driven message schema
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// The in-memory layout description for the fields of a table-driven message.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

#if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
// Single-threaded WebAssembly (for example, Embedded Swift): there is nothing to synchronize.
#elseif canImport(Darwin)
private import _SwiftProtobufAtomics
#elseif canImport(Synchronization)
private import Synchronization
#endif

/// Describes the layout of a message with enough detail that the runtime library can serialize and parse the message in
/// all the required formats and manage its internal storage.
public final class MessageSchema: @unchecked Sendable {
    // Using `UnsafeRawBufferPointer` requires that we declare the `Sendable` conformance as
    // `@unchecked`. Clearly this is safe because the pointer obtained from a `StaticString` is an
    // immortal compile-time constant and we only read from it, and because the resolver/witness
    // functions do not capture mutable state.

    /// The encoded schema of the fields of the message.
    ///
    /// The message schema is encoded in UTF-8-compatible form as a `StaticString`. It is represented by a fixed size
    /// "header" followed by a sequence of fixed size field schema descriptors. This allows for fast lookup of those
    /// fields (constant time in some cases, falling back to binary search when needed).
    ///
    /// ## General integer encoding
    ///
    /// Since the string must be valid UTF-8, it is simplest to restrict all bytes in the string to 7-bit ASCII
    /// (0x00...0x7F). Therefore, we encode larger integers in a fixed base-128 format; no continuation bit is used (the
    /// MSB is always 0) and the schema specification determines the expected width of any encoded integers. For
    /// example, if we were encoding 16-bit integers, we would need 3 bytes, because 65536 would be encoded as 00000011
    /// 01111111 01111111.
    ///
    /// ## Message schema header
    ///
    /// The **message schema header** describes properties of the entire message:
    ///
    /// ```
    /// +---------+---------------------+-------------+------------+-------------------+------------------->
    /// | Byte 0  | Bytes 1-3           | Bytes 4-6   | Bytes 7-9  | Bytes 10-12       | Bytes 13-15       >
    /// | Version | Nontrivial offset & | # fields    | # required | # fields with     | Density threshold >
    /// |         | extensibility mode  |             | fields     | explicit presence |                   >
    /// +---------+---------------------+-------------+------------+-------------------+------------------->
    ///     <-------------------+--------------+-------------------+-----------------+----------------+
    ///     < Bytes 16-18       | Bytes 19-21  | Bytes 22-24       | Bytes 25-27     | Bytes 28-30    |
    ///     < # repeated fields | # map fields | # message fields  | # string fields | # bytes fields |
    ///     <-------------------+--------------+-------------------+-----------------+----------------+
    /// ```
    /// *   Byte 0: A `UInt8` that describes the version of the schema. Currently, this is always 0. This value allows
    ///     for future enhancements to be made to the schema but preserving backward compatibility.
    /// *   Bytes 1-3: The byte offset of the first non-trivial field in the message storage, as a base-128 integer. If
    ///     the message contains only trivial fields, this value is equal to the total message size. The message's
    ///     extensibility mode is also packed into bits 19 and 20 of the base-128 integer.
    /// *   Bytes 4-6: The number of fields defined by the message, as a base-128 integer. 65536 is an upper bound
    ///     imposed in practice by the core protobuf implementation
    ///     (https://github.com/protocolbuffers/protobuf/commit/90824aaa69000452bff5ad8db3240215a3b9a595) since larger
    ///     messages would overflow various data structures.
    /// *   Bytes 7-9: The number of required fields defined by the message, as a base-128 integer in bits 0-19. Bit 20
    ///     (`0x40` of Byte 9) is set to `1` when neither this message's non-extension fields nor any transitively
    ///     reachable submessage (or extensible submessage) can contain required fields; `0` means initialization must
    ///     be checked.
    /// *   Bytes 10-12: The number of fields that are not `oneof` members and have explicit presence, as a base-128
    ///     integer. Note that this will always be greater than or equal to the required count, because required fields
    ///     also have explicit presence.
    /// *   Bytes 13-15: The largest field number `N` for which all fields in the range `1..<N` are inhabited, as a
    ///     base-128 integer. We only need three bytes to represent this because the largest possible number is 65537;
    ///     otherwise, it would imply that the message had more than 65536 fields in violation of the bound above.
    /// *   Bytes 16-18: The number of repeated fields in the message, as a base-128 integer.
    /// *   Bytes 19-21: The number of map fields in the message, as a base-128 integer.
    /// *   Bytes 22-24: The number of singular submessage fields in the message, as a base-128 integer.
    /// *   Bytes 25-27: The number of singular string fields in the message, as a base-128 integer.
    /// *   Bytes 28-30: The number of singular bytes fields in the message, as a base-128 integer.
    ///
    /// ## Field schemas
    ///
    /// After the header above, starting at byte offset 31, is a sequence of encoded field schemas. Each field schema is
    /// 13 bytes long and they are written in field number order. Each entry encodes the following information:
    ///
    /// ```
    /// +---------------------+-----------------+-----------+------------------+------------+
    /// | Bytes 0-4           | Bytes 5-7       | Bytes 8-9 | Bytes 10-11      | Byte 12    |
    /// | Field number & mode | Offset or index | Presence  | Submessage index | Field type |
    /// +---------------------+-----------------+-----------+------------------+------------+
    /// ```
    ///
    /// *   Bytes 0-4: A packed value where the low 31 bits of the base-128 integer encode the field number (bytes 0-3
    ///     and bits 0-2 of byte 4), and bits 3-6 of byte 4 represent the field mode. Regular fields are limited to
    ///     29-bit field numbers, but extensions of messages that use the message set wire format can use any positive
    ///     32-bit signed integer (31 bits).
    /// *   Bytes 5-7: The byte offset or index of the field in in-memory storage, as a base-128 integer. For fields
    ///     with sizes that are architecture-agnostic and ABI-stable, this is the byte offset into the storage buffer.
    ///     For other fields that need their size computed at runtime on the target platform, this is an index into the
    ///     bucket for that field type. To match µpb's layout constraints, this value will never be larger than 2^16 -
    ///     1.
    /// *   Bytes 8-9: Information about the field's presence. Specifically,
    ///     *   If this field is a member of a `oneof`, then the bitwise inverse of this value is the byte offset into
    ///         in-memory storage where the field number of the populated `oneof` field is stored.
    ///     *   Otherwise, the value is the index of the has-bit used to store the presence of the field.
    /// *   Bytes 10-11: For message/group/enum fields, an opaque index as a base-128 integer used to perform operations
    ///     on submessage or enum fields that require the concrete type hint.
    /// *   Byte 12: The type of the field.
    ///
    /// ## Message name
    ///
    /// After the sequence of field schemas, the schema string contains the fully-qualified name of the message:
    ///
    /// ```
    /// +-------------+--------------+
    /// |  Bytes 0-1  |  Bytes 2...  |
    /// | Name length | Message name |
    /// +-------------+--------------+
    /// ```
    ///
    /// *   Bytes 0-1: The length of the message's fully-qualified name, as a 2-byte base-128 integer.
    /// *   Bytes 2...: The fully-qualified name of the message, as UTF-8 encoded bytes.
    private let schema: UnsafeRawBufferPointer

    @_spi(ForGeneratedCodeOnly)
    public typealias InvokeWitnessFunction = (MessageWitnessOperation) -> Void

    @_spi(ForGeneratedCodeOnly)
    public typealias SubmessageOrEnumResolver = (SubmessageOrEnumToken) -> SubmessageOrEnumSchema?

    @_spi(ForGeneratedCodeOnly)
    public typealias DynamicLookupThunk = @convention(thin) @Sendable (UnsafeMutableRawPointer) -> Void

    @_spi(ForGeneratedCodeOnly)
    public typealias DynamicMapWitnessThunk = @convention(thin) @Sendable (UInt8, UnsafeMutableRawPointer) -> Void

    private let _invokeWitness: InvokeWitnessFunction?

    /// The in-memory size of the concrete `Message` struct described by this schema.
    @usableFromInline let messageSize: Int

    /// The in-memory alignment of the concrete `Message` struct described by this schema.
    @usableFromInline let messageAlignment: Int

    /// Byte offset of `rare: RareStorage?` relative to the storage buffer base (`>= 0` for inline shapes, `< 0` for
    /// heap `MessageStorage` and `MapEntryWorkingSpace`).
    @usableFromInline let rareOffset: Int16

    /// Byte offset of the `Storage` element inside `BoxedInlineStorage<Storage>`, or `0` for heap-backed messages.
    @usableFromInline let inlineBoxStorageOffset: Int16

    /// `true` when the concrete `Message` struct is backed by raw non-preinitialized storage (heap `MessageStorage` or
    /// `MapEntryWorkingSpace`), `false` for inline-stored messages.
    @usableFromInline @inline(__always)
    var isHeapBacked: Bool { rareOffset < 0 }

    /// Invokes a witness operation for this message schema.
    @_spi(ForGeneratedCodeOnly) @inline(__always)
    public func invokeWitness(_ operation: MessageWitnessOperation) {
        if let _invokeWitness {
            _invokeWitness(operation)
        } else {
            invokeImplicitWeakWitness(operation)
        }
    }

    @inline(never)
    private func invokeImplicitWeakWitness(_ operation: MessageWitnessOperation) {
        #if arch(wasm32) || hasFeature(Embedded)
        preconditionFailure(
            "Missing message witness; implicit weak linkage fallbacks are not supported on this platform"
        )
        #else
        switch operation {
        case .slotMessageInitializeAndVisit(let pointer, let request),
            .directMessageInitializeAndVisit(let pointer, let request):
            var message = SwiftProtobuf_ImplicitWeakMessage(schema: self)
            let succeeded = message.withMutableStorageView { view in
                withUnsafeMutablePointer(to: &view) { request.pointee.visitor($0, request.pointee.context) }
            }
            request.pointee.succeeded = succeeded
            if succeeded {
                pointer.bindMemory(to: SwiftProtobuf_ImplicitWeakMessage.self, capacity: 1).initialize(to: message)
            }
        case .slotMessageInitializeDefault(let pointer),
            .directMessageInitializeDefault(let pointer):
            pointer.bindMemory(
                to: SwiftProtobuf_ImplicitWeakMessage.self,
                capacity: 1
            ).initialize(to: SwiftProtobuf_ImplicitWeakMessage(defaultStorageFor: self))
        case .arrayAppendAndVisit(let pointer, let context, let visitor):
            let arrayPointer = pointer.bindMemory(
                to: [SwiftProtobuf_ImplicitWeakMessage].self,
                capacity: 1
            )
            let index = arrayPointer.pointee.count
            arrayPointer.pointee.append(SwiftProtobuf_ImplicitWeakMessage(schema: self))
            _ = arrayPointer.pointee[index].withMutableStorageView { view in
                withUnsafeMutablePointer(to: &view) { visitor($0, context) }
            }
        case .arrayAppendUniqueHeapStorage(let pointer, let result):
            let message = SwiftProtobuf_ImplicitWeakMessage(schema: self)
            let raw = message._protobuf_heapStorage(accessToken: MessageStorageToken())!
            assert(raw._withUnsafeGuaranteedRef { $0 is MessageStorage })
            pointer.bindMemory(
                to: [SwiftProtobuf_ImplicitWeakMessage].self,
                capacity: 1
            ).pointee.append(message)
            result.pointee = unsafeBitCast(raw, to: Unmanaged<MessageStorage>.self)
        default:
            MessageWitnesses<SwiftProtobuf_ImplicitWeakMessage>.perform(operation)
        }
        #endif
    }

    let submessageOrEnumResolver: SubmessageOrEnumResolver

    /// The byte offset of the has-bits subregion within the storage buffer.
    ///
    /// Has-bits are packed at the end of the alignment-descending fixed-size prefix immediately before
    /// `firstNontrivialOffset`.
    @usableFromInline let hasBitsOffset: Int

    /// The offset of the first non-trivial field in the storage buffer; in other words, the size of the fixed/stable
    /// portion of the buffer (including has-bits and oneof field numbers).
    ///
    /// If the message contains only trivial fields, this value will be equal to `storageSize`.
    @usableFromInline let firstNontrivialOffset: Int

    /// The total dynamically computed storage size of the message.
    @usableFromInline let storageSize: Int

    /// Whether this message is declared in the `google.protobuf` package.
    package let isGoogleProtobufPackage: Bool

    /// Whether this message is `google.protobuf.Any`.
    package let isGoogleProtobufAny: Bool

    /// The strides of the six storage buckets, packed into a single 64-bit integer.
    ///
    /// This can be static because the value will be the same for all schemas. The compiler will optimize the code below
    /// to a single `UInt64` constant.
    @_alwaysEmitIntoClient @inline(__always)
    static var packedBucketStrides: UInt64 {
        // While the use of runtime-computed bucket sizes has been done to avoid making assumptions
        // about the sizes of certain types on different platforms and ABIs, we do still make the
        // following assumptions:
        //
        // -   None of the data types we use to represent fields will be larger than 256 bytes (so
        //     we can pack the strides as `UInt8`s).
        // -   We assume that the size of arrays and dictionaries do not depend on the sizes of
        //     their elements. This should always hold since arrays/dictionaries merely wrap heap
        //     pointers to a storage object.
        // -   The size of a generated message is always the same as the size of a pointer. We
        //     guarantee this because we generate all messages so that they are merely a wrapper
        //     around a heap-allocated `MessageStorage`.
        let stableBucketStride: UInt64 = 1  // indexed by byte offset
        let repeatedBucketStride = UInt64(MemoryLayout<RepeatedFieldForLayout>.stride) &<< 8
        let mapBucketStride = UInt64(MemoryLayout<MapFieldForLayout>.stride) &<< 16
        let messageBucketStride = UInt64(MemoryLayout<SingularMessageFieldForLayout>.stride) &<< 24
        let stringBucketStride = UInt64(MemoryLayout<String>.stride) &<< 32
        let bytesBucketStride = UInt64(MemoryLayout<Data>.stride) &<< 40
        return stableBucketStride | repeatedBucketStride | mapBucketStride | messageBucketStride | stringBucketStride
            | bytesBucketStride
    }

    /// The low 64-bits of the packed computed offsets of the six unstable storage buckets (i.e., buckets 0-3).
    @usableFromInline let packedBucketOffsetsLo: UInt64

    /// The high 64-bits of the packed computed offsets of the six unstable storage buckets (i.e., buckets 4 and 5).
    @usableFromInline let packedBucketOffsetsHi: UInt64

    // Keep cold reflection state at the end so hot binary encode/decode fields stay tightly packed
    // at the front of `MessageSchema`.

    /// The reflection table state for the message.
    ///
    /// All access to this field is guarded by `ReflectionTable.decompressionLock`.
    private var reflection: ReflectionTable.State

    /// Provides access to the reflection table without taking `ReflectionTable.decompressionLock` once it has been
    /// decompressed.
    private let reflectionCache: ReflectionTable.Cache

    /// Guards one-time lazy initialization of `_defaultStorage` across all schemas.
    private static let defaultStorageLock = Lock()

    /// Lazily allocated shared empty `MessageStorage` returned by `defaultStorage`.
    ///
    /// All access to this field is guarded by `defaultStorageLock` (except on single-threaded WebAssembly). Once
    /// initialized, this storage is never mutated or replaced.
    private var _defaultStorage: MessageStorage?

    #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
    // Single-threaded WebAssembly: `_defaultStorage` needs no synchronization.
    #elseif canImport(Darwin)
    /// A 1-word atomic pointer slot publishing the unretained pointer to `_defaultStorage`, or `nil` for map-entry
    /// schemas that never need a shared default storage.
    private let _defaultStorageSlot: UnsafeMutablePointer<UnsafeRawPointer?>?
    #elseif canImport(Synchronization)
    /// Inline atomic pointer publishing the unretained pointer to `_defaultStorage`.
    private let _defaultStorageSlot: Atomic<UnsafeRawPointer?>
    #endif

    /// A shared, immutable empty `MessageStorage` instance for messages with this schema.
    ///
    /// Generated `init()` methods and unset submessage getters return this shared storage with zero heap allocations;
    /// the first mutation copies it into a fresh unique `MessageStorage`.
    @_spi(ForGeneratedCodeOnly)
    public var defaultStorage: MessageStorage {
        defer { withExtendedLifetime(self) {} }
        #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
        if let storage = _defaultStorage {
            return storage
        }
        let storage = MessageStorage.create(schema: self)
        _defaultStorage = storage
        return storage
        #elseif canImport(Darwin)
        if let slot = _defaultStorageSlot, let ptr = _pb_atomic_load_acquire(UnsafePointer(slot)) {
            return Unmanaged<MessageStorage>.fromOpaque(ptr).takeUnretainedValue()
        }
        return _initializeDefaultStorage()
        #elseif canImport(Synchronization)
        if let ptr = _defaultStorageSlot.load(ordering: .acquiring) {
            return Unmanaged<MessageStorage>.fromOpaque(ptr).takeUnretainedValue()
        }
        return _initializeDefaultStorage()
        #else
        return _initializeDefaultStorage()
        #endif
    }

    @inline(never)
    private func _initializeDefaultStorage() -> MessageStorage {
        Self.defaultStorageLock.withLock {
            if let storage = _defaultStorage {
                return storage
            }
            let storage = MessageStorage.create(schema: self)
            _defaultStorage = storage
            #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
            // Single-threaded WebAssembly: no atomic slot.
            #elseif canImport(Darwin)
            if let slot = _defaultStorageSlot {
                _pb_atomic_store_release(slot, UnsafeRawPointer(Unmanaged.passUnretained(storage).toOpaque()))
            }
            #elseif canImport(Synchronization)
            _defaultStorageSlot.store(
                UnsafeRawPointer(Unmanaged.passUnretained(storage).toOpaque()),
                ordering: .releasing
            )
            #endif
            return storage
        }
    }

    /// Returns `true` if `storage` is this schema's shared immutable default storage.
    ///
    /// This never allocates the default storage if it has not yet been created.
    func isDefaultStorage(_ storage: MessageStorage) -> Bool {
        defer { withExtendedLifetime(self) {} }
        #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
        return storage === _defaultStorage
        #elseif canImport(Darwin)
        if let slot = _defaultStorageSlot {
            guard let ptr = _pb_atomic_load_acquire(UnsafePointer(slot)) else {
                return false
            }
            return ptr == UnsafeRawPointer(Unmanaged.passUnretained(storage).toOpaque())
        }
        return Self.defaultStorageLock.withLock {
            storage === _defaultStorage
        }
        #elseif canImport(Synchronization)
        guard let ptr = _defaultStorageSlot.load(ordering: .acquiring) else {
            return false
        }
        return ptr == UnsafeRawPointer(Unmanaged.passUnretained(storage).toOpaque())
        #else
        return Self.defaultStorageLock.withLock {
            storage === _defaultStorage
        }
        #endif
    }

    /// Optional per-schema lock-free cache of resolved submessage/enum schemas, enabled for weak-import schemas so
    /// repeated field lookups avoid `DynamicSymbolCache.shared.lock`.
    private let subschemaCache: ResolvedSubschemaCache?

    /// A key that can be used to uniquely identify a message schema in a hashed collection.
    var key: Key {
        Key(value: schema.baseAddress!)
    }

    /// Creates a new message schema and submessage operations from the given values.
    @_spi(ForGeneratedCodeOnly)
    public convenience init(
        schema: StaticString,
        reflection: StaticString,
        invokeWitness: @escaping InvokeWitnessFunction,
        submessageOrEnumResolver: @escaping SubmessageOrEnumResolver,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        self.init(
            schema: schema,
            reflection: .compressed(reflection.rawBufferPointer),
            invokeWitness: invokeWitness,
            submessageOrEnumResolver: submessageOrEnumResolver,
            dynamicLookupThunk: dynamicLookupThunk
        )
    }

    /// Creates a new message schema from the given schema string.
    ///
    /// Schemas created with this initalizer must have no submessage fields because the invalid submessage operation
    /// placeholder will be used.
    @_spi(ForGeneratedCodeOnly)
    public convenience init(
        schema: StaticString,
        reflection: StaticString,
        invokeWitness: @escaping InvokeWitnessFunction,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        self.init(
            schema: schema,
            reflection: .compressed(reflection.rawBufferPointer),
            invokeWitness: invokeWitness,
            submessageOrEnumResolver: { _ in
                preconditionFailure("This should have been unreachable; this is a generator bug")
            },
            dynamicLookupThunk: dynamicLookupThunk
        )
    }

    /// Creates a new message schema and submessage operations from the given values, resolving the witness function
    /// dynamically by symbol name.
    @_spi(ForGeneratedCodeOnly)
    public convenience init(
        schema: StaticString,
        reflection: StaticString,
        witnessSymbol: StaticString,
        submessageOrEnumResolver: @escaping SubmessageOrEnumResolver,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        self.init(
            schema: schema,
            reflection: .compressed(reflection.rawBufferPointer),
            invokeWitness: Self.resolveLazyWitness(named: witnessSymbol),
            submessageOrEnumResolver: submessageOrEnumResolver,
            cacheSubschemas: true,
            dynamicLookupThunk: dynamicLookupThunk
        )
    }

    /// Creates a new message schema from the given schema string, resolving the witness function dynamically by symbol
    /// name.
    @_spi(ForGeneratedCodeOnly)
    public convenience init(
        schema: StaticString,
        reflection: StaticString,
        witnessSymbol: StaticString,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        self.init(
            schema: schema,
            reflection: .compressed(reflection.rawBufferPointer),
            invokeWitness: Self.resolveLazyWitness(named: witnessSymbol),
            submessageOrEnumResolver: { _ in
                preconditionFailure("This should have been unreachable; this is a generator bug")
            },
            dynamicLookupThunk: dynamicLookupThunk
        )
    }

    #if canImport(Darwin)
    /// Creates a new message schema and submessage operations from the given values, resolving the reflection table and
    /// witness function dynamically by symbol name.
    @_spi(ForGeneratedCodeOnly)
    public convenience init(
        schema: StaticString,
        reflectionSymbol: StaticString,
        witnessSymbol: StaticString,
        submessageOrEnumResolver: @escaping SubmessageOrEnumResolver,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        self.init(
            schema: schema,
            reflection: .unloaded(reflectionSymbol),
            invokeWitness: Self.resolveLazyWitness(named: witnessSymbol),
            submessageOrEnumResolver: submessageOrEnumResolver,
            cacheSubschemas: true,
            dynamicLookupThunk: dynamicLookupThunk
        )
    }

    /// Creates a new message schema from the given schema string, resolving the reflection table and witness function
    /// dynamically by symbol name.
    @_spi(ForGeneratedCodeOnly)
    public convenience init(
        schema: StaticString,
        reflectionSymbol: StaticString,
        witnessSymbol: StaticString,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        self.init(
            schema: schema,
            reflection: .unloaded(reflectionSymbol),
            invokeWitness: Self.resolveLazyWitness(named: witnessSymbol),
            submessageOrEnumResolver: { _ in
                preconditionFailure("This should have been unreachable; this is a generator bug")
            },
            dynamicLookupThunk: dynamicLookupThunk
        )
    }
    #endif

    /// Creates a new message schema for the message-like storage used to encode and decode map entries where the value
    /// type is neither a message nor an enum.
    @_spi(ForGeneratedCodeOnly)
    public convenience init<K: ProtobufMapKey, V: ProtobufMapParticipant>(
        schema: StaticString,
        forMapEntryWithKeyType keyType: K.Type,
        valueType: V.Type
    ) {
        self.init(
            schema: schema,
            reflection: .uncompressed(ReflectionTable.mapEntryStorage),
            invokeWitness: MapEntryWitnesses<K, V>.perform,
            submessageOrEnumResolver: { _ in
                preconditionFailure("This should have been unreachable; this is a generator bug")
            }
        )
    }

    /// Creates a new message schema for map entries using the given invoke witness and submessage/enum resolver.
    @_spi(ForGeneratedCodeOnly)
    public static func forMapEntry(
        schema: StaticString,
        invokeWitness: InvokeWitnessFunction?,
        submessageOrEnumResolver: @escaping SubmessageOrEnumResolver
    ) -> MessageSchema? {
        guard let invokeWitness else { return nil }
        return MessageSchema(
            schema: schema,
            reflection: .uncompressed(ReflectionTable.mapEntryStorage),
            invokeWitness: invokeWitness,
            submessageOrEnumResolver: submessageOrEnumResolver
        )
    }

    /// Creates a new message schema for the message-like storage used to encode and decode map entries where the value
    /// type is a message.
    @_spi(ForGeneratedCodeOnly)
    public convenience init<K: ProtobufMapKey, M: GeneratedMessage>(
        schema: StaticString,
        forMapEntryWithKeyType keyType: K.Type,
        valueType: ProtobufMapMessageField<M>.Type
    ) {
        self.init(
            schema: schema,
            reflection: .uncompressed(ReflectionTable.mapEntryStorage),
            invokeWitness: MapEntryWitnesses<K, ProtobufMapMessageField<M>>.perform,
            submessageOrEnumResolver: { token in
                guard token.index == 1 else {
                    preconditionFailure("This should have been unreachable; this is a generator bug")
                }
                return .message(M.messageSchema)
            }
        )
    }

    /// Creates a new message schema for the message-like storage used to encode and decode map entries where the value
    /// type is an enum.
    @_spi(ForGeneratedCodeOnly)
    public convenience init<K: ProtobufMapKey, E: Enum>(
        schema: StaticString,
        forMapEntryWithKeyType keyType: K.Type,
        valueType: ProtobufMapEnumField<E>.Type
    ) {
        self.init(
            schema: schema,
            reflection: .uncompressed(ReflectionTable.mapEntryStorage),
            invokeWitness: MapEntryWitnesses<K, ProtobufMapEnumField<E>>.perform,
            submessageOrEnumResolver: { token in
                switch token.index {
                case 1: return .enum(E.enumSchema)
                default: preconditionFailure("This should have been unreachable; this is a generator bug")
                }
            }
        )
    }

    /// Creates a new message schema from raw schema and compressed reflection buffers for testing.
    ///
    /// Both `schemaBuffer` and `compressedReflection` must remain valid for the lifetime of the returned schema.
    package convenience init(
        schemaBuffer: UnsafeRawBufferPointer,
        compressedReflection: UnsafeRawBufferPointer
    ) {
        self.init(
            schemaBuffer: schemaBuffer,
            reflection: .compressed(compressedReflection),
            invokeWitness: { _ in },
            submessageOrEnumResolver: { _ in
                preconditionFailure("MessageSchema(schemaBuffer:compressedReflection:) does not provide a resolver")
            }
        )
    }

    /// Creates a new message schema and submessage operations from the given values.
    convenience init(
        schema: StaticString,
        reflection: ReflectionTable.State,
        invokeWitness: InvokeWitnessFunction?,
        submessageOrEnumResolver: @escaping SubmessageOrEnumResolver,
        cacheSubschemas: Bool = false,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        precondition(
            schema.hasPointerRepresentation,
            "The schema string should have a pointer-based representation; this is a generator bug"
        )
        self.init(
            schemaBuffer: schema.rawBufferPointer,
            reflection: reflection,
            invokeWitness: invokeWitness,
            submessageOrEnumResolver: submessageOrEnumResolver,
            cacheSubschemas: cacheSubschemas,
            dynamicLookupThunk: dynamicLookupThunk
        )
    }

    /// Creates a new message schema and submessage operations from a raw schema buffer.
    @inline(never)
    private init(
        schemaBuffer: UnsafeRawBufferPointer,
        reflection: ReflectionTable.State,
        invokeWitness: InvokeWitnessFunction?,
        submessageOrEnumResolver: @escaping SubmessageOrEnumResolver,
        cacheSubschemas: Bool = false,
        dynamicLookupThunk: DynamicLookupThunk? = nil
    ) {
        assert(
            schemaBuffer.count >= messageSchemaHeaderSize,
            "The schema is too short to contain a message schema header; this is a generator bug"
        )
        precondition(Self.version(from: schemaBuffer) == 0, "This runtime only supports version 0 message schemas")
        let nameLengthOffset = messageSchemaHeaderSize + Self.fieldCount(from: schemaBuffer) * fieldSchemaSize
        // The field schemas are followed by the message name, which starts with its length as a
        // 2-byte base-128 integer, so the schema must have at least those 2 bytes after the fields.
        assert(
            schemaBuffer.count >= nameLengthOffset + 2,
            "The schema size in bytes was not consistent with the number of fields; this is a generator bug"
        )
        let nameLength = fixed2ByteBase128(in: schemaBuffer, atByteOffset: nameLengthOffset)
        assert(
            schemaBuffer.count >= nameLengthOffset + 2 + nameLength,
            "The schema is too short to contain the message name; this is a generator bug"
        )
        let messageName = UTF8Name(start: schemaBuffer.baseAddress! + nameLengthOffset + 2, count: nameLength)
        if let suffix = messageName.consumePrefix("google.protobuf.") {
            self.isGoogleProtobufPackage = true
            self.isGoogleProtobufAny = suffix.utf8CodeUnitsEqual("Any" as StaticString)
        } else {
            self.isGoogleProtobufPackage = false
            self.isGoogleProtobufAny = false
        }
        self.schema = schemaBuffer
        self.reflection = reflection
        self.reflectionCache = ReflectionTable.Cache(for: reflection)
        self._defaultStorage = nil
        let isMapEntry =
            (schemaBuffer.load(fromByteOffset: 3, as: UInt8.self) & ExtensibilityMode.bitMask)
            == ExtensibilityMode.mapEntry.rawValue
        var layout = DirectMessageLayout(
            size: MemoryLayout<MessageStorage>.size,
            alignment: MemoryLayout<MessageStorage>.alignment,
            rareOffset: isMapEntry
                ? MapEntryWorkingSpace.rareOffsetFromBase
                : MessageStorage.rareOffsetFromElements,
            inlineBoxStorageOffset: 0
        )
        if !isMapEntry, let invokeWitness {
            withUnsafeMutablePointer(to: &layout) { layoutPtr in
                invokeWitness(.directMessageGetLayout(result: layoutPtr))
            }
        }
        #if arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded)
        // Single-threaded WebAssembly: no slot needed.
        #elseif canImport(Darwin)
        if isMapEntry || layout.rareOffset >= 0 {
            self._defaultStorageSlot = nil
        } else {
            let slot = UnsafeMutablePointer<UnsafeRawPointer?>.allocate(capacity: 1)
            slot.initialize(to: nil)
            self._defaultStorageSlot = slot
        }
        #elseif canImport(Synchronization)
        self._defaultStorageSlot = Atomic(nil)
        #endif
        #if arch(wasm32) || hasFeature(Embedded)
        guard let invokeWitness else {
            preconditionFailure(
                "Missing message witness; implicit weak linkage fallbacks are not supported on this platform"
            )
        }
        self._invokeWitness = invokeWitness
        #else
        self._invokeWitness = invokeWitness
        #endif
        self.submessageOrEnumResolver = submessageOrEnumResolver
        if cacheSubschemas {
            var maxSubmessageIndex = 0
            let totalFields = Self.fieldCount(from: schemaBuffer)
            for i in 0..<totalFields {
                let fieldOffset = messageSchemaHeaderSize + i * fieldSchemaSize
                let field = Field(start: schemaBuffer.baseAddress! + fieldOffset, count: fieldSchemaSize)
                let idx = field.submessageIndex
                if idx > maxSubmessageIndex {
                    maxSubmessageIndex = idx
                }
            }
            self.subschemaCache = maxSubmessageIndex > 0 ? ResolvedSubschemaCache(count: maxSubmessageIndex) : nil
        } else {
            self.subschemaCache = nil
        }

        // Referencing the thunk forces it to be retained by the compiler if the schema
        // itself is retained; see the comments in `WeakLinkageSupport.swift` for more details.
        _ = dynamicLookupThunk

        let firstNontrivialOffset =
            fixed3ByteBase128(in: schemaBuffer, atByteOffset: 1) & ~(Int(ExtensibilityMode.bitMask) << 14)
        self.firstNontrivialOffset = firstNontrivialOffset
        let totalFields = Self.fieldCount(from: schemaBuffer)
        let explicitCount = fixed3ByteBase128(in: schemaBuffer, atByteOffset: 10)
        let nonOneofFieldCount: Int
        if explicitCount == totalFields {
            nonOneofFieldCount = totalFields
        } else {
            var count = 0
            for i in 0..<totalFields {
                let fieldOffset = messageSchemaHeaderSize + i * fieldSchemaSize
                // Bit 6 of byte 9 (bit 13 of the 2-byte base-128 presence) is 1 iff the field is a oneof member.
                if (schemaBuffer.load(fromByteOffset: fieldOffset + 9, as: UInt8.self) & 0x40) == 0 {
                    count += 1
                }
            }
            nonOneofFieldCount = max(count, explicitCount)
        }
        let hasBitByteCount = (nonOneofFieldCount + 7) >> 3
        assert(
            firstNontrivialOffset >= hasBitByteCount,
            "The schema stable size is smaller than its has-bits region; this is a generator bug"
        )
        self.hasBitsOffset = firstNontrivialOffset - hasBitByteCount

        let repeatedCount = fixed3ByteBase128(in: schemaBuffer, atByteOffset: 16)
        let mapCount = fixed3ByteBase128(in: schemaBuffer, atByteOffset: 19)
        let messageCount = fixed3ByteBase128(in: schemaBuffer, atByteOffset: 22)
        let stringCount = fixed3ByteBase128(in: schemaBuffer, atByteOffset: 25)
        let bytesCount = fixed3ByteBase128(in: schemaBuffer, atByteOffset: 28)

        // Dynamically compute the bucket offsets and the total storage size.
        var computedSize = firstNontrivialOffset

        // Why we pack these into two `UInt64`s:
        //
        // In an ideal world, we would store the offsets to each bucket as an inline array (e.g.,
        // `[6 of UInt16]`), but we need to support versions of Apple OSes earlier than when
        // `InlineArray` was introduced. We want the `byteOffset(of: Field)` method below to be
        // efficient since it's called repeatedly during encode/decode loops, and I considered the
        // following approaches:
        //
        // -   I immediately ruled out storing the offsets as a regular `Array`, since that would
        //     incur an additional heap allocation per schema.
        // -   Switching on the bucket index and choosing the appropriate offset/stride. Even when
        //     the indices are contiguously in the range 0..<5, the compiler always represented this
        //     with branches, even in `-O` builds.
        // -   Using a tuple of 6 `UInt16` values and the `withUnsafePointer` trick to dynamically
        //     index into it. Unfortunately, the `borrowing` version of `withUnsafePointer`
        //     unconditionally creates a copy of its input and we can't use the mutable version,
        //     so this incurred unnecessary work.
        //
        // By packing the values into two `UInt64`s, we can compute the desired field offset by
        // using only bitwise and arithmetic operations. The compiler in `-O` mode produces fully
        // branchless code on both x86_64 and arm64.

        // Bucket 0 (the "stable fields" bucket) is treated as an offset of zero because the
        // "offset or index" of the field is always the direct byte offset.
        var packedBucketOffsetsLo: UInt64 = 0
        var packedBucketOffsetsHi: UInt64 = 0

        // Bucket 1: repeated fields
        if repeatedCount > 0 {
            let alignment = MemoryLayout<RepeatedFieldForLayout>.alignment
            computedSize = (computedSize + alignment - 1) & ~(alignment - 1)
            Self.checkBucketOffset(computedSize)
            packedBucketOffsetsLo |= (UInt64(computedSize) &<< 16)
            computedSize += repeatedCount * MemoryLayout<RepeatedFieldForLayout>.stride
        }

        // Bucket 2: map fields
        if mapCount > 0 {
            let alignment = MemoryLayout<MapFieldForLayout>.alignment
            computedSize = (computedSize + alignment - 1) & ~(alignment - 1)
            Self.checkBucketOffset(computedSize)
            packedBucketOffsetsLo |= (UInt64(computedSize) &<< 32)
            computedSize += mapCount * MemoryLayout<MapFieldForLayout>.stride
        }

        // Bucket 3: singular message fields
        if messageCount > 0 {
            let alignment = MemoryLayout<SingularMessageFieldForLayout>.alignment
            computedSize = (computedSize + alignment - 1) & ~(alignment - 1)
            Self.checkBucketOffset(computedSize)
            packedBucketOffsetsLo |= (UInt64(computedSize) &<< 48)
            computedSize += messageCount * MemoryLayout<SingularMessageFieldForLayout>.stride
        }

        // Bucket 4: string fields
        if stringCount > 0 {
            // Align to at least 8 bytes so `InlineStorage_T8_S1` (which places `s0: String`
            // immediately after `trivial: UInt64` at byte offset 8) matches `MessageSchema`'s
            // bucket layout on both 64-bit and 32-bit platforms.
            let alignment = max(MemoryLayout<String>.alignment, MemoryLayout<UInt64>.alignment)
            computedSize = (computedSize + alignment - 1) & ~(alignment - 1)
            Self.checkBucketOffset(computedSize)
            packedBucketOffsetsHi |= UInt64(computedSize)
            computedSize += stringCount * MemoryLayout<String>.stride
        }

        // Bucket 5: bytes fields
        if bytesCount > 0 {
            let alignment = max(MemoryLayout<Data>.alignment, MemoryLayout<UInt64>.alignment)
            computedSize = (computedSize + alignment - 1) & ~(alignment - 1)
            Self.checkBucketOffset(computedSize)
            packedBucketOffsetsHi |= (UInt64(computedSize) &<< 16)
            computedSize += bytesCount * MemoryLayout<Data>.stride
        }

        self.messageSize = layout.size
        self.messageAlignment = layout.alignment
        self.rareOffset = layout.rareOffset
        self.inlineBoxStorageOffset = layout.inlineBoxStorageOffset

        self.storageSize = computedSize
        self.packedBucketOffsetsLo = packedBucketOffsetsLo
        self.packedBucketOffsetsHi = packedBucketOffsetsHi
    }

    #if canImport(Darwin)
    deinit {
        if let slot = _defaultStorageSlot {
            slot.deinitialize(count: 1)
            slot.deallocate()
        }
    }
    #endif
}

extension MessageSchema {
    /// A key that can be used to uniquely identify the message schema in hashed containers.
    struct Key: Hashable, Equatable, @unchecked Sendable {
        /// The pointer to the static string data that defines the message schema.
        ///
        /// Since this is constant read-only data, it's suitable for use as a key for in-process hashed container
        /// lookups.
        private let value: UnsafeRawPointer

        init(value: UnsafeRawPointer) {
            self.value = value
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(value)
        }

        static func == (lhs: Key, rhs: Key) -> Bool {
            lhs.value == rhs.value
        }
    }
}

extension MessageSchema {
    /// Helper function to read the field count from the given schema string.
    private static func fieldCount(from schema: UnsafeRawBufferPointer) -> Int {
        fixed3ByteBase128(in: schema, atByteOffset: 4)
    }

    /// Helper function to read the version of the given schema string.
    ///
    /// Currently, the runtime only supports version 0. If the schema needs to change in a breaking way, the generator
    /// should increment the version and the runtime implementation should detect the new version while maintaining the
    /// ability to read the older schemas.
    private static func version(from schema: UnsafeRawBufferPointer) -> UInt8 {
        schema.load(fromByteOffset: 0, as: UInt8.self)
    }

    /// Asserts in debug builds that a computed storage bucket offset fits in the 16 bits used to store it.
    ///
    /// The generator rejects messages whose layout would exceed this, so this only guards against malformed schemas.
    @inline(__always)
    private static func checkBucketOffset(_ offset: Int) {
        assert(offset <= Int(UInt16.max), "The message storage layout is too large; this is a generator bug")
    }

    /// The extensibility mode of the message.
    var extensibilityMode: ExtensibilityMode {
        ExtensibilityMode(
            rawValue: schema.load(fromByteOffset: 3, as: UInt8.self) & ExtensibilityMode.bitMask
        )
    }

    /// The number of non-extension fields defined by the message.
    package var fieldCount: Int {
        Self.fieldCount(from: schema)
    }

    /// The number of required fields defined by the message.
    ///
    /// Required fields have their has-bits arranged first in storage so that the runtime can efficiently compute
    /// whether the message is definitely not initialized.
    var requiredCount: Int {
        fixed3ByteBase128(in: schema, atByteOffset: 7) & ~hasNoTransitiveRequiredFieldsWordMask
    }

    /// Whether the message's non-extension fields are guaranteed to contain no required fields directly or transitively
    /// (including through extensible submessages).
    package var hasNoTransitiveRequiredFields: Bool {
        (schema.load(fromByteOffset: 9, as: UInt8.self) & hasNoTransitiveRequiredFieldsBitMask) != 0
    }

    /// The number of fields defined by the message that are not `oneof` members and have explicit presence.
    ///
    /// Fields with explicit presence have their has-bits arranged after the required has-bits but before those with
    /// implicit presence so that we can determine the nature of a field's presence without increasing the size of field
    /// schemas.
    var explicitPresenceCount: Int {
        fixed3ByteBase128(in: schema, atByteOffset: 10)
    }

    /// The largest field number `N` for which all fields in the range `1..<N` are inhabited.
    ///
    /// Looking up the field schema for a field below `N` can be done via constant-time random access; fields numbered
    /// `N` or higher must be found via binary search.
    var denseBelow: UInt32 {
        UInt32(fixed3ByteBase128(in: schema, atByteOffset: 13))
    }

    /// The fully-qualified name of the message.
    package var messageName: UTF8Name {
        let lengthOffset = messageSchemaHeaderSize + fieldCount * fieldSchemaSize
        let length = fixed2ByteBase128(in: schema, atByteOffset: lengthOffset)
        let nameStart = lengthOffset + 2
        return UTF8Name(start: schema.baseAddress! + nameStart, count: length)
    }

    /// Returns a value indicating whether or not the given field has explicit presence.
    func fieldHasPresence(_ field: Field) -> Bool {
        let raw = field.rawPresence
        return 0 <= raw && raw < explicitPresenceCount
    }

    /// Returns the presence information for the given field, translating has-bit indices into absolute byte offsets
    /// within in-memory storage.
    @inline(__always)
    func presence(of field: Field) -> Field.Presence {
        Field.Presence(rawValue: field.rawPresence, hasBitsOffset: hasBitsOffset)
    }

    /// Returns whether `field` is present in the storage buffer rooted at `base`.
    @inline(__always)
    func isPresent(_ field: Field, in base: UnsafeRawPointer) -> Bool {
        let raw = field.rawPresence
        if raw >= 0x2000 {
            let oneofOffset = Int(~(UInt16(raw) | 0xc000))
            return base.load(fromByteOffset: oneofOffset, as: UInt32.self) == field.fieldNumber
        }
        return (base.load(fromByteOffset: hasBitsOffset &+ (raw &>> 3), as: UInt8.self) & (1 &<< UInt8(raw & 7))) != 0
    }

    /// Returns the byte offset of the repeated field at the given index in storage.
    ///
    /// This is used by the `MessageStorage` methods that are called by generated getters/setters, since they already
    /// know statically what type and index they're operating on.
    @_alwaysEmitIntoClient @inline(__always)
    func byteOffset(ofRepeatedFieldAtIndex index: Int) -> Int {
        Int((packedBucketOffsetsLo &>> 16) & 0xffff) + index * MemoryLayout<RepeatedFieldForLayout>.stride
    }

    /// Returns the byte offset of the map field at the given index in storage.
    ///
    /// This is used by the `MessageStorage` methods that are called by generated getters/setters, since they already
    /// know statically what type and index they're operating on.
    @_alwaysEmitIntoClient @inline(__always)
    func byteOffset(ofMapFieldAtIndex index: Int) -> Int {
        Int((packedBucketOffsetsLo &>> 32) & 0xffff) + index * MemoryLayout<MapFieldForLayout>.stride
    }

    /// Returns the byte offset of the singular message field at the given index in storage.
    ///
    /// This is used by the `MessageStorage` methods that are called by generated getters/setters, since they already
    /// know statically what type and index they're operating on.
    @_alwaysEmitIntoClient @inline(__always)
    func byteOffset(ofMessageFieldAtIndex index: Int) -> Int {
        Int((packedBucketOffsetsLo &>> 48) & 0xffff) + index * MemoryLayout<SingularMessageFieldForLayout>.stride
    }

    /// Returns the byte offset of the string field at the given index in storage.
    ///
    /// This is used by the `MessageStorage` methods that are called by generated getters/setters, since they already
    /// know statically what type and index they're operating on.
    @_alwaysEmitIntoClient @inline(__always)
    func byteOffset(ofStringFieldAtIndex index: Int) -> Int {
        Int(packedBucketOffsetsHi & 0xffff) + index * MemoryLayout<String>.stride
    }

    /// Returns the byte offset of the bytes field at the given index in storage.
    ///
    /// This is used by the `MessageStorage` methods that are called by generated getters/setters, since they already
    /// know statically what type and index they're operating on.
    @_alwaysEmitIntoClient @inline(__always)
    func byteOffset(ofBytesFieldAtIndex index: Int) -> Int {
        Int((packedBucketOffsetsHi &>> 16) & 0xffff) + index * MemoryLayout<Data>.stride
    }

    /// Returns the byte offset of the given field in in-memory storage.
    @usableFromInline
    func byteOffset(of field: Field) -> Int {
        // See the comment in the initializer to understand why we pack these.
        let bucket = UInt64(field.storageBucket.rawValue)
        let packedOffsets = (bucket < 4) ? packedBucketOffsetsLo : packedBucketOffsetsHi
        let bucketOffset = Int((packedOffsets &>> ((bucket & 3) &<< 4)) & 0xffff)
        let stride = Int((Self.packedBucketStrides &>> (bucket &<< 3)) & 0xff)
        return bucketOffset + field.offsetOrIndexValue * stride
    }
}

extension MessageSchema {
    /// Calls the given body with a borrowed, non-owning view of the reflection table, decompressing it on the first
    /// call if needed.
    ///
    /// Any `UTF8Name` returned from the table points into storage owned by `self` and is valid only while this schema
    /// remains alive.
    func withReflectionTable<R>(_ body: (borrowing ReflectionTable) throws -> R) rethrows -> R {
        defer { withExtendedLifetime(self) {} }
        return try reflectionCache.withTable(
            decompressingWith: { reflection.decompressingIfNeeded(fieldCount: { fieldCount }) },
            body
        )
    }

    /// Returns an owning decompressed reflection table for this schema.
    package var reflectionTable: ReflectionTable {
        defer { withExtendedLifetime(self) {} }
        return reflectionCache.owningTable(decompressingWith: {
            reflection.decompressingIfNeeded(fieldCount: { fieldCount })
        })
    }

    /// Returns the proto name for the given field number.
    ///
    /// The returned `UTF8Name` borrows storage owned by `self` and is valid only while this schema remains alive.
    package func protoName(forFieldNumber number: UInt32) -> UTF8Name? {
        withReflectionTable { $0.protoName(forFieldNumber: number) }
    }

    /// Returns the text name for the given field number.
    ///
    /// The returned `UTF8Name` borrows storage owned by `self` and is valid only while this schema remains alive.
    package func textName(forFieldNumber number: UInt32) -> UTF8Name? {
        withReflectionTable { $0.textName(forFieldNumber: number) }
    }

    /// Returns the JSON name for the given field number.
    ///
    /// The returned `UTF8Name` borrows storage owned by `self` and is valid only while this schema remains alive.
    package func jsonName(forFieldNumber number: UInt32) -> UTF8Name? {
        withReflectionTable { $0.jsonName(forFieldNumber: number) }
    }

    /// Returns the field number for the given text name.
    package func fieldNumber(forTextName name: String) -> UInt32? {
        withReflectionTable { $0.fieldNumber(forTextName: name) }
    }

    /// Returns the field number for the given JSON name.
    package func fieldNumber(forJSONName name: String) -> UInt32? {
        withReflectionTable { $0.fieldNumber(forJSONName: name) }
    }

    /// Returns a value indicating whether or not the given field name is reserved.
    package func isFieldNameReserved(_ name: String) -> Bool {
        withReflectionTable { $0.isNameReserved(name) }
    }

    /// Returns a value indicating whether or not the given field number is reserved.
    package func isFieldNumberReserved(_ number: UInt32) -> Bool {
        withReflectionTable { $0.isNumberReserved(number) }
    }
}

/// The size, in bytes, of the header the describes the overall message schema.
private var messageSchemaHeaderSize: Int { 31 }

/// Bit 6 of byte 9 (bit 20 of the 3-byte base-128 integer at bytes 7-9), set when no non-extension field of the message
/// can directly or transitively be uninitialized.
private let hasNoTransitiveRequiredFieldsBitMask: UInt8 = 0x40
private let hasNoTransitiveRequiredFieldsWordMask = Int(hasNoTransitiveRequiredFieldsBitMask) << 14

/// The size, in bytes, of an encoded field schema in the static string representation.
var fieldSchemaSize: Int { 13 }

extension MessageSchema {
    /// Iterates over the field schemas in the schema string.
    package struct FieldIterator: IteratorProtocol {
        // This implementation originally used `Slice<UnsafeRawBufferPointer>`, but it is
        // _significantly_ slower in debug mode and still measurably slower in release mode.
        let baseAddress: UnsafeRawPointer
        var offset: Int
        let end: Int

        init(fields: Slice<UnsafeRawBufferPointer>) {
            self.baseAddress = fields.base.baseAddress!
            self.offset = fields.startIndex
            self.end = fields.endIndex
        }

        package mutating func next() -> Field? {
            guard offset < end else { return nil }
            let fieldPtr = baseAddress + offset
            offset += fieldSchemaSize
            return Field(start: fieldPtr, count: fieldSchemaSize)
        }
    }

    /// Returns a field iterator over the schemas of the fields in the message, in field number order.
    func makeFieldIterator() -> FieldIterator {
        let endOffset = messageSchemaHeaderSize + fieldCount * fieldSchemaSize
        return FieldIterator(fields: self.schema[messageSchemaHeaderSize..<endOffset])
    }

    /// Returns a sequence that represents the schemas of the fields in the message, in field number order.
    package var fields: IteratorSequence<FieldIterator> {
        // For ease of iteration, we strip off the message schema header at the beginning and the
        // message name at the end, leaving only the slice containing the fixed-size field schemas.
        IteratorSequence(makeFieldIterator())
    }

    /// Returns the schema for the field with the given number in the message, or nil if the field is not defined.
    @usableFromInline package subscript(fieldNumber number: UInt32) -> Field? {
        guard number > 0 else { return nil }
        if number < denseBelow {
            let index = messageSchemaHeaderSize + (Int(number) - 1) * fieldSchemaSize
            return Field(slice: schema[index..<(index + fieldSchemaSize)])
        }

        var low = Int(denseBelow - 1)
        var high = fieldCount - 1
        while high >= low {
            let mid = (high + low) / 2
            let index = messageSchemaHeaderSize + mid * fieldSchemaSize
            let field = Field(slice: schema[index..<(index + fieldSchemaSize)])
            if number == field.fieldNumber {
                return field
            }
            if field.fieldNumber < number {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return nil
    }

    /// Returns the zero-based index of the given field in this message's schema.
    ///
    /// - Precondition: `field` must be a non-extension field belonging to this `MessageSchema`.
    @inline(__always)
    package func fieldIndex(of field: Field) -> Int {
        let byteOffset = field.buffer.baseAddress! - schema.baseAddress! - messageSchemaHeaderSize
        assert(
            byteOffset >= 0
                && byteOffset < fieldCount * fieldSchemaSize
                && byteOffset.isMultiple(of: fieldSchemaSize),
            "Field does not belong to this MessageSchema"
        )
        return byteOffset / fieldSchemaSize
    }

    /// Returns the message schema for the given field.
    ///
    /// - Precondition: The field must be a message, group, or map field.
    @usableFromInline
    package func messageSchema(for field: Field) -> MessageSchema {
        let index = field.submessageIndex
        if let subschemaCache {
            return subschemaCache.messageSchema(at: index) {
                resolveMessageSchema(forSubmessageIndex: index)
            }
        }
        return resolveMessageSchema(forSubmessageIndex: index)
    }

    private func resolveMessageSchema(forSubmessageIndex index: Int) -> MessageSchema {
        switch submessageOrEnumResolver(SubmessageOrEnumToken(index: index)) {
        case nil:
            #if arch(wasm32) || hasFeature(Embedded)
            preconditionFailure(
                "Missing message schema; implicit weak linkage fallbacks are not supported on this platform"
            )
            #else
            // If the resolver returned nil, then the protos must have been
            // generated with weak imports and the schema was dropped by the
            // linker. Substitute the placeholder message, which will correctly
            // handle all fields during binary decoding and encoding (by using
            // unknown fields).
            return SwiftProtobuf_ImplicitWeakMessage.messageSchema
            #endif
        case .message(let subSchema)?:
            return subSchema
        case .enum?:
            preconditionFailure("Field should have a message schema; this is a generator bug")
        }
    }

    /// Returns the enum schema for the given field.
    ///
    /// - Precondition: The field must be an enum field.
    @usableFromInline
    func enumSchema(for field: Field) -> EnumSchema {
        let index = field.submessageIndex
        if let subschemaCache {
            return subschemaCache.enumSchema(at: index) {
                resolveEnumSchema(forSubmessageIndex: index)
            }
        }
        return resolveEnumSchema(forSubmessageIndex: index)
    }

    private func resolveEnumSchema(forSubmessageIndex index: Int) -> EnumSchema {
        switch submessageOrEnumResolver(SubmessageOrEnumToken(index: index)) {
        case nil:
            #if arch(wasm32) || hasFeature(Embedded)
            preconditionFailure(
                "Missing enum schema; implicit weak linkage fallbacks are not supported on this platform"
            )
            #else
            // If the resolver returned nil, then the protos must have been
            // generated with weak imports and the schema was dropped by the
            // linker. Substitute the placeholder enum, which will correctly
            // handle all operations.
            return SwiftProtobuf_ImplicitWeakEnum.enumSchema
            #endif
        case .enum(let enumSchema)?:
            return enumSchema
        case .message?:
            preconditionFailure("Field should have an enum schema; this is a generator bug")
        }
    }

    /// Returns the submessage schema for the field with the given field number.
    ///
    /// - Precondition: The field number must exist and be a message, group, or map field.
    @_spi(ForGeneratedCodeOnly)
    public func submessageSchema(for fieldNumber: Int) -> MessageSchema {
        guard let field = self[fieldNumber: UInt32(fieldNumber)] else {
            preconditionFailure("Missing schema for field \(fieldNumber)")
        }
        return messageSchema(for: field)
    }

    /// Returns the enum schema for the field with the given field number.
    ///
    /// - Precondition: The field number must exist and be an enum field.
    @_spi(ForGeneratedCodeOnly)
    public func enumSchema(for fieldNumber: Int) -> EnumSchema {
        guard let field = self[fieldNumber: UInt32(fieldNumber)] else {
            preconditionFailure("Missing schema for field \(fieldNumber)")
        }
        return enumSchema(for: field)
    }

    /// Compares two messages of this schema for equality.
    ///
    /// This method is used when weak imports are enabled; it accesses the message storage of the operands via message
    /// witnesses rather than calling `==` directly on the messages, avoiding strong references to weakly imported
    /// message types and their `Equatable` conformance.
    @_spi(ForGeneratedCodeOnly)
    public func areEqual(_ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer) -> Bool {
        if isHeapBacked {
            let ls = lhs.load(as: Unmanaged<MessageStorage>.self)
            let rs = rhs.load(as: Unmanaged<MessageStorage>.self)
            if ls.toOpaque() == rs.toOpaque() {
                return true
            }
            return ls._withUnsafeGuaranteedRef { l in
                rs._withUnsafeGuaranteedRef { r in
                    l.makeStorageView().isEqual(to: r.makeStorageView())
                }
            }
        }
        let lView = MessageStorageView(unmanagedSchema: .passUnretained(self), base: lhs)
        let rView = MessageStorageView(unmanagedSchema: .passUnretained(self), base: rhs)
        return lView.isEqual(to: rView)
    }
}

/// An opaque token that is used to ask a message for the metatype of one of its submessage or enum fields.
@_spi(ForGeneratedCodeOnly)
public struct SubmessageOrEnumToken: Sendable, Equatable {
    /// The index that identifies the submessage or enum type being requested.
    public let index: Int
}

/// Represents either a message or enum schema returned by the resolver for a message.
@_spi(ForGeneratedCodeOnly)
public enum SubmessageOrEnumSchema {
    case message(MessageSchema)
    case `enum`(EnumSchema)
}

extension MessageSchema {
    /// Provides access to the properties of a field's schema based on a slice of the raw message schema string.
    @usableFromInline
    package struct Field {
        /// Describes the presence information of a field, translated from its raw bytecode representation.
        enum Presence: Sendable, Equatable {
            /// The byte offset and mask of the has-bit for this field that is not a oneof member.
            case hasBit(byteOffset: Int, mask: UInt8)

            /// The byte offset of the 32-bit integer that holds the field number of the currently set oneof member.
            case oneOfMember(Int)

            fileprivate init(rawValue: Int, hasBitsOffset: Int) {
                // The raw value needs to be treated as a 14-bit signed integer where the MSB (bit 13)
                // acts as the sign bit. Therefore, we need to check the range of the value to
                // determine if it's a oneof (0x2000...0x3fff) or not (0x0000...0x1fff), then
                // sign-extend it to 16 bits so that we can correctly take its inverse.
                if rawValue >= 0x2000 {
                    self = .oneOfMember(Int(~(UInt16(rawValue) | 0xc000)))
                } else {
                    self = .hasBit(byteOffset: hasBitsOffset + (rawValue >> 3), mask: 1 << UInt8(rawValue & 7))
                }
            }
        }

        /// The rebased slice of `MessageSchema.schema` that describes the schema of this field.
        fileprivate let buffer: UnsafeRawBufferPointer

        /// The number of the field whose schema is being described.
        @usableFromInline package var fieldNumber: UInt32 {
            // The schema ensures that there will always be at least 8 bytes that we can read here, so
            // we can do a single memory read and mask off what we don't need.
            let rawBits = UInt64(littleEndian: buffer.loadUnaligned(fromByteOffset: 0, as: UInt64.self))
            return UInt32(
                truncatingIfNeeded: (rawBits & 0x00_0000_007f)
                    | ((rawBits & 0x00_0000_7f00) >> 1)
                    | ((rawBits & 0x00_007f_0000) >> 2)
                    | ((rawBits & 0x00_7f00_0000) >> 3)
                    | ((rawBits & 0x07_0000_0000) >> 4)
            )
        }

        /// The raw 21-bit payload of the offset/index field (Bytes 5-7).
        private var rawOffsetOrIndex: Int {
            fixed3ByteBase128(in: buffer, atByteOffset: 5)
        }

        /// The storage bucket of the field.
        package var storageBucket: StorageBucket {
            StorageBucket(rawValue: UInt8(rawOffsetOrIndex >> 18))
        }

        /// The masked offset or zero-based index of the field.
        package var offsetOrIndexValue: Int {
            rawOffsetOrIndex & 0x3ffff
        }

        /// The raw presence value.
        ///
        /// For `oneof` fields, this is the bitwise inverse of the _byte_ offset in storage where the populated `oneof`
        /// member's field number is stored. For non-`oneof` fields, this is the index of the has-bit for this field.
        var rawPresence: Int {
            fixed2ByteBase128(in: buffer, atByteOffset: 8)
        }

        /// The index that is used when requesting the metatype of this field from its containing message.
        var submessageIndex: Int {
            fixed2ByteBase128(in: buffer, atByteOffset: 10)
        }

        /// The raw type of the field as it is represented on the wire.
        var rawFieldType: RawFieldType {
            RawFieldType(rawValue: buffer.load(fromByteOffset: 12, as: UInt8.self))
        }

        /// Mode properties of the field.
        var fieldMode: FieldMode {
            FieldMode(rawValue: buffer.load(fromByteOffset: 4, as: UInt8.self) & 0x78)
        }

        /// The wire format used by this field.
        var wireFormat: WireFormat {
            switch rawFieldType {
            case .bool: return .varint
            case .bytes: return .lengthDelimited
            case .double: return .fixed64
            case .enum: return .varint
            case .fixed32: return .fixed32
            case .fixed64: return .fixed64
            case .float: return .fixed32
            case .group: return .startGroup
            case .int32: return .varint
            case .int64: return .varint
            case .message: return .lengthDelimited
            case .sfixed32: return .fixed32
            case .sfixed64: return .fixed64
            case .sint32: return .varint
            case .sint64: return .varint
            case .string: return .lengthDelimited
            case .uint32: return .varint
            case .uint64: return .varint
            default: preconditionFailure("Unreachable")
            }
        }

        /// The in-memory stride of a value of this field's type on the current platform.
        @usableFromInline var scalarStride: Int {
            switch rawFieldType {
            case .double: return MemoryLayout<Double>.stride
            case .float: return MemoryLayout<Float>.stride
            case .int64, .sfixed64, .sint64: return MemoryLayout<Int64>.stride
            case .uint64, .fixed64: return MemoryLayout<UInt64>.stride
            case .int32, .sfixed32, .sint32, .enum: return MemoryLayout<Int32>.stride
            case .fixed32, .uint32: return MemoryLayout<UInt32>.stride
            case .bool: return MemoryLayout<Bool>.stride
            case .string: return MemoryLayout<String>.stride
            case .group, .message: return MemoryLayout<MessageStorage>.stride
            case .bytes: return MemoryLayout<Data>.stride
            default: preconditionFailure("Unreachable")
            }
        }

        /// Creates a new field schema from the given slice of a message's field schema string.
        init(slice: Slice<UnsafeRawBufferPointer>) {
            self.buffer = UnsafeRawBufferPointer(rebasing: slice)
        }

        /// Creates a new field schema from a raw pointer and count.
        init(start: UnsafeRawPointer, count: Int) {
            self.buffer = UnsafeRawBufferPointer(start: start, count: count)
        }

        /// Creates a new field layout from the given string that describes exactly one field.
        ///
        /// This initializer is used by generated code to represent extension fields.
        init(layout: StaticString) {
            self.buffer = UnsafeRawBufferPointer(start: layout.utf8Start, count: layout.utf8CodeUnitCount)
        }
    }
}

/// The type of a field as it is represented on the wire.
package struct RawFieldType: RawRepresentable, Equatable, Hashable, Sendable {
    package static var double: Self { .init(rawValue: 1) }
    package static var float: Self { .init(rawValue: 2) }
    package static var int64: Self { .init(rawValue: 3) }
    package static var uint64: Self { .init(rawValue: 4) }
    package static var int32: Self { .init(rawValue: 5) }
    package static var fixed64: Self { .init(rawValue: 6) }
    package static var fixed32: Self { .init(rawValue: 7) }
    package static var bool: Self { .init(rawValue: 8) }
    package static var string: Self { .init(rawValue: 9) }
    package static var group: Self { .init(rawValue: 10) }
    package static var message: Self { .init(rawValue: 11) }
    package static var bytes: Self { .init(rawValue: 12) }
    package static var uint32: Self { .init(rawValue: 13) }
    package static var `enum`: Self { .init(rawValue: 14) }
    package static var sfixed32: Self { .init(rawValue: 15) }
    package static var sfixed64: Self { .init(rawValue: 16) }
    package static var sint32: Self { .init(rawValue: 17) }
    package static var sint64: Self { .init(rawValue: 18) }

    package let rawValue: UInt8

    package init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Note that the three least-significant bits of this value are not used because this value is packed into the high
/// byte of the field number, which uses those bits.
package struct FieldMode: RawRepresentable, Equatable, Hashable, Sendable {
    /// Describes the cardinality of a field (whether it represents a scalar value, an array of values, or a mapping
    /// between values).
    package struct Cardinality: RawRepresentable, Equatable, Hashable, Sendable {
        package static var scalar: Self { .init(rawValue: 0b000_0000) }
        package static var array: Self { .init(rawValue: 0b000_1000) }
        package static var map: Self { .init(rawValue: 0b001_0000) }

        package let rawValue: UInt8

        package init(rawValue: UInt8) {
            self.rawValue = rawValue
        }
    }

    /// The cardinality of a field.
    package var cardinality: Cardinality {
        get { .init(rawValue: rawValue & 0b001_1000) }
        set { self = .init(rawValue: rawValue & ~0b001_1000 | newValue.rawValue) }
    }

    /// Indicates whether or not the field uses packed representation on the wire by default.
    package var isPacked: Bool {
        get { rawValue & 0b010_0000 != 0 }
        set { self = .init(rawValue: rawValue & ~0b010_0000 | (newValue ? 0b010_0000 : 0)) }
    }

    /// Indicates whether or not the field is an extension field.
    package var isExtension: Bool {
        get { rawValue & 0b100_0000 != 0 }
        set { self = .init(rawValue: rawValue & ~0b100_0000 | (newValue ? 0b100_0000 : 0)) }
    }

    package let rawValue: UInt8

    package init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Represents the extensibility of the message.
package struct ExtensibilityMode: RawRepresentable, Equatable, Hashable, Sendable {
    /// The message is not extensible (it does not declare any extension ranges).
    package static var nonextensible: Self { .init(rawValue: 0b000_0000) }

    /// The message is extensible (it declares extension ranges).
    package static var extensible: Self { .init(rawValue: 0b010_0000) }

    /// The message is a map entry and is thus not extensible.
    package static var mapEntry: Self { .init(rawValue: 0b100_0000) }

    /// The message is extensible and its extensions fields use message set wire format.
    package static var messageSet: Self { .init(rawValue: 0b110_0000) }

    /// The bitmask used to isolate the extensibility mode in the schema representation.
    package static var bitMask: UInt8 { 0b0110_0000 }

    package let rawValue: UInt8

    package init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// The indices of buckets in the storage buffer that hold values with unstable sizes (i.e., sizes not known when the
/// code is generated).
package struct StorageBucket: RawRepresentable, Equatable, Hashable, Sendable {
    /// Primitive values have their offsets precomputed.
    package static var stable: Self { .init(rawValue: 0) }

    /// The bucket for repeated fields (represented in Swift as `Array`).
    package static var repeated: Self { .init(rawValue: 1) }

    /// The bucket for map fields (represented in Swift as `Dictionary`).
    package static var map: Self { .init(rawValue: 2) }

    /// The bucket for singular message fields (represented in Swift as their concrete message type).
    package static var message: Self { .init(rawValue: 3) }

    /// The bucket for singular string fields (represented in Swift as `String`).
    package static var string: Self { .init(rawValue: 4) }

    /// The bucket for singular bytes fields (represented in Swift as `Data`).
    package static var bytes: Self { .init(rawValue: 5) }

    package let rawValue: UInt8

    package init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

// Convenience typealiases that hide the fact that we're using an arbitrarily chosen type to
// represent all fields of the same "shape" when computing bucket sizes.
@usableFromInline typealias RepeatedFieldForLayout = [Any]
@usableFromInline typealias MapFieldForLayout = [Int: Int]
@usableFromInline typealias SingularMessageFieldForLayout = AnyObject
