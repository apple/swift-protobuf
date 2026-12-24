// Sources/SwiftProtobuf/MessageWitnesses.swift - Concrete message runtime witnesses
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Operations performed by the runtime on messages without knowing their concrete type at compile time.
///
// -----------------------------------------------------------------------------

/// The set of operations that the runtime requests generated code to perform on messages without knowing their concrete
/// type at compile time.
///
/// Since functions cannot be specialized directly in Swift, this enum acts as a generic namespace for runtime support
/// functions that operate on concrete message types.
@_spi(ForGeneratedCodeOnly)
public enum MessageWitnesses<T: Message> {
    public static func perform(_ operation: MessageWitnessOperation) {
        // Keep `perform` itself tiny by outlining closure-bearing cases so recursive `MessageStorage.deinit`
        // does not carry a large `-Onone` stack frame across deep message graphs.
        switch operation {
        case .directMessageDeinitialize(let pointer):
            pointer.bindMemory(to: T.self, capacity: 1).deinitialize(count: 1)

        case .slotMessageInitializeDefault(let pointer), .directMessageInitializeDefault(let pointer):
            pointer.bindMemory(to: T.self, capacity: 1).initialize(to: T())

        case .directMessageCopyInitialize(let source, let destination):
            destination.bindMemory(to: T.self, capacity: 1).initialize(
                to: source.bindMemory(to: T.self, capacity: 1).pointee
            )

        case .slotMessageInitializeAndVisit(let pointer, let request),
            .directMessageInitializeAndVisit(let pointer, let request):
            initializeAndVisit(pointer: pointer, request: request)

        case .slotMessageWithMutableStorageView(let pointer, let context, let visitor),
            .directMessageWithMutableStorageView(let pointer, let context, let visitor):
            withMutableStorageView(pointer: pointer, context: context, visitor: visitor)

        case .directMessageGetLayout(let result):
            result.pointee = DirectMessageLayout(
                size: MemoryLayout<T>.size,
                alignment: MemoryLayout<T>.alignment,
                rareOffset: MessageStorage.rareOffsetFromElements,
                inlineBoxStorageOffset: 0
            )

        case .arrayInitialize(let pointer):
            pointer.bindMemory(to: [T].self, capacity: 1).initialize(to: [])

        case .arrayDeinitialize(let pointer):
            pointer.bindMemory(to: [T].self, capacity: 1).deinitialize(count: 1)

        case .arrayCopyInitialize(let source, let destination):
            destination.bindMemory(to: [T].self, capacity: 1).initialize(
                to: source.bindMemory(to: [T].self, capacity: 1).pointee
            )

        case .arrayGetCount(let pointer, let result):
            result.pointee = pointer.bindMemory(to: [T].self, capacity: 1).pointee.count

        case .arrayElementWithStorageView(let pointer, let request):
            arrayElementWithStorageView(
                pointer: pointer,
                index: request.pointee.index,
                context: request.pointee.context,
                visitor: request.pointee.visitor
            )

        case .arrayAppendAndVisit(let pointer, let context, let visitor):
            arrayAppendAndVisit(pointer: pointer, context: context, visitor: visitor)

        case .arrayElementGetHeapStorage(let pointer, let index, let result):
            if let raw = pointer.bindMemory(to: [T].self, capacity: 1).pointee[index]
                ._protobuf_heapStorage(accessToken: MessageStorageToken())
            {
                assert(raw._withUnsafeGuaranteedRef { $0 is MessageStorage })
                result.pointee = unsafeBitCast(raw, to: Unmanaged<MessageStorage>.self)
            } else {
                result.pointee = nil
            }

        case .arrayAppendUniqueHeapStorage(let pointer, let result):
            var message = T()
            if let raw = message._protobuf_ensureUniqueHeapStorage(accessToken: MessageStorageToken()) {
                assert(raw._withUnsafeGuaranteedRef { $0 is MessageStorage })
                pointer.bindMemory(to: [T].self, capacity: 1).pointee.append(message)
                result.pointee = unsafeBitCast(raw, to: Unmanaged<MessageStorage>.self)
            } else {
                result.pointee = nil
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    @inline(never)
    private static func initializeAndVisit(
        pointer: UnsafeMutableRawPointer,
        request: UnsafeMutablePointer<MutableVisitRequest>
    ) {
        var message = T()
        let succeeded = message.withMutableStorageView { view in
            withUnsafeMutablePointer(to: &view) { request.pointee.visitor($0, request.pointee.context) }
        }
        request.pointee.succeeded = succeeded
        if succeeded {
            pointer.bindMemory(to: T.self, capacity: 1).initialize(to: message)
        }
    }

    @inline(never)
    private static func withMutableStorageView(
        pointer: UnsafeMutableRawPointer,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        _ = pointer.bindMemory(to: T.self, capacity: 1).pointee.withMutableStorageView { view in
            withUnsafeMutablePointer(to: &view) { visitor($0, context) }
        }
    }

    @inline(never)
    private static func arrayElementWithStorageView(
        pointer: UnsafeRawPointer,
        index: Int,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.StorageViewVisitor
    ) {
        pointer.bindMemory(to: [T].self, capacity: 1).pointee[index].withStorageView { view in
            withUnsafePointer(to: view) { visitor($0, context) }
        }
    }

    @inline(never)
    private static func arrayAppendAndVisit(
        pointer: UnsafeMutableRawPointer,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        let arrayPointer = pointer.bindMemory(to: [T].self, capacity: 1)
        let index = arrayPointer.pointee.count
        arrayPointer.pointee.append(T())
        _ = arrayPointer.pointee[index].withMutableStorageView { view in
            withUnsafeMutablePointer(to: &view) { visitor($0, context) }
        }
    }
}

/// Layout metadata returned by `.directMessageGetLayout` during `MessageSchema.init`.
@_spi(ForGeneratedCodeOnly)
public struct DirectMessageLayout {
    public var size: Int
    public var alignment: Int
    /// Byte offset of `rare: RareStorage?` relative to the storage buffer base (`>= 0` for inline shapes, `< 0` for
    /// heap `MessageStorage`).
    public var rareOffset: Int16
    /// Byte offset of the `Storage` element inside `BoxedInlineStorage<Storage>`, or `0` for heap-backed messages.
    public var inlineBoxStorageOffset: Int16

    public init(size: Int, alignment: Int, rareOffset: Int16, inlineBoxStorageOffset: Int16) {
        self.size = size
        self.alignment = alignment
        self.rareOffset = rareOffset
        self.inlineBoxStorageOffset = inlineBoxStorageOffset
    }
}

/// Stack-allocated parameters for `.arrayElementWithStorageView` so `MessageWitnessOperation` stays `<= 32` bytes.
@_spi(ForGeneratedCodeOnly)
public struct ArrayElementVisitRequest {
    public let index: Int
    public let context: UnsafeMutableRawPointer
    public let visitor: MessageWitnessOperation.StorageViewVisitor

    init(index: Int, context: UnsafeMutableRawPointer, visitor: MessageWitnessOperation.StorageViewVisitor) {
        self.index = index
        self.context = context
        self.visitor = visitor
    }
}

/// Stack-allocated parameters for `.slotMessageInitializeAndVisit` and `.directMessageInitializeAndVisit`.
@_spi(ForGeneratedCodeOnly)
public struct MutableVisitRequest {
    public let context: UnsafeMutableRawPointer
    public let visitor: MessageWitnessOperation.MutableStorageViewVisitor
    public var succeeded: Bool = false

    init(context: UnsafeMutableRawPointer, visitor: MessageWitnessOperation.MutableStorageViewVisitor) {
        self.context = context
        self.visitor = visitor
    }
}

/// Compact precomputed field offsets and has-bits for a map entry working space (8 bytes).
@_spi(ForGeneratedCodeOnly)
public struct MapEntryLayout {
    private let _keyOffset: UInt16
    private let _keyHasByte: UInt8
    private let _keyHasMask: UInt8
    private let _valueOffset: UInt16
    private let _valueHasByte: UInt8
    private let _valueHasMask: UInt8

    @inline(__always) public var keyOffset: Int { Int(_keyOffset) }
    @inline(__always) public var keyHasBit: MessageStorage.HasBit { (Int(_keyHasByte), _keyHasMask) }
    @inline(__always) public var valueOffset: Int { Int(_valueOffset) }
    @inline(__always) public var valueHasBit: MessageStorage.HasBit { (Int(_valueHasByte), _valueHasMask) }

    init(schema: MessageSchema) {
        let keyField = KnownField.mapEntryKey(in: schema)
        let valueField = KnownField.mapEntryValue(in: schema)
        guard
            case .hasBit(let keyHasByteOffset, let keyHasBitMask) = schema.presence(of: keyField),
            case .hasBit(let valueHasByteOffset, let valueHasBitMask) = schema.presence(of: valueField)
        else {
            preconditionFailure("unreachable")
        }
        self._keyOffset = UInt16(schema.byteOffset(of: keyField))
        self._keyHasByte = UInt8(keyHasByteOffset)
        self._keyHasMask = keyHasBitMask
        self._valueOffset = UInt16(schema.byteOffset(of: valueField))
        self._valueHasByte = UInt8(valueHasByteOffset)
        self._valueHasMask = valueHasBitMask
    }
}

/// Stack-allocated parameters for `.mapNextElement` so `MessageWitnessOperation` stays `<= 32` bytes.
@_spi(ForGeneratedCodeOnly)
public struct MapNextElementParams {
    public let useDeterministicOrdering: Bool
    public let workingSpace: UnsafeMutablePointer<MutableMessageStorageView>
    public let layout: MapEntryLayout

    init(
        useDeterministicOrdering: Bool,
        workingSpace: UnsafeMutablePointer<MutableMessageStorageView>,
        layout: MapEntryLayout
    ) {
        self.useDeterministicOrdering = useDeterministicOrdering
        self.workingSpace = workingSpace
        self.layout = layout
    }
}

/// Stack-allocated parameters for `.mapInsertElement` so `MessageWitnessOperation` stays `<= 32` bytes.
@_spi(ForGeneratedCodeOnly)
public struct MapInsertElementParams {
    public let workingSpace: UnsafePointer<MessageStorageView>
    public let layout: MapEntryLayout
    public let wasDuplicate: UnsafeMutablePointer<Bool>?

    init(
        workingSpace: UnsafePointer<MessageStorageView>,
        layout: MapEntryLayout,
        wasDuplicate: UnsafeMutablePointer<Bool>?
    ) {
        self.workingSpace = workingSpace
        self.layout = layout
        self.wasDuplicate = wasDuplicate
    }
}

/// Stack-allocated parameters for `.mapContainsKey` so `MessageWitnessOperation` stays `<= 32` bytes.
@_spi(ForGeneratedCodeOnly)
public struct MapContainsKeyParams {
    public let workingSpace: UnsafePointer<MessageStorageView>
    public let layout: MapEntryLayout
    public let result: UnsafeMutablePointer<Bool>

    init(
        workingSpace: UnsafePointer<MessageStorageView>,
        layout: MapEntryLayout,
        result: UnsafeMutablePointer<Bool>
    ) {
        self.workingSpace = workingSpace
        self.layout = layout
        self.result = result
    }
}

/// The operations that the runtime requests from generated message types.
@_spi(ForGeneratedCodeOnly)
public enum MessageWitnessOperation {
    /// A non-capturing visitor invoked with a read-only storage view and an opaque caller context pointer.
    public typealias StorageViewVisitor =
        @convention(thin) (
            UnsafePointer<MessageStorageView>,
            UnsafeMutableRawPointer
        ) -> Void

    /// A non-capturing visitor invoked with a mutable storage view and an opaque caller context pointer.
    ///
    /// Returns `true` on success or `false` if the visitor recorded an error in `context` (so initialization operations
    /// leave the target slot uninitialized).
    public typealias MutableStorageViewVisitor =
        @convention(thin) (
            UnsafeMutablePointer<MutableMessageStorageView>,
            UnsafeMutableRawPointer
        ) -> Bool

    // MARK: - 1-pointer slot operations (Bucket 3 in MessageStorage and MapEntryWorkingSpace)

    /// Initializes the 1-pointer slot at `pointer` to a new uniquely owned message and invokes `request.visitor` with
    /// its mutable view. Sets `request.succeeded` and leaves `pointer` uninitialized if the visitor returns `false`.
    case slotMessageInitializeAndVisit(
        pointer: UnsafeMutableRawPointer,
        request: UnsafeMutablePointer<MutableVisitRequest>
    )

    /// Initializes the 1-pointer slot at `pointer` to a default-initialized instance of the concrete message type.
    case slotMessageInitializeDefault(pointer: UnsafeMutableRawPointer)

    /// Ensures the message in the 1-pointer slot at `pointer` is uniquely owned and invokes `visitor` with its
    /// `MutableMessageStorageView`.
    case slotMessageWithMutableStorageView(
        pointer: UnsafeMutableRawPointer,
        context: UnsafeMutableRawPointer,
        visitor: MutableStorageViewVisitor
    )

    // MARK: - Direct `T` operations (ExtensionValueStorage and weak-import oneof equality)

    /// Populates `result` with size, alignment, and inline layout offsets for the concrete Swift message type `T`.
    case directMessageGetLayout(result: UnsafeMutablePointer<DirectMessageLayout>)

    /// Initializes `pointer` (bound directly to `T`) to a new uniquely owned message and invokes `request.visitor` with
    /// its mutable view. Sets `request.succeeded` and leaves `pointer` uninitialized if the visitor returns `false`.
    case directMessageInitializeAndVisit(
        pointer: UnsafeMutableRawPointer,
        request: UnsafeMutablePointer<MutableVisitRequest>
    )

    /// Initializes `pointer` (bound directly to `T`) to a default-initialized instance of `T`.
    case directMessageInitializeDefault(pointer: UnsafeMutableRawPointer)

    /// Deinitializes a direct `T` instance at `pointer`.
    case directMessageDeinitialize(pointer: UnsafeMutableRawPointer)

    /// Initializes `destination` (bound directly to `T`) as a copy of the direct `T` instance at `source`.
    case directMessageCopyInitialize(source: UnsafeRawPointer, destination: UnsafeMutableRawPointer)

    /// Ensures the direct `T` instance at `pointer` is uniquely owned and invokes `visitor` with its
    /// `MutableMessageStorageView`.
    case directMessageWithMutableStorageView(
        pointer: UnsafeMutableRawPointer,
        context: UnsafeMutableRawPointer,
        visitor: MutableStorageViewVisitor
    )

    // MARK: - Repeated (`[T]`) operations

    /// Initializes `pointer` to contain a new, empty array of the concrete message type.
    case arrayInitialize(pointer: UnsafeMutableRawPointer)

    /// Deinitializes the array stored at `pointer`.
    case arrayDeinitialize(pointer: UnsafeMutableRawPointer)

    /// Initializes `destination` as a copy of the array at `source`.
    case arrayCopyInitialize(source: UnsafeRawPointer, destination: UnsafeMutableRawPointer)

    /// Populates `result` with the number of elements in the array stored at `pointer`.
    case arrayGetCount(pointer: UnsafeRawPointer, result: UnsafeMutablePointer<Int>)

    /// Invokes `visitor` with a read-only `MessageStorageView` for the element at `index` in `[T]` at `pointer`.
    case arrayElementWithStorageView(
        pointer: UnsafeRawPointer,
        request: UnsafePointer<ArrayElementVisitRequest>
    )

    /// Appends a new element to `[T]` at `pointer` and invokes `visitor` with its `MutableMessageStorageView`.
    case arrayAppendAndVisit(
        pointer: UnsafeMutableRawPointer,
        context: UnsafeMutableRawPointer,
        visitor: MutableStorageViewVisitor
    )

    /// Populates `result` with an unretained reference to the heap `MessageStorage` backing the element at `index` in
    /// `[T]` at `pointer`, or `nil` if the element uses inline or custom storage.
    case arrayElementGetHeapStorage(
        pointer: UnsafeRawPointer,
        index: Int,
        result: UnsafeMutablePointer<Unmanaged<MessageStorage>?>
    )

    /// If the element type uses heap `MessageStorage`, appends a newly allocated, uniquely owned empty instance to
    /// `[T]` at `pointer` and populates `result` with an unretained reference to it; otherwise leaves `[T]` unchanged
    /// and stores `nil`.
    case arrayAppendUniqueHeapStorage(
        pointer: UnsafeMutableRawPointer,
        result: UnsafeMutablePointer<Unmanaged<MessageStorage>?>
    )

    // MARK: - Map (`[K.Base: V.Base]`) operations

    /// Initializes `pointer` to contain a new, empty dictionary for a map field.
    case mapInitialize(pointer: UnsafeMutableRawPointer)

    /// Deinitializes the dictionary stored at `pointer`.
    case mapDeinitialize(pointer: UnsafeMutableRawPointer)

    /// Initializes `destination` as a copy of the map at `source`.
    case mapCopyInitialize(source: UnsafeRawPointer, destination: UnsafeMutableRawPointer)

    /// Populates the given pointers with the size and alignment in bytes of the iterator for the dictionary.
    case mapGetIteratorSize(
        useDeterministicOrdering: Bool,
        size: UnsafeMutablePointer<Int>,
        alignment: UnsafeMutablePointer<Int>
    )

    /// Initializes the iterator for a map field at `pointer` into the memory pointed to by `iterator`.
    case mapInitializeIterator(
        pointer: UnsafeMutableRawPointer,
        iterator: UnsafeMutableRawPointer,
        useDeterministicOrdering: Bool,
        descending: Bool
    )

    /// Deinitializes the iterator.
    case mapDeinitializeIterator(iterator: UnsafeMutableRawPointer, useDeterministicOrdering: Bool)

    /// Populates the fields in `workingSpace` with the next element in the map and advances `iterator`.
    case mapNextElement(
        iterator: UnsafeMutableRawPointer,
        params: UnsafePointer<MapNextElementParams>,
        success: UnsafeMutablePointer<Bool>
    )

    /// Inserts the key and value from `workingSpace` into the dictionary located at `pointer`.
    case mapInsertElement(
        pointer: UnsafeMutableRawPointer,
        params: UnsafePointer<MapInsertElementParams>
    )

    /// Populates `result` with `true` if the dictionary at `pointer` contains the key in `workingSpace`.
    case mapContainsKey(
        pointer: UnsafeRawPointer,
        params: UnsafePointer<MapContainsKeyParams>
    )

    /// Checks equality between two maps.
    case mapCheckEquality(lhs: UnsafeRawPointer, rhs: UnsafeRawPointer, result: UnsafeMutablePointer<Bool>)

    /// Hashes the map located at `pointer` into `hasher`.
    case mapHash(pointer: UnsafeRawPointer, hasher: UnsafeMutablePointer<Hasher>)
}
