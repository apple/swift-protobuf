// Sources/SwiftProtobuf/MessageStorageView+Witnesses.swift - Message/enum witness helpers
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Helper methods for calling message, enum, and map witness functions on `MessageStorageView` and
/// `MutableMessageStorageView`.
///
// -----------------------------------------------------------------------------

/// Whether to continue iterating or stop early when calling a witness `forEach...` helper.
enum IterationBehavior {
    case `continue`
    case stop
}

// MARK: - Submessage/enum field schema resolvers

extension MessageStorageView {
    /// Returns the message schema for the given field.
    ///
    /// - Precondition: The field must be a message, group, or map field.
    func messageSchema(for field: MessageSchema.Field) -> MessageSchema {
        withSchema { $0.messageSchema(for: field) }
    }

    /// Returns the enum schema for the given field.
    ///
    /// - Precondition: The field must be an enum field.
    func enumSchema(for field: MessageSchema.Field) -> EnumSchema {
        withSchema { $0.enumSchema(for: field) }
    }
}

extension MutableMessageStorageView {
    /// Returns the message schema for the given field.
    ///
    /// - Precondition: The field must be a message, group, or map field.
    func messageSchema(for field: MessageSchema.Field) -> MessageSchema {
        withSchema { $0.messageSchema(for: field) }
    }

    /// Returns the enum schema for the given field.
    ///
    /// - Precondition: The field must be an enum field.
    func enumSchema(for field: MessageSchema.Field) -> EnumSchema {
        withSchema { $0.enumSchema(for: field) }
    }
}

// MARK: - Read-only message witness helpers

extension MessageStorageView {
    /// Returns an unretained reference to the heap `MessageStorage` backing an assumed-present singular submessage
    /// field, or `nil` if the submessage uses inline or custom storage.
    func heapStorage(forAssumedPresentSingularMessageField field: MessageSchema.Field) -> Unmanaged<MessageStorage>? {
        let submessageSchema = messageSchema(for: field)
        return heapStorage(forAssumedPresentSingularMessageFieldAt: rawPointer(for: field), schema: submessageSchema)
    }

    @inline(__always)
    private func heapStorage(
        forAssumedPresentSingularMessageFieldAt pointer: UnsafeRawPointer,
        schema submessageSchema: MessageSchema
    ) -> Unmanaged<MessageStorage>? {
        guard submessageSchema.isHeapBacked else { return nil }
        return pointer.load(as: Unmanaged<MessageStorage>.self)
    }

    /// Returns an unretained reference to the heap `MessageStorage` backing the element at `index` in an
    /// assumed-present repeated submessage field, or `nil` if the element uses inline or custom storage.
    func heapStorage(
        forAssumedPresentRepeatedMessageElementAt index: Int,
        in field: MessageSchema.Field
    ) -> Unmanaged<MessageStorage>? {
        let submessageSchema = messageSchema(for: field)
        return heapStorage(
            forAssumedPresentRepeatedMessageElementAt: index,
            pointer: rawPointer(for: field),
            schema: submessageSchema
        )
    }

    private func heapStorage(
        forAssumedPresentRepeatedMessageElementAt index: Int,
        pointer: UnsafeRawPointer,
        schema submessageSchema: MessageSchema
    ) -> Unmanaged<MessageStorage>? {
        guard submessageSchema.isHeapBacked else { return nil }
        var result: Unmanaged<MessageStorage>?
        withUnsafeMutablePointer(to: &result) {
            submessageSchema.invokeWitness(.arrayElementGetHeapStorage(pointer: pointer, index: index, result: $0))
        }
        return result
    }

    /// Returns the number of elements for the given repeated submessage field.
    func elementCount(forAssumedPresentRepeatedMessageField field: MessageSchema.Field) -> Int {
        let submessageSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        return count
    }

    /// Invokes a visitor with a read-only `MessageStorageView` for the element at `index` in an assumed-present
    /// repeated submessage field.
    func visitAssumedPresentRepeatedMessageElement(
        at index: Int,
        in field: MessageSchema.Field,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.StorageViewVisitor
    ) {
        let submessageSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        if let storage = heapStorage(
            forAssumedPresentRepeatedMessageElementAt: index,
            pointer: pointer,
            schema: submessageSchema
        ) {
            storage._withUnsafeGuaranteedRef {
                $0.invokeStorageViewVisitor(context: context, visitor: visitor)
            }
            return
        }
        var request = ArrayElementVisitRequest(index: index, context: context, visitor: visitor)
        withUnsafePointer(to: &request) {
            submessageSchema.invokeWitness(
                .arrayElementWithStorageView(pointer: pointer, request: $0)
            )
        }
    }

    /// Returns whether two assumed-present singular message/group field slots are equal.
    func areAssumedPresentSingularMessageFieldsEqual(
        _ field: MessageSchema.Field,
        in other: MessageStorageView
    ) -> Bool {
        let lhsPointer = rawPointer(for: field)
        let rhsPointer = other.rawPointer(for: field)
        if lhsPointer.load(as: UnsafeRawPointer.self) == rhsPointer.load(as: UnsafeRawPointer.self) {
            // Identical `MessageStorage` or `BoxedInlineStorage` pointer in Bucket 3 short-circuits in O(1).
            return true
        }
        let submessageSchema = messageSchema(for: field)
        let lhsView = singularSubmessageStorageView(forAssumedPresentFieldAt: lhsPointer, schema: submessageSchema)
        let rhsView = other.singularSubmessageStorageView(
            forAssumedPresentFieldAt: rhsPointer,
            schema: submessageSchema
        )
        return lhsView.isEqual(to: rhsView)
    }

    /// Returns whether two assumed-present repeated message/group field slots are equal.
    func areAssumedPresentRepeatedMessageFieldsEqual(
        _ field: MessageSchema.Field,
        in other: MessageStorageView
    ) -> Bool {
        let submessageSchema = messageSchema(for: field)
        let lhsPointer = rawPointer(for: field)
        let rhsPointer = other.rawPointer(for: field)
        var lhsCount = 0
        var rhsCount = 0
        withUnsafeMutablePointer(to: &lhsCount) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: lhsPointer, result: $0))
        }
        withUnsafeMutablePointer(to: &rhsCount) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: rhsPointer, result: $0))
        }
        guard lhsCount == rhsCount else { return false }
        for i in 0..<lhsCount {
            if let lhsHeap = heapStorage(
                forAssumedPresentRepeatedMessageElementAt: i,
                pointer: lhsPointer,
                schema: submessageSchema
            ),
                let rhsHeap = other.heapStorage(
                    forAssumedPresentRepeatedMessageElementAt: i,
                    pointer: rhsPointer,
                    schema: submessageSchema
                )
            {
                if lhsHeap.toOpaque() == rhsHeap.toOpaque() {
                    continue
                }
                let lhsView = lhsHeap._withUnsafeGuaranteedRef { $0.makeStorageView() }
                let rhsView = rhsHeap._withUnsafeGuaranteedRef { $0.makeStorageView() }
                guard lhsView.isEqual(to: rhsView) else { return false }
                continue
            }
            var ctx = (rhsPointer: rhsPointer, index: i, submessageSchema: submessageSchema, isEqual: false)
            withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                var outerReq = ArrayElementVisitRequest(
                    index: i,
                    context: UnsafeMutableRawPointer(ctxPtr),
                    visitor: { (lhsView, rawOuter) in
                        let outer = rawOuter.assumingMemoryBound(
                            to: (
                                rhsPointer: UnsafeRawPointer,
                                index: Int,
                                submessageSchema: MessageSchema,
                                isEqual: Bool
                            ).self
                        )
                        var innerCtx = (lhsView: lhsView.pointee, isEqual: false)
                        withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                            var innerReq = ArrayElementVisitRequest(
                                index: outer.pointee.index,
                                context: UnsafeMutableRawPointer(innerPtr),
                                visitor: { (rhsView, rawInner) in
                                    let inner = rawInner.assumingMemoryBound(
                                        to: (lhsView: MessageStorageView, isEqual: Bool).self
                                    )
                                    inner.pointee.isEqual = inner.pointee.lhsView.isEqual(to: rhsView.pointee)
                                }
                            )
                            withUnsafePointer(to: &innerReq) { innerReqPtr in
                                outer.pointee.submessageSchema.invokeWitness(
                                    .arrayElementWithStorageView(
                                        pointer: outer.pointee.rhsPointer,
                                        request: innerReqPtr
                                    )
                                )
                            }
                        }
                        outer.pointee.isEqual = innerCtx.isEqual
                    }
                )
                withUnsafePointer(to: &outerReq) { outerReqPtr in
                    submessageSchema.invokeWitness(
                        .arrayElementWithStorageView(pointer: lhsPointer, request: outerReqPtr)
                    )
                }
            }
            guard ctx.isEqual else { return false }
        }
        return true
    }

    /// Hashes an assumed-present singular message/group field into `hasher`.
    func hashAssumedPresentSingularMessageField(_ field: MessageSchema.Field, into hasher: inout Hasher) {
        singularSubmessageStorageView(forAssumedPresentField: field).hash(into: &hasher)
    }

    /// Hashes each element of an assumed-present repeated message/group field into `hasher`.
    func hashAssumedPresentRepeatedMessageField(_ field: MessageSchema.Field, into hasher: inout Hasher) {
        let submessageSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        for i in 0..<count {
            if let storage = heapStorage(
                forAssumedPresentRepeatedMessageElementAt: i,
                pointer: pointer,
                schema: submessageSchema
            ) {
                let subView = storage._withUnsafeGuaranteedRef { $0.makeStorageView() }
                subView.hash(into: &hasher)
                continue
            }
            withUnsafeMutablePointer(to: &hasher) { hasherPtr in
                var req = ArrayElementVisitRequest(
                    index: i,
                    context: UnsafeMutableRawPointer(hasherPtr),
                    visitor: { (view, rawCtx) in
                        let ptr = rawCtx.assumingMemoryBound(to: Hasher.self)
                        view.pointee.hash(into: &ptr.pointee)
                    }
                )
                withUnsafePointer(to: &req) { reqPtr in
                    submessageSchema.invokeWitness(
                        .arrayElementWithStorageView(pointer: pointer, request: reqPtr)
                    )
                }
            }
        }
    }

    /// Returns whether an assumed-present singular message/group field is recursively initialized.
    func isAssumedPresentSingularMessageFieldInitialized(_ field: MessageSchema.Field) -> Bool {
        singularSubmessageStorageView(forAssumedPresentField: field).isMessageInitializedRecursive
    }

    /// Returns whether all elements of an assumed-present repeated message/group field are initialized.
    func areAssumedPresentRepeatedMessageFieldElementsInitialized(_ field: MessageSchema.Field) -> Bool {
        let submessageSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        var isInit = true
        for i in 0..<count {
            if let storage = heapStorage(
                forAssumedPresentRepeatedMessageElementAt: i,
                pointer: pointer,
                schema: submessageSchema
            ) {
                let subView = storage._withUnsafeGuaranteedRef { $0.makeStorageView() }
                isInit = subView.isMessageInitializedRecursive
            } else {
                withUnsafeMutablePointer(to: &isInit) { isInitPtr in
                    var req = ArrayElementVisitRequest(
                        index: i,
                        context: UnsafeMutableRawPointer(isInitPtr),
                        visitor: { (view, rawCtx) in
                            rawCtx.assumingMemoryBound(to: Bool.self).pointee =
                                view.pointee.isMessageInitializedRecursive
                        }
                    )
                    withUnsafePointer(to: &req) { reqPtr in
                        submessageSchema.invokeWitness(
                            .arrayElementWithStorageView(pointer: pointer, request: reqPtr)
                        )
                    }
                }
            }
            if !isInit {
                return false
            }
        }
        return true
    }

    /// Returns whether all values of an assumed-present map field are recursively initialized.
    func areAssumedPresentMapFieldValuesInitialized(_ field: MessageSchema.Field) -> Bool {
        let mapEntrySchema = messageSchema(for: field)
        let valueField = KnownField.mapEntryValue(in: mapEntrySchema)
        guard valueField.rawFieldType == .message || valueField.rawFieldType == .group else {
            return true
        }
        let valueSchema = mapEntrySchema.messageSchema(for: valueField)
        if valueSchema.hasNoTransitiveRequiredFields && valueSchema.extensibilityMode == .nonextensible {
            return true
        }
        var allInitialized = true
        forEachMapEntry(in: field, useDeterministicOrdering: false) { entryView in
            if !entryView.isMessageInitializedRecursive {
                allInitialized = false
                return .stop
            }
            return .continue
        }
        return allInitialized
    }
}

// MARK: - Mutable message witness helpers

extension MutableMessageStorageView {
    /// Ensures a singular message/group field is present and uniquely owned, returning an unretained reference to its
    /// heap `MessageStorage`, or `nil` if the submessage uses inline or custom storage.
    ///
    /// When the field is absent and the submessage uses inline or custom storage, the field remains absent and `nil` is
    /// returned.
    func uniqueHeapStorage(forSingularMessageField field: MessageSchema.Field) -> Unmanaged<MessageStorage>? {
        let submessageSchema = messageSchema(for: field)
        guard submessageSchema.isHeapBacked else { return nil }
        let pointer = rawPointer(for: field)
        let slot = pointer.bindMemory(to: MessageStorage.self, capacity: 1)
        if !isPresent(field) {
            let presence = withSchema { $0.presence(of: field) }
            let storage = MessageStorage.create(schema: submessageSchema)
            slot.initialize(to: storage)
            switch presence {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                clearPopulatedOneofMember(at: oneofOffset)
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
            return Unmanaged.passUnretained(storage)
        } else {
            MessageStorage.ensureUnique(&slot.pointee)
            return Unmanaged.passUnretained(slot.pointee)
        }
    }

    /// Appends a new uniquely owned heap-backed element to a repeated message/group field (initializing the array if
    /// absent), returning an unretained reference to its heap `MessageStorage`, or `nil` if the element type uses
    /// inline or custom storage (leaving the array unappended).
    func appendUniqueHeapStorage(toRepeatedMessageField field: MessageSchema.Field) -> Unmanaged<MessageStorage>? {
        let submessageSchema = messageSchema(for: field)
        guard submessageSchema.isHeapBacked else { return nil }
        let pointer = rawPointer(for: field)
        if !isPresent(field) {
            submessageSchema.invokeWitness(.arrayInitialize(pointer: pointer))
            switch withSchema({ $0.presence(of: field) }) {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
        }
        var storage: Unmanaged<MessageStorage>?
        withUnsafeMutablePointer(to: &storage) {
            submessageSchema.invokeWitness(.arrayAppendUniqueHeapStorage(pointer: pointer, result: $0))
        }
        return storage
    }

    /// Visits the mutable view of a singular message/group field, initializing it first if absent (clearing any other
    /// active member of the same oneof).
    ///
    /// If the field was absent and `visitor` returns `false`, the field slot remains uninitialized and its presence bit
    /// is not set.
    @inline(never)
    func visitMutableSingularMessageField(
        _ field: MessageSchema.Field,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        let submessageSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        if !isPresent(field) {
            let presence = withSchema { $0.presence(of: field) }
            if case .oneOfMember(let oneofOffset) = presence {
                clearPopulatedOneofMember(at: oneofOffset)
            }
            if submessageSchema.isHeapBacked {
                let slot = pointer.bindMemory(to: MessageStorage.self, capacity: 1)
                let storage = MessageStorage.create(schema: submessageSchema)
                slot.initialize(to: storage)
                let succeeded = storage.invokeUniqueMutableStorageViewVisitor(context: context, visitor: visitor)
                if !succeeded {
                    slot.deinitialize(count: 1)
                    zeroOut(pointer: pointer, count: MemoryLayout<UnsafeRawPointer>.stride)
                    return
                }
            } else {
                var req = MutableVisitRequest(context: context, visitor: visitor)
                withUnsafeMutablePointer(to: &req) { reqPtr in
                    submessageSchema.invokeWitness(
                        .slotMessageInitializeAndVisit(pointer: pointer, request: reqPtr)
                    )
                }
                if !req.succeeded {
                    return
                }
            }
            switch presence {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
        } else if submessageSchema.isHeapBacked {
            let slot = pointer.bindMemory(to: MessageStorage.self, capacity: 1)
            MessageStorage.ensureUnique(&slot.pointee)
            _ = slot.pointee.invokeUniqueMutableStorageViewVisitor(context: context, visitor: visitor)
        } else {
            let handledDirect = pointer.withMemoryRebound(to: AnyObject.self, capacity: 1) { objSlot -> Bool in
                guard isKnownUniquelyReferenced(&objSlot.pointee) else { return false }
                let boxPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(objSlot.pointee).toOpaque())
                var subView = MutableMessageStorageView(
                    unmanagedSchema: .passUnretained(submessageSchema),
                    base: boxPtr + Int(submessageSchema.inlineBoxStorageOffset)
                )
                _ = withUnsafeMutablePointer(to: &subView) { visitor($0, context) }
                return true
            }
            if !handledDirect {
                submessageSchema.invokeWitness(
                    .slotMessageWithMutableStorageView(pointer: pointer, context: context, visitor: visitor)
                )
            }
        }
    }

    /// Appends a new element to a repeated message/group field (initializing the array if absent) and invokes `visitor`
    /// with its mutable view.
    func visitNewlyAppendedRepeatedMessageElement(
        in field: MessageSchema.Field,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        let submessageSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        if !isPresent(field) {
            submessageSchema.invokeWitness(.arrayInitialize(pointer: pointer))
            switch withSchema({ $0.presence(of: field) }) {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
        }
        if submessageSchema.isHeapBacked {
            var heapStorage: Unmanaged<MessageStorage>?
            withUnsafeMutablePointer(to: &heapStorage) {
                submessageSchema.invokeWitness(.arrayAppendUniqueHeapStorage(pointer: pointer, result: $0))
            }
            if let heapStorage {
                heapStorage._withUnsafeGuaranteedRef {
                    _ = $0.invokeUniqueMutableStorageViewVisitor(context: context, visitor: visitor)
                }
                return
            }
        }
        submessageSchema.invokeWitness(
            .arrayAppendAndVisit(pointer: pointer, context: context, visitor: visitor)
        )
    }

    /// Clears the singular message or group field.
    func clearSingularMessageField(_ field: MessageSchema.Field) {
        guard isPresent(field) else { return }

        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit(let hasByteOffset, let hasMask):
            let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: false)
            if wasSet {
                deinitializeFieldForced(field)
                zeroOut(pointer: rawPointer(for: field), count: field.scalarStride)
            }
        case .oneOfMember(let oneofOffset):
            clearPopulatedOneofMember(at: oneofOffset)
        }
    }

    /// Clears the repeated or map field.
    func clearRepeatedOrMapField(_ field: MessageSchema.Field) {
        precondition(field.fieldMode.cardinality != .scalar)
        guard isPresent(field) else { return }

        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit(let hasByteOffset, let hasMask):
            let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: false)
            if wasSet {
                deinitializeFieldForced(field)
                zeroOut(pointer: rawPointer(for: field), count: MemoryLayout<UnsafeRawPointer>.stride)
            }
        case .oneOfMember:
            preconditionFailure("Unreachable")
        }
    }
}

// MARK: - Enum witness helpers

extension MessageStorageView {
    /// Returns the number of elements for the given repeated enum field.
    func elementCount(forAssumedPresentRepeatedEnumField field: MessageSchema.Field) -> Int {
        let resolvedEnumSchema = enumSchema(for: field)
        let pointer = rawPointer(for: field)
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        return count
    }

    /// Returns the raw value for the enum element at `index` in the given repeated enum field.
    func rawValue(at index: Int, inAssumedPresentRepeatedEnumField field: MessageSchema.Field) -> Int32 {
        let resolvedEnumSchema = enumSchema(for: field)
        let pointer = rawPointer(for: field)
        var value: Int32 = 0
        withUnsafeMutablePointer(to: &value) {
            resolvedEnumSchema.invokeWitness(.arrayGetElementRawValue(pointer: pointer, index: index, result: $0))
        }
        return value
    }

    /// Performs `perform` for each raw value in the repeated enum field.
    func forEachRawValue(
        inAssumedPresentRepeatedEnumField field: MessageSchema.Field,
        perform: (Int32) throws -> IterationBehavior
    ) rethrows {
        let resolvedEnumSchema = enumSchema(for: field)
        let pointer = rawPointer(for: field)
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        for i in 0..<count {
            var value: Int32 = 0
            withUnsafeMutablePointer(to: &value) {
                resolvedEnumSchema.invokeWitness(.arrayGetElementRawValue(pointer: pointer, index: i, result: $0))
            }
            let behavior = try perform(value)
            guard behavior == .continue else { break }
        }
    }
}

extension MutableMessageStorageView {
    /// Appends a new element with `rawValue` to a repeated enum field, initializing the array if absent.
    func appendEnumValue(withRawValue rawValue: Int32, toRepeatedEnumField field: MessageSchema.Field) {
        let resolvedEnumSchema = enumSchema(for: field)
        let pointer = rawPointer(for: field)
        if !isPresent(field) {
            resolvedEnumSchema.invokeWitness(.arrayInitialize(pointer: pointer))
            switch withSchema({ $0.presence(of: field) }) {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
        }
        resolvedEnumSchema.invokeWitness(.arrayAppendRawValue(pointer: pointer, rawValue: rawValue))
    }
}

// MARK: - Map witness helpers

extension MessageStorageView {
    /// Iterates over every entry in the given assumed-present map field using a stack-allocated map entry working space
    /// (zero heap allocations).
    @inline(never)
    func forEachMapEntry(
        in field: MessageSchema.Field,
        useDeterministicOrdering: Bool,
        descending: Bool = false,
        perform: (MessageStorageView) throws -> IterationBehavior
    ) rethrows {
        try withSchema { ownerSchema in
            guard
                case .message(let mapSchema)? = ownerSchema.submessageOrEnumResolver(
                    SubmessageOrEnumToken(index: field.submessageIndex)
                )
            else {
                return
            }
            let pointer = base + ownerSchema.byteOffset(of: field)
            try forEachMapEntry(
                at: pointer,
                mapSchema: mapSchema,
                useDeterministicOrdering: useDeterministicOrdering,
                descending: descending,
                perform: perform
            )
        }
    }

    /// Iterates over every entry in an assumed-present map field at `pointer` with a pre-resolved `mapSchema`.
    @inline(never)
    func forEachMapEntry(
        at pointer: UnsafeRawPointer,
        mapSchema: MessageSchema,
        useDeterministicOrdering: Bool,
        descending: Bool = false,
        perform: (MessageStorageView) throws -> IterationBehavior
    ) rethrows {
        try MapEntryWorkingSpace.withWorkingSpace(schema: mapSchema) { workingSpace in
            var iteratorSize = 0
            var iteratorAlignment = 0
            withUnsafeMutablePointer(to: &iteratorSize) { iteratorSizePointer in
                withUnsafeMutablePointer(to: &iteratorAlignment) { iteratorAlignmentPointer in
                    mapSchema.invokeWitness(
                        .mapGetIteratorSize(
                            useDeterministicOrdering: useDeterministicOrdering,
                            size: iteratorSizePointer,
                            alignment: iteratorAlignmentPointer
                        )
                    )
                }
            }

            try withUnsafeTemporaryAllocation(
                byteCount: iteratorSize,
                alignment: iteratorAlignment
            ) { iteratorBuffer in
                try iterateMapEntries(
                    pointer: UnsafeMutableRawPointer(mutating: pointer),
                    mapSchema: mapSchema,
                    iterator: iteratorBuffer.baseAddress!,
                    useDeterministicOrdering: useDeterministicOrdering,
                    descending: descending,
                    workingSpace: &workingSpace,
                    perform: perform
                )
            }
        }
    }

    private func iterateMapEntries(
        pointer: UnsafeMutableRawPointer,
        mapSchema: MessageSchema,
        iterator: UnsafeMutableRawPointer,
        useDeterministicOrdering: Bool,
        descending: Bool,
        workingSpace: inout MutableMessageStorageView,
        perform: (MessageStorageView) throws -> IterationBehavior
    ) rethrows {
        mapSchema.invokeWitness(
            .mapInitializeIterator(
                pointer: pointer,
                iterator: iterator,
                useDeterministicOrdering: useDeterministicOrdering,
                descending: descending
            )
        )
        defer {
            mapSchema.invokeWitness(
                .mapDeinitializeIterator(
                    iterator: iterator,
                    useDeterministicOrdering: useDeterministicOrdering
                )
            )
        }

        let layout = MapEntryLayout(schema: mapSchema)

        func gotNextElement() -> Bool {
            var success = false
            withUnsafeMutablePointer(to: &workingSpace) { wsPtr in
                var params = MapNextElementParams(
                    useDeterministicOrdering: useDeterministicOrdering,
                    workingSpace: wsPtr,
                    layout: layout
                )
                withUnsafePointer(to: &params) { paramsPtr in
                    withUnsafeMutablePointer(to: &success) { successPointer in
                        mapSchema.invokeWitness(
                            .mapNextElement(
                                iterator: iterator,
                                params: paramsPtr,
                                success: successPointer
                            )
                        )
                    }
                }
            }
            return success
        }

        while gotNextElement() {
            let behavior = try perform(workingSpace.readOnly)
            guard behavior == .continue else { break }
        }
    }

    /// Checks equality between two assumed-present map fields.
    func isMapField(_ field: MessageSchema.Field, equalToSameFieldIn other: MessageStorageView) -> Bool {
        let mapSchema = messageSchema(for: field)
        let lhsPointer = rawPointer(for: field)
        let rhsPointer = other.rawPointer(for: field)
        var result = false
        withUnsafeMutablePointer(to: &result) {
            mapSchema.invokeWitness(.mapCheckEquality(lhs: lhsPointer, rhs: rhsPointer, result: $0))
        }
        return result
    }

    /// Hashes an assumed-present map field into `hasher`.
    func hashMapField(_ field: MessageSchema.Field, into hasher: inout Hasher) {
        let mapSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        withUnsafeMutablePointer(to: &hasher) {
            mapSchema.invokeWitness(.mapHash(pointer: pointer, hasher: $0))
        }
    }
}

extension MutableMessageStorageView {
    private func withInitializedMap<Result>(
        for field: MessageSchema.Field,
        _ body: (UnsafeMutableRawPointer, MessageSchema) throws -> Result
    ) rethrows -> Result {
        let mapSchema = messageSchema(for: field)
        let pointer = rawPointer(for: field)
        if !isPresent(field) {
            mapSchema.invokeWitness(.mapInitialize(pointer: pointer))
            switch withSchema({ $0.presence(of: field) }) {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
        }
        return try body(pointer, mapSchema)
    }

    /// Initializes an absent map field at `pointer` and sets its presence bit.
    func initializeMap(at pointer: UnsafeMutableRawPointer, field: MessageSchema.Field, mapSchema: MessageSchema) {
        mapSchema.invokeWitness(.mapInitialize(pointer: pointer))
        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit(let hasByteOffset, let hasMask):
            _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
        case .oneOfMember(let oneofOffset):
            _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
        }
    }

    /// Inserts an entry into an already-initialized map at `pointer` using a pre-resolved `mapSchema` and `layout`.
    @inline(__always)
    func insertMapEntry(
        at pointer: UnsafeMutableRawPointer,
        mapSchema: MessageSchema,
        layout: MapEntryLayout,
        from workingSpace: MessageStorageView
    ) {
        var ws = workingSpace
        withUnsafePointer(to: &ws) { wsPtr in
            var params = MapInsertElementParams(workingSpace: wsPtr, layout: layout, wasDuplicate: nil)
            withUnsafePointer(to: &params) { paramsPtr in
                mapSchema.invokeWitness(.mapInsertElement(pointer: pointer, params: paramsPtr))
            }
        }
    }

    /// Inserts a new entry into the map field from `workingSpace`, overwriting any existing entry.
    @inline(never)
    func insertMapEntry(in field: MessageSchema.Field, from workingSpace: MessageStorageView) {
        withInitializedMap(for: field) { pointer, mapSchema in
            insertMapEntry(
                at: pointer,
                mapSchema: mapSchema,
                layout: MapEntryLayout(schema: mapSchema),
                from: workingSpace
            )
        }
    }

    /// Inserts a new entry into the map field from `workingSpace`, returning `true` if the key was not already present
    /// or `false` if an existing entry was overwritten.
    @inline(never)
    func insertUniqueMapEntry(in field: MessageSchema.Field, from workingSpace: MessageStorageView) -> Bool {
        withInitializedMap(for: field) { pointer, mapSchema in
            let layout = MapEntryLayout(schema: mapSchema)
            var ws = workingSpace
            var wasDuplicate = false
            withUnsafePointer(to: &ws) { wsPtr in
                withUnsafeMutablePointer(to: &wasDuplicate) { wasDuplicatePointer in
                    var params = MapInsertElementParams(
                        workingSpace: wsPtr,
                        layout: layout,
                        wasDuplicate: wasDuplicatePointer
                    )
                    withUnsafePointer(to: &params) { paramsPtr in
                        mapSchema.invokeWitness(.mapInsertElement(pointer: pointer, params: paramsPtr))
                    }
                }
            }
            return !wasDuplicate
        }
    }

    /// Returns `true` if the map field is present and contains the key in `workingSpace`.
    @inline(never)
    func containsMapKey(in field: MessageSchema.Field, from workingSpace: MessageStorageView) -> Bool {
        guard isPresent(field) else { return false }
        let mapSchema = messageSchema(for: field)
        let layout = MapEntryLayout(schema: mapSchema)
        let pointer = rawPointer(for: field)
        var ws = workingSpace
        var result = false
        withUnsafePointer(to: &ws) { wsPtr in
            withUnsafeMutablePointer(to: &result) { resultPointer in
                var params = MapContainsKeyParams(workingSpace: wsPtr, layout: layout, result: resultPointer)
                withUnsafePointer(to: &params) { paramsPtr in
                    mapSchema.invokeWitness(.mapContainsKey(pointer: pointer, params: paramsPtr))
                }
            }
        }
        return result
    }
}
