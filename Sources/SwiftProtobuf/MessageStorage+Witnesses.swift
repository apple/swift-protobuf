// Sources/SwiftProtobuf/MessageStorage+Witnesses.swift - Message/enum witness helpers
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Helper methods for calling message, enum, and map witness functions to keep the call sites within the rest of the
/// runtime clean.
///
// -----------------------------------------------------------------------------

// MARK: - Submessage/enum field schema resolvers

/// Whether to continue iterating or stop early when calling a witness `forEach...` helper.
enum IterationBehavior {
    case `continue`
    case stop
}

extension MessageStorage {
    /// Returns the message schema for the given field.
    ///
    /// - Precondition: The field must be a message, group, or map field.
    @usableFromInline
    func messageSchema(for field: MessageSchema.Field) -> MessageSchema {
        withSchema { $0.messageSchema(for: field) }
    }

    /// Returns the enum schema for the given field.
    ///
    /// - Precondition: The field must be an enum field.
    @usableFromInline
    func enumSchema(for field: MessageSchema.Field) -> EnumSchema {
        withSchema { $0.enumSchema(for: field) }
    }
}

// MARK: - Message witness helpers

extension MessageStorage {
    /// Returns the storage for the given submessage field.
    ///
    /// - Precondition: The field must be present and must be a message or group field.
    func messageStorage(forAssumedPresentSingularMessageField field: MessageSchema.Field) -> MessageStorage {
        withUnsafeMutablePointerToElements { elements in
            let submessageSchema = withSchema {
                $0.messageSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var submessageStorage: Unmanaged<MessageStorage>? = nil
            withUnsafeMutablePointer(to: &submessageStorage) {
                submessageSchema.invokeWitness(.messageGetStorage(pointer: pointer, result: $0))
            }
            return submessageStorage!.takeUnretainedValue()
        }
    }

    /// Returns storage for the given singular message field, ensuring that it is unique for mutation.
    ///
    /// If the field is not yet present, its value will be initialized first.
    ///
    /// - Precondition: The field must be a singular message or group field.
    @inline(never)
    func uniqueMessageStorage(forSingularMessageField field: MessageSchema.Field) -> MessageStorage {
        withUnsafeMutablePointerToElements { elements in
            let submessageSchema = withSchema {
                $0.messageSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var submessageStorage: Unmanaged<MessageStorage>? = nil
            withUnsafeMutablePointer(to: &submessageStorage) { submessageStoragePointer in
                if !isPresent(field) {
                    // If the field is not present, clear any other populated member of the same oneof
                    // before initializing it and updating its presence.
                    let presence = withSchema { $0.presence(of: field) }
                    if case .oneOfMember(let oneofOffset) = presence {
                        clearPopulatedOneofMember(at: oneofOffset)
                    }
                    submessageSchema.invokeWitness(
                        .messageInitialize(pointer: pointer, result: submessageStoragePointer)
                    )
                    switch presence {
                    case .hasBit(let hasByteOffset, let hasMask):
                        _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
                    case .oneOfMember(let oneofOffset):
                        _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                    }
                } else {
                    // The message already exists, so ensure that its storage is unique for mutation
                    // before returning it.
                    submessageSchema.invokeWitness(
                        .messageGetUniqueStorage(pointer: pointer, result: submessageStoragePointer)
                    )
                }
            }
            return submessageStorage!.takeUnretainedValue()
        }
    }

    /// Returns the number of elements for the given repeated submessage field.
    ///
    /// - Precondition: The field must be present and must be a repeated message or group field.
    func elementCount(forAssumedPresentRepeatedMessageField field: MessageSchema.Field) -> Int {
        withUnsafeMutablePointerToElements { elements in
            let submessageSchema = withSchema {
                $0.messageSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var count: Int = 0
            withUnsafeMutablePointer(to: &count) {
                submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
            }
            return count
        }
    }

    /// Returns the storage for the element at the given index in the given repeated submessage field.
    ///
    /// - Precondition: The field must be present and must be a repeated message or group field.
    func messageStorage(
        at index: Int,
        inAssumedPresentRepeatedMessageField field: MessageSchema.Field
    ) -> MessageStorage {
        withUnsafeMutablePointerToElements { elements in
            let submessageSchema = withSchema {
                $0.messageSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var submessageStorage: Unmanaged<MessageStorage>? = nil
            withUnsafeMutablePointer(to: &submessageStorage) {
                submessageSchema.invokeWitness(.arrayGetElementStorage(pointer: pointer, index: index, result: $0))
            }
            return submessageStorage!.takeUnretainedValue()
        }
    }

    /// Performs the given action for each message in the repeated message or group field.
    ///
    /// - Precondition: The field must be present and must be a repeated message or group field.
    func forEachMessage(
        inAssumedPresentRepeatedMessageField field: MessageSchema.Field,
        perform: (MessageStorage) throws -> IterationBehavior
    ) rethrows {
        try withUnsafeMutablePointerToElements { elements in
            let submessageSchema = withSchema {
                $0.messageSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var count: Int = 0
            withUnsafeMutablePointer(to: &count) {
                submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
            }
            for i in 0..<count {
                var submessageStorage: Unmanaged<MessageStorage>? = nil
                withUnsafeMutablePointer(to: &submessageStorage) {
                    submessageSchema.invokeWitness(.arrayGetElementStorage(pointer: pointer, index: i, result: $0))
                }
                let behavior = try perform(submessageStorage!.takeUnretainedValue())
                guard behavior == .continue else { break }
            }
        }
    }

    /// Appends a new element to the repeated message or group field and returns its storage.
    ///
    /// If the field is not yet present, its array value will be initialized first.
    ///
    /// - Precondition: The field must be a repeated message or group field.
    func messageStorage(forNewlyAppendedElementOfRepeatedMessageField field: MessageSchema.Field) -> MessageStorage {
        withUnsafeMutablePointerToElements { elements in
            let submessageSchema = withSchema {
                $0.messageSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            if !isPresent(field) {
                // If the field is not present, initialize it with an empty array and update its presence.
                submessageSchema.invokeWitness(.arrayInitialize(pointer: pointer))
                switch withSchema({ $0.presence(of: field) }) {
                case .hasBit(let hasByteOffset, let hasMask):
                    _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
                case .oneOfMember(let oneofOffset):
                    _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                }
            }

            // Append a new element to the array and return its storage.
            var submessageStorage: Unmanaged<MessageStorage>? = nil
            withUnsafeMutablePointer(to: &submessageStorage) {
                submessageSchema.invokeWitness(.arrayAppendNew(pointer: pointer, result: $0))
            }
            return submessageStorage!.takeUnretainedValue()
        }
    }

    /// Clears the singular message or group field.
    ///
    /// If the field is not present, this method does nothing.
    ///
    /// - Precondition: The field must be a singular message or group field.
    func clearSingularMessageField(_ field: MessageSchema.Field) {
        guard isPresent(field) else { return }

        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit(let hasByteOffset, let hasMask):
            let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: false)
            if wasSet {
                deinitializeFieldForced(field)
                zeroOut(at: schema.byteOffset(of: field), count: field.scalarStride)
            }
        case .oneOfMember(let oneofOffset):
            clearPopulatedOneofMember(at: oneofOffset)
        }
    }

    /// Clears the repeated or map field.
    ///
    /// If the field is not present, this method does nothing.
    ///
    /// - Precondition: The field must be a repeated or map field.
    func clearRepeatedOrMapField(_ field: MessageSchema.Field) {
        precondition(field.fieldMode.cardinality != .scalar)
        guard isPresent(field) else { return }

        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit(let hasByteOffset, let hasMask):
            let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: false)
            if wasSet {
                deinitializeFieldForced(field)
                // We take advantage of the fact that repeated fields and maps are stored as
                // `Array` and `Dictionary` respectively, and both of these types are frozen
                // with a single pointer representation. This avoids having to invoke a
                // witness just to get at the size of the actual collection type.
                zeroOut(at: schema.byteOffset(of: field), count: MemoryLayout<UnsafeRawPointer>.stride)
            }
        case .oneOfMember:
            preconditionFailure("Unreachable")
        }
    }
}

// MARK: - Enum witness helpers

extension MessageStorage {
    /// Returns the number of elements for the given repeated enum field.
    ///
    /// - Precondition: The field must be present and must be a repeated enum field.
    func elementCount(forAssumedPresentRepeatedEnumField field: MessageSchema.Field) -> Int {
        withUnsafeMutablePointerToElements { elements in
            let resolvedEnumSchema = withSchema {
                $0.enumSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var count: Int = 0
            withUnsafeMutablePointer(to: &count) {
                resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
            }
            return count
        }
    }

    /// Returns the raw value for the enum element at the given index in the given repeated enum field.
    ///
    /// - Precondition: The field must be present and must be a repeated enum field.
    func rawValue(at index: Int, inAssumedPresentRepeatedEnumField field: MessageSchema.Field) -> Int32 {
        withUnsafeMutablePointerToElements { elements in
            let resolvedEnumSchema = withSchema {
                $0.enumSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var value: Int32 = 0
            withUnsafeMutablePointer(to: &value) {
                resolvedEnumSchema.invokeWitness(.arrayGetElementRawValue(pointer: pointer, index: index, result: $0))
            }
            return value
        }
    }

    /// Performs the given action for each raw value in the repeated enum field.
    ///
    /// - Precondition: The field must be present and must be a repeated enum field.
    func forEachRawValue(
        inAssumedPresentRepeatedEnumField field: MessageSchema.Field,
        perform: (Int32) throws -> IterationBehavior
    ) rethrows {
        try withUnsafeMutablePointerToElements { elements in
            let resolvedEnumSchema = withSchema {
                $0.enumSchema(for: field)
            }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var count: Int = 0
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

    /// Appends a new element with the given raw value to the repeated enum field.
    ///
    /// If the field is not yet present, its array value will be initialized first.
    ///
    /// - Precondition: The field must be a repeated enum field.
    func appendEnumValue(withRawValue rawValue: Int32, toRepeatedEnumField field: MessageSchema.Field) {
        withUnsafeMutablePointerToElements { elements in
            let enumSchema = withSchema { $0.enumSchema(for: field) }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            if !isPresent(field) {
                // If the field is not present, initialize it with an empty array and update its presence.
                enumSchema.invokeWitness(.arrayInitialize(pointer: pointer))
                switch withSchema({ $0.presence(of: field) }) {
                case .hasBit(let hasByteOffset, let hasMask):
                    _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
                case .oneOfMember(let oneofOffset):
                    _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                }
            }
            enumSchema.invokeWitness(.arrayAppendRawValue(pointer: pointer, rawValue: rawValue))
        }
    }
}

// MARK: - Map witness helpers

extension MessageStorage {
    /// Performs the given closure for each entry in the given map field.
    ///
    /// - Precondition: The field must be present and must be a map field.
    ///
    /// - Parameters:
    ///   - field: The map field to iterate over.
    ///   - useDeterministicOrdering: If true, the iteration order is deterministic.
    ///   - descending: When `useDeterministicOrdering` is true, iterates in descending key order instead of ascending
    ///     key order.
    ///   - workingSpace: The map-entry-shaped `MessageStorage` that will be used to hold the key and value of each
    ///     entry during the iteration.
    ///   - perform: The closure to perform for each map entry.
    @inline(never)
    func forEachMapEntry(
        in field: MessageSchema.Field,
        useDeterministicOrdering: Bool,
        descending: Bool = false,
        workingSpace: MessageStorage,
        perform: (MessageStorage) throws -> IterationBehavior
    ) rethrows {
        let mapSchema = messageSchema(for: field)

        // Compute the required size and alignment for the map iterator.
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

        // Create a temporary allocation to hold the map iterator. Though never *guaranteed* by the
        // language, this is very likely to be allocated on the stack rather than the heap.
        try withUnsafeMutablePointerToElements { elements in
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            try withUnsafeTemporaryAllocation(byteCount: iteratorSize, alignment: iteratorAlignment) { iteratorBuffer in
                // The iteration lives in a separate `rethrows` method rather than inline in this closure.
                // With the loop written inline here, SILGen in Swift 6.3 and 6.4 (seen with 6.3.3 and
                // 6.4.3) lowers the error edge of the enclosing `try withUnsafeTemporaryAllocation` to
                // `unreachable`, so the process crashes whenever `perform` throws. Release builds still
                // inline the helper, which is fine because the bug is in SILGen, before inlining runs.
                try iterateMapEntries(
                    pointer: pointer,
                    mapSchema: mapSchema,
                    iterator: iteratorBuffer.baseAddress!,
                    useDeterministicOrdering: useDeterministicOrdering,
                    descending: descending,
                    workingSpace: workingSpace,
                    perform: perform
                )
            }
        }
    }

    /// Initializes a map iterator in the given memory, performs the given closure for each entry in the map, and then
    /// deinitializes the iterator.
    ///
    /// - Parameters:
    ///   - pointer: The raw pointer to the map field's storage.
    ///   - mapSchema: The schema of the map entry message.
    ///   - iterator: Uninitialized memory, sized and aligned for the map iterator, that will hold the iterator during
    ///     the iteration.
    ///   - useDeterministicOrdering: If true, the iteration order is deterministic.
    ///   - descending: When `useDeterministicOrdering` is true, iterates in descending key order.
    ///   - workingSpace: The map-entry-shaped `MessageStorage` that will be used to hold the key and value of each
    ///     entry during the iteration.
    ///   - perform: The closure to perform for each map entry.
    private func iterateMapEntries(
        pointer: UnsafeMutableRawPointer,
        mapSchema: MessageSchema,
        iterator: UnsafeMutableRawPointer,
        useDeterministicOrdering: Bool,
        descending: Bool,
        workingSpace: MessageStorage,
        perform: (MessageStorage) throws -> IterationBehavior
    ) rethrows {
        // Initialize the iterator into the buffer.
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

        func gotNextElement() -> Bool {
            var success: Bool = false
            withUnsafeMutablePointer(to: &success) { successPointer in
                mapSchema.invokeWitness(
                    .mapNextElement(
                        iterator: iterator,
                        useDeterministicOrdering: useDeterministicOrdering,
                        workingSpace: workingSpace,
                        success: successPointer
                    )
                )
            }
            return success
        }

        // Iterate through the map elements, copying the key and value into the working space.
        while gotNextElement() {
            let behavior = try perform(workingSpace)
            guard behavior == .continue else { break }
        }
    }

    /// Ensures the dictionary storage for `field` has been initialized and its presence updated, then invokes `body`
    /// with its raw pointer and map entry schema while keeping `self` alive.
    ///
    /// - Precondition: The field must be a map field.
    private func withInitializedMap<Result>(
        for field: MessageSchema.Field,
        _ body: (UnsafeMutableRawPointer, MessageSchema) throws -> Result
    ) rethrows -> Result {
        try withUnsafeMutablePointerToElements { elements in
            let mapSchema = withSchema { $0.messageSchema(for: field) }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            if !isPresent(field) {
                // If the field is not present, initialize it with an empty dictionary and update its presence.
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
    }

    /// Inserts a new entry into the map field that has been read into the given working space, overwriting any existing
    /// value for the same key.
    ///
    /// If the field is not yet present, its map value will be initialized first.
    ///
    /// - Precondition: The field must be a map field.
    @inline(never)
    func insertMapEntry(in field: MessageSchema.Field, from workingSpace: MessageStorage) {
        withInitializedMap(for: field) { pointer, mapSchema in
            mapSchema.invokeWitness(
                .mapInsertElement(pointer: pointer, workingSpace: workingSpace, wasDuplicate: nil)
            )
        }
    }

    /// Inserts a new entry into the map field that has been read into the given working space, returning `true` if the
    /// key was not already present or `false` if an existing entry with the same key was overwritten.
    ///
    /// If the field is not yet present, its map value will be initialized first.
    ///
    /// - Precondition: The field must be a map field.
    @inline(never)
    internal func insertUniqueMapEntry(in field: MessageSchema.Field, from workingSpace: MessageStorage) -> Bool {
        withInitializedMap(for: field) { pointer, mapSchema in
            var wasDuplicate = false
            withUnsafeMutablePointer(to: &wasDuplicate) { wasDuplicatePointer in
                mapSchema.invokeWitness(
                    .mapInsertElement(
                        pointer: pointer,
                        workingSpace: workingSpace,
                        wasDuplicate: wasDuplicatePointer
                    )
                )
            }
            return !wasDuplicate
        }
    }

    /// Returns `true` if the map field is present and contains an entry for the key currently stored in `workingSpace`.
    ///
    /// - Precondition: The field must be a map field.
    @inline(never)
    internal func containsMapKey(in field: MessageSchema.Field, from workingSpace: MessageStorage) -> Bool {
        guard isPresent(field) else { return false }
        return withUnsafeMutablePointerToElements { elements in
            let mapSchema = withSchema { $0.messageSchema(for: field) }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            var result = false
            withUnsafeMutablePointer(to: &result) { resultPointer in
                mapSchema.invokeWitness(
                    .mapContainsKey(pointer: pointer, workingSpace: workingSpace, result: resultPointer)
                )
            }
            return result
        }
    }

    /// Checks equality between two map fields.
    ///
    /// - Precondition: The field must be present and must be a map field.
    func isMapField(_ field: MessageSchema.Field, equalToSameFieldIn other: MessageStorage) -> Bool {
        withUnsafeMutablePointerToElements { elements in
            let mapSchema = withSchema { $0.messageSchema(for: field) }
            let offset = withSchema { $0.byteOffset(of: field) }
            let pointer = UnsafeMutableRawPointer(elements) + offset
            return other.withUnsafeMutablePointerToElements { otherElements in
                var result: Bool = false
                withUnsafeMutablePointer(to: &result) {
                    mapSchema.invokeWitness(
                        .mapCheckEquality(
                            lhs: pointer,
                            rhs: UnsafeMutableRawPointer(otherElements) + offset,
                            result: $0
                        )
                    )
                }
                return result
            }
        }
    }

    /// Hashes the map field in this storage into the given hasher.
    ///
    /// The hash is computed by the underlying Swift `Dictionary`, so it is independent of the dictionary's iteration
    /// order and consistent with `isMapField(_:equalToSameFieldIn:)`.
    ///
    /// - Precondition: The field must be present and must be a map field.
    func hashMapField(_ field: MessageSchema.Field, into hasher: inout Hasher) {
        withUnsafeMutablePointerToElements { elements in
            let mapSchema = withSchema { $0.messageSchema(for: field) }
            let pointer =
                UnsafeMutableRawPointer(elements)
                + withSchema { $0.byteOffset(of: field) }
            withUnsafeMutablePointer(to: &hasher) {
                mapSchema.invokeWitness(.mapHash(pointer: pointer, hasher: $0))
            }
        }
    }
}
