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
    /// Every component must exactly match a field's proto name, and every component except the last
    /// must name a singular message or group field.
    func isPathValid(_ path: String) -> Bool {
        let utf8 = path.utf8
        var cursor = utf8.startIndex
        var currentSchema = self

        while true {
            let dotIndex = utf8[cursor...].firstIndex(of: UInt8(ascii: "."))
            let endIndex = dotIndex ?? utf8.endIndex
            guard cursor < endIndex else {
                // Empty path or empty component (leading, trailing, or consecutive dot).
                return false
            }

            let component = String(decoding: utf8[cursor..<endIndex], as: UTF8.self)
            // `fieldNumber(forTextName:)` has a fallback that allows lowercased group names.
            // Field masks require exact proto field names, so double-check the name.
            guard
                let fieldNumber = currentSchema.fieldNumber(forTextName: component),
                let textName = currentSchema.textName(forFieldNumber: fieldNumber),
                textName.utf8CodeUnitsEqual(component)
            else {
                return false
            }

            guard let dotIndex else {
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
            currentSchema = currentSchema.messageSchema(for: field)
            cursor = utf8.index(after: dotIndex)
        }
    }
}

#endif
