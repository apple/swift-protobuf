// Sources/SwiftProtobuf/MessageSchema+FieldMask.swift - Field mask extensions for schemas
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Extensions to `MessageSchema` to support field masks.
///
// -----------------------------------------------------------------------------

#if FieldMaskUtilities

extension MessageSchema {
    /// Checks if a dot-separated path is valid for this message schema.
    ///
    /// Every component must exactly match a field's proto name, and every component except the last must name a
    /// singular message or group field.
    func isPathValid(_ path: String) -> Bool {
        isPathValid(path, rootReflectionTable: reflectionTable)
    }

    func isPathValid(_ path: String, rootReflectionTable: ReflectionTable) -> Bool {
        var pathCopy = path
        return pathCopy.withUTF8 { utf8 in
            var cursor = 0
            let count = utf8.count
            var currentSchema = self
            var currentTable = rootReflectionTable

            while true {
                var end = cursor
                while end < count && utf8[end] != UInt8(ascii: ".") {
                    end &+= 1
                }
                guard cursor < end else {
                    // Empty path or empty component (leading, trailing, or consecutive dot).
                    return false
                }

                let component = UTF8Name(UnsafeBufferPointer(rebasing: utf8[cursor..<end]))
                guard let fieldNumber = currentTable.fieldNumber(forProtoName: component) else {
                    return false
                }

                guard end < count else {
                    // This was the last component and it was found.
                    return true
                }

                // Only singular message and group fields can have sub-paths; repeated fields and maps
                // cannot be traversed.
                guard
                    let field = currentSchema[fieldNumber: fieldNumber],
                    field.fieldMode.cardinality == .scalar,
                    field.rawFieldType == .message || field.rawFieldType == .group
                else {
                    return false
                }
                let nextSchema = currentSchema.messageSchema(for: field)
                if nextSchema !== currentSchema {
                    currentSchema = nextSchema
                    currentTable = nextSchema.reflectionTable
                }
                cursor = end &+ 1
            }
        }
    }
}

#endif
