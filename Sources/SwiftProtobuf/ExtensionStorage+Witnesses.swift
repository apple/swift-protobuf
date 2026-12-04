// Sources/SwiftProtobuf/ExtensionStorage+Witnesses.swift - Message/enum witness helpers for extensions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Helper methods for calling message, enum, and map witness functions on
/// extension fields to keep the call sites within the rest of the runtime
/// clean.
///
// -----------------------------------------------------------------------------

// MARK: - Message witness helpers

extension ExtensionStorage {
    /// Returns the storage for the given submessage field.
    ///
    /// - Precondition: The field must be present and must be a message or group field.
    func messageStorage(forAssumedPresentSingularMessageField ext: ExtensionSchema) -> MessageStorage {
        withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.messageStorageOfSingularMessageField }!
    }

    /// Returns storage for the given singular message field, ensuring that it is unique for mutation.
    ///
    /// If the field is not yet present, its value will be initialized first.
    ///
    /// - Precondition: The field must be a singular message or group field.
    @inline(never)
    func uniqueMessageStorage(forSingularMessageField ext: ExtensionSchema) -> MessageStorage {
        var submessageStorage: Unmanaged<MessageStorage>? = nil
        withUnsafeMutablePointer(to: &submessageStorage) { submessageStoragePointer in
            let found: Void? = withStoredValue(forFieldNumber: ext.field.fieldNumber) { value in
                // The message already exists, so ensure that its storage is unique for mutation
                // before returning it.
                ext.messageSchema.invokeWitness(
                    .messageGetUniqueStorage(
                        pointer: value.unsafeMutableRawPointer,
                        result: submessageStoragePointer
                    )
                )
            }
            if found == nil {
                // If the extension is not present, initialize it.
                let value = ExtensionValueStorage(uninitializedMessageExtensionField: ext)
                ext.messageSchema.invokeWitness(
                    .messageInitialize(
                        pointer: value.unsafeMutableRawPointer,
                        result: submessageStoragePointer
                    )
                )
                setStoredValue(value)
            }
        }
        return submessageStorage!.takeUnretainedValue()
    }

    /// Returns the number of elements for the given repeated submessage field.
    ///
    /// - Precondition: The field must be present and must be a repeated message or group field.
    func elementCount(forAssumedPresentRepeatedMessageField ext: ExtensionSchema) -> Int {
        withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.elementCountOfRepeatedMessageField }!
    }

    /// Returns the storage for the element at the given index in the given repeated submessage field.
    ///
    /// - Precondition: The field must be present and must be a repeated message or group field.
    func messageStorage(
        at index: Int,
        inAssumedPresentRepeatedMessageField ext: ExtensionSchema
    ) -> MessageStorage {
        withStoredValue(forFieldNumber: ext.field.fieldNumber) {
            $0.messageStorage(atRepeatedMessageFieldIndex: index)
        }!
    }

    /// Performs the given action for each message in the repeated message or group field.
    ///
    /// - Precondition: The field must be present and must be a repeated message or group field.
    func forEachMessage(
        inAssumedPresentRepeatedMessageField ext: ExtensionSchema,
        perform: (MessageStorage) throws -> IterationBehavior
    ) rethrows {
        let found: Void? = try withStoredValue(forFieldNumber: ext.field.fieldNumber) { value in
            let count = value.elementCountOfRepeatedMessageField
            for i in 0..<count {
                let behavior = try perform(value.messageStorage(atRepeatedMessageFieldIndex: i))
                guard behavior == .continue else { break }
            }
        }
        precondition(found != nil, "Repeated message extension field must be present")
    }

    /// Appends a new element to the repeated message or group field and returns its storage.
    ///
    /// If the field is not yet present, its array value will be initialized first.
    ///
    /// - Precondition: The field must be a repeated message or group field.
    func messageStorage(forNewlyAppendedElementOfRepeatedMessageField ext: ExtensionSchema) -> MessageStorage {
        var submessageStorage: Unmanaged<MessageStorage>? = nil
        withUnsafeMutablePointer(to: &submessageStorage) { submessageStoragePointer in
            withStoredValue(
                for: ext,
                insertingIfAbsent: {
                    // If the extension is not present, initialize it to an empty array.
                    let value = ExtensionValueStorage(uninitializedMessageExtensionField: ext)
                    ext.messageSchema.invokeWitness(.arrayInitialize(pointer: value.unsafeMutableRawPointer))
                    return value
                },
                body: { value in
                    // Append a new element to the array and return its storage.
                    ext.messageSchema.invokeWitness(
                        .arrayAppendNew(
                            pointer: value.unsafeMutableRawPointer,
                            result: submessageStoragePointer
                        )
                    )
                }
            )
        }
        return submessageStorage!.takeUnretainedValue()
    }
}

// MARK: - Enum witness helpers

extension ExtensionStorage {
    /// Returns the number of elements for the given repeated enum field.
    ///
    /// - Precondition: The field must be present and must be a repeated enum field.
    func elementCount(forAssumedPresentRepeatedEnumField ext: ExtensionSchema) -> Int {
        withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.elementCountOfRepeatedEnumField }!
    }

    /// Returns the raw value for the enum element at the given index in the given repeated enum field.
    ///
    /// - Precondition: The field must be present and must be a repeated enum field.
    func rawValue(at index: Int, inAssumedPresentRepeatedEnumField ext: ExtensionSchema) -> Int32 {
        withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.rawValue(atRepeatedEnumFieldIndex: index) }!
    }

    /// Performs the given action for each raw value in the repeated enum field.
    ///
    /// - Precondition: The field must be present and must be a repeated enum field.
    func forEachRawValue(
        inAssumedPresentRepeatedEnumField ext: ExtensionSchema,
        perform: (Int32) throws -> IterationBehavior
    ) rethrows {
        let found: Void? = try withStoredValue(forFieldNumber: ext.field.fieldNumber) { value in
            let count = value.elementCountOfRepeatedEnumField
            for i in 0..<count {
                let behavior = try perform(value.rawValue(atRepeatedEnumFieldIndex: i))
                guard behavior == .continue else { break }
            }
        }
        precondition(found != nil, "Repeated enum extension field must be present")
    }

    /// Appends a new element with the given raw value to the repeated enum field.
    ///
    /// If the field is not yet present, its array value will be initialized first.
    ///
    /// - Precondition: The field must be a repeated enum field.
    func appendEnumValue(withRawValue rawValue: Int32, toRepeatedEnumField ext: ExtensionSchema) {
        withStoredValue(
            for: ext,
            insertingIfAbsent: {
                // If the extension is not present, initialize it to an empty array.
                let value = ExtensionValueStorage(uninitializedMessageExtensionField: ext)
                ext.enumSchema.invokeWitness(.arrayInitialize(pointer: value.unsafeMutableRawPointer))
                return value
            },
            body: { value in
                ext.enumSchema.invokeWitness(
                    .arrayAppendRawValue(
                        pointer: value.unsafeMutableRawPointer,
                        rawValue: rawValue
                    )
                )
            }
        )
    }
}

// MARK: - Value-level witness helpers

extension ExtensionValueStorage {
    /// The storage of the submessage held by this value.
    ///
    /// - Precondition: The value must be for a singular message or group field.
    var messageStorageOfSingularMessageField: MessageStorage {
        var submessageStorage: Unmanaged<MessageStorage>? = nil
        withUnsafeMutablePointer(to: &submessageStorage) {
            schema.messageSchema.invokeWitness(
                .messageGetStorage(pointer: unsafeRawPointer, result: $0)
            )
        }
        return submessageStorage!.takeUnretainedValue()
    }

    /// The number of elements in the array held by this value.
    ///
    /// - Precondition: The value must be for a repeated message or group field.
    var elementCountOfRepeatedMessageField: Int {
        var count: Int = 0
        withUnsafeMutablePointer(to: &count) {
            schema.messageSchema.invokeWitness(.arrayGetCount(pointer: unsafeRawPointer, result: $0))
        }
        return count
    }

    /// Returns the storage for the element at the given index in the array held by this value.
    ///
    /// - Precondition: The value must be for a repeated message or group field.
    func messageStorage(atRepeatedMessageFieldIndex index: Int) -> MessageStorage {
        var submessageStorage: Unmanaged<MessageStorage>? = nil
        withUnsafeMutablePointer(to: &submessageStorage) {
            schema.messageSchema.invokeWitness(
                .arrayGetElementStorage(pointer: unsafeRawPointer, index: index, result: $0)
            )
        }
        return submessageStorage!.takeUnretainedValue()
    }

    /// The number of elements in the array held by this value.
    ///
    /// - Precondition: The value must be for a repeated enum field.
    var elementCountOfRepeatedEnumField: Int {
        var count: Int = 0
        withUnsafeMutablePointer(to: &count) {
            schema.enumSchema.invokeWitness(.arrayGetCount(pointer: unsafeRawPointer, result: $0))
        }
        return count
    }

    /// Returns the raw value of the element at the given index in the array held by this value.
    ///
    /// - Precondition: The value must be for a repeated enum field.
    func rawValue(atRepeatedEnumFieldIndex index: Int) -> Int32 {
        var rawValue: Int32 = 0
        withUnsafeMutablePointer(to: &rawValue) {
            schema.enumSchema.invokeWitness(
                .arrayGetElementRawValue(pointer: unsafeRawPointer, index: index, result: $0)
            )
        }
        return rawValue
    }
}
