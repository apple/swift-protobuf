// Sources/SwiftProtobuf/Message.swift - Message support
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//

/// The protocol which all generated protobuf messages implement. ``Message`` is the protocol type you should use
/// whenever you need an argument or variable which holds "some message".
///
/// Generated messages also implement `Hashable`, and thus `Equatable`. However, the protocol conformance is declared on
/// a different protocol. This allows you to use ``Message`` as a type directly:
///
///     func consume(message: Message) { ... }
///
/// Instead of needing to use it as a type constraint on a generic declaration:
///
///     func consume<M: Message>(message: M) { ... }
///
/// If you need to convince the compiler that your message is `Hashable` so you can insert it into a `Set` or use it as
/// a `Dictionary` key, use a generic declaration with a type constraint:
///
///     func insertIntoSet<M: Message & Hashable>(message: M) {
///         mySet.insert(message)
///     }
///
/// The actual functionality is implemented either in the generated code or in default implementations of the below
/// methods and properties.
@preconcurrency
public protocol Message: Sendable, Equatable, Hashable, CustomDebugStringConvertible {
    /// Creates a new message with all of its fields initialized to their default values.
    init()

    // Metadata
    // Basic facts about this class and the proto message it was generated from
    // Used by various encoders and decoders

    /// The fully-scoped name of the message from the original .proto file, including any relevant package name.
    static var protoMessageName: String { get }

    /// The schema that describes this message.
    ///
    /// The schema describes the layout of the message with only enough detail that the Swift protobuf runtime library
    /// can serialize and parse the message in all the required formats. It is *not* a full descriptor.
    var messageSchema: MessageSchema { get }

    // Standard utility properties and methods.
    // Most of these are simple wrappers on top of the visitor machinery.
    // They are implemented in the protocol, not in the generated structs,
    // so can be overridden in user code by defining custom extensions to
    // the generated struct.

    /// An implementation of hash(into:) to provide conformance with the `Hashable` protocol.
    func hash(into hasher: inout Hasher)

    /// Helper to compare ``Message``s when not having a specific type to use normal `Equatable`. `Equatable` is
    /// provided with specific generated types.
    func isEqualTo(message: any Message) -> Bool

    /// Returns an unretained reference to the backing `MessageStorage` object for heap-backed messages, or `nil` for
    /// inline-stored messages.
    ///
    /// This is an implementation detail of the runtime; users should not call it. The return type is an optional
    /// unretained class-bound existential because the true SPI type cannot be used in a protocol requirement. Callers
    /// must guarantee the receiver remains alive for the duration of any use of the returned reference.
    func _protobuf_heapStorage(accessToken: MessageStorageToken) -> Unmanaged<AnyObject>?

    /// Ensures unique ownership of the backing `MessageStorage` for heap-backed messages and returns an unretained
    /// reference to it, or `nil` for inline-stored messages.
    ///
    /// This is an implementation detail of the runtime; users should not call it. Callers must guarantee the receiver
    /// remains alive and is not mutated in a way that replaces its storage for the duration of any use of the returned
    /// reference.
    mutating func _protobuf_ensureUniqueHeapStorage(accessToken: MessageStorageToken) -> Unmanaged<AnyObject>?
}

extension Message {
    public func _protobuf_heapStorage(accessToken: MessageStorageToken) -> Unmanaged<AnyObject>? {
        nil
    }

    public mutating func _protobuf_ensureUniqueHeapStorage(accessToken: MessageStorageToken) -> Unmanaged<AnyObject>? {
        nil
    }
    public static var protoMessageName: String {
        fatalError("protoMessageName is only supported on GeneratedMessage")
    }

    public func isEqualTo(message: any Message) -> Bool {
        guard let other = message as? Self else {
            return false
        }
        return self == other
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        if let l = lhs._protobuf_heapStorage(accessToken: MessageStorageToken()) {
            let r = rhs._protobuf_heapStorage(accessToken: MessageStorageToken())!
            if l.toOpaque() == r.toOpaque() {
                return true
            }
            defer {
                _fixLifetime(lhs)
                _fixLifetime(rhs)
            }
            assert(l._withUnsafeGuaranteedRef { $0 is MessageStorage })
            assert(r._withUnsafeGuaranteedRef { $0 is MessageStorage })
            let lView = unsafeBitCast(l, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef {
                $0.makeStorageView()
            }
            let rView = unsafeBitCast(r, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef {
                $0.makeStorageView()
            }
            return lView.isEqual(to: rView)
        }
        let schema = lhs.messageSchema
        precondition(!schema.isHeapBacked)
        return withUnsafePointer(to: lhs) { lPtr in
            withUnsafePointer(to: rhs) { rPtr in
                let lView = MessageStorageView(
                    unmanagedSchema: .passUnretained(schema),
                    base: UnsafeRawPointer(lPtr)
                )
                let rView = MessageStorageView(
                    unmanagedSchema: .passUnretained(schema),
                    base: UnsafeRawPointer(rPtr)
                )
                return lView.isEqual(to: rView)
            }
        }
    }

    public func hash(into hasher: inout Hasher) {
        withStorageView { $0.hash(into: &hasher) }
    }

    /// True if all required fields (if any) on this message and any nested messages (recursively) have values set;
    /// otherwise, false.
    public var isInitialized: Bool {
        withStorageView { $0.isMessageInitializedRecursive }
    }

    /// Some formats include enough information to transport fields that were not known at generation time. When
    /// encountered, they are stored here.
    public var unknownFields: UnknownStorage {
        get {
            withStorageView { $0.rareStorage?.unknownFields ?? UnknownStorage() }
        }
        set {
            if newValue.data.isEmpty && withStorageView({ $0.rareStorage == nil }) {
                return
            }
            withMutableStorageView { $0.uniqueRareStorage().unknownFields = newValue }
        }
        _modify {
            let rare = withMutableStorageView { $0.uniqueRareStorage() }
            yield &rare.unknownFields
        }
    }

    /// A description generated by recursively visiting all fields in the message, including messages.
    public var debugDescription: String {
        #if DEBUG
        // TODO Ideally there would be something like serializeText() that can
        // take a prefix so we could do something like:
        //   [class name](
        //      [text format]
        //   )
        #if hasFeature(Embedded)
        let className = String(protobufUTF8Name: messageSchema.messageName)
        #else
        let className = String(reflecting: type(of: self))
        #endif
        let header = "\(className):\n"
        return header + textFormatString()
        #elseif hasFeature(Embedded)
        return String(protobufUTF8Name: messageSchema.messageName)
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    /// Creates an instance of the message type on which this method is called, executes the given block passing the
    /// message in as its sole `inout` argument, and then returns the message.
    ///
    /// This method acts essentially as a "builder" in that the initialization of the message is captured within the
    /// block, allowing the returned value to be set in an immutable variable. For example,
    ///
    ///     let msg = MyMessage.with { $0.myField = "foo" }
    ///     msg.myOtherField = 5  // error: msg is immutable
    ///
    /// - Parameter populator: A block or function that populates the new message, which is passed into the block as an
    ///   `inout` argument.
    /// - Returns: The message after execution of the block.
    public static func with(
        _ populator: (inout Self) throws -> Void
    ) rethrows -> Self {
        var message = Self()
        try populator(&message)
        return message
    }
}

extension Message {
    /// Convenience wrapper for internal runtime code to borrow a read-only `MessageStorageView` and return a value from
    /// `body`.
    @inline(__always)
    internal func withStorageView<Result>(
        _ body: (MessageStorageView) throws -> Result
    ) rethrows -> Result {
        if let raw = _protobuf_heapStorage(accessToken: MessageStorageToken()) {
            defer { _fixLifetime(self) }
            assert(raw._withUnsafeGuaranteedRef { $0 is MessageStorage })
            let view = unsafeBitCast(raw, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef {
                $0.makeStorageView()
            }
            return try body(view)
        }
        let schema = messageSchema
        precondition(!schema.isHeapBacked)
        return try withUnsafePointer(to: self) { ptr in
            let view = MessageStorageView(
                unmanagedSchema: .passUnretained(schema),
                base: UnsafeRawPointer(ptr)
            )
            return try body(view)
        }
    }

    /// Convenience wrapper for internal runtime code to borrow a `MutableMessageStorageView` and return a value from
    /// `body`.
    @inline(__always)
    internal mutating func withMutableStorageView<Result>(
        _ body: (inout MutableMessageStorageView) throws -> Result
    ) rethrows -> Result {
        if let raw = _protobuf_ensureUniqueHeapStorage(accessToken: MessageStorageToken()) {
            defer { _fixLifetime(self) }
            assert(raw._withUnsafeGuaranteedRef { $0 is MessageStorage })
            var view = unsafeBitCast(raw, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef {
                $0.makeUniqueMutableStorageView()
            }
            return try body(&view)
        }
        let schema = messageSchema
        precondition(!schema.isHeapBacked)
        return try withUnsafeMutablePointer(to: &self) { ptr in
            var view = MutableMessageStorageView(
                unmanagedSchema: .passUnretained(schema),
                base: UnsafeMutableRawPointer(ptr)
            )
            return try body(&view)
        }
    }

    /// Convenience method for generated code to retrieve the underlying storage for the extensions of a message.
    @_spi(ForGeneratedCodeOnly)
    public func _protobuf_extensionStorage() -> RareStorage {
        // If the message has never allocated rare storage, return the shared empty storage
        // instead of allocating; callers only read from it.
        withStorageView { $0.rareStorage ?? .empty }
    }

    /// Convenience method for generated code to retrieve the underlying storage for the extensions of a message,
    /// ensuring that it is unique for mutation.
    @_spi(ForGeneratedCodeOnly)
    public mutating func _protobuf_uniqueExtensionStorage() -> RareStorage {
        withMutableStorageView { $0.uniqueRareStorage() }
    }

    /// Convenience method for generated code to clear an extension field without allocating rare storage or triggering
    /// a copy-on-write copy if the extension is not set.
    @_spi(ForGeneratedCodeOnly)
    public mutating func _protobuf_clearExtensionValue(of ext: ExtensionSchema) {
        guard withStorageView({ $0.rareStorage?.hasValue(for: ext) == true }) else {
            return
        }
        _protobuf_uniqueExtensionStorage().clearValue(of: ext)
    }
}
