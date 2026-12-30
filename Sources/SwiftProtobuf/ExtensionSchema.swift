// Sources/SwiftProtobuf/ExtensionSchema.swift - Extension support
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Describes the schema of a particular extension field.
///
// -----------------------------------------------------------------------------

/// Describes a single extension field with enough detail for it to be modified in memory and to be serialized and
/// parsed.
public class ExtensionSchema: @unchecked Sendable {
    // Using `UnsafeRawBufferPointer` requires that we declare the `Sendable` conformance as
    // `@unchecked`. Clearly this is safe because the pointer obtained from a `StaticString` is an
    // immortal compile-time constant and we only read from it, and because the resolver functions
    // do not capture mutable state.

    /// The encoded schema of the extension field.
    ///
    /// ## Encoded Schema
    ///
    /// Like the message schema, the extension schema is encoded in UTF-8-compatible form as a `StaticString`:
    ///
    /// ```
    /// +---------+--------------+----------------------------+
    /// | Bytes 0 | Bytes 1-13   | Bytes 14-variable          |
    /// | Version | Field schema | Length-prefixed field name |
    /// +---------+--------------+----------------------------+
    /// ```
    ///
    /// *   Byte 0: A `UInt8` that describes the version of the schema. Currently, this is always 0. This value allows
    ///     for future enhancements to be made to the schema but preserving backward compatibility. **Important:** This
    ///     must always match the version number of the message schema used by the same generation.
    /// *   Bytes 1-13: The schema of the extension field. This is identical to the schema defined by
    ///     `MessageSchema.Field` for the message schema with the same version number.
    /// *   Bytes 14-variable: A 7-bit-encoded 2-byte integer indicating the length of the extension's name followed by
    ///     the UTF-8 blob that contains the name of the extension field.
    ///
    /// Note that even though extension fields use the same schema as regular fields, not all of the values are actually
    /// used. For example, presence is tracked differently and the byte offsets are always zero because extension fields
    /// are stored differently in memory that regular fields. This means that the schema string is slightly larger than
    /// it needs to be, but it is a worthwhile trade-off to let us reuse the same field schema code in the runtime and
    /// in the generator.
    private let schema: UnsafeRawBufferPointer

    @_spi(ForGeneratedCodeOnly)
    public typealias ExtendedMessageResolver = () -> MessageSchema

    @_spi(ForGeneratedCodeOnly)
    public typealias SubmessageOrEnumResolver = () -> SubmessageOrEnumSchema?

    /// The function that is invoked to retrieve the schema of the message that this extension field extends.
    let extendedMessageResolver: ExtendedMessageResolver

    /// The function that is invoked to retrieve the schema for a submessage or enum field.
    let submessageOrEnumResolver: SubmessageOrEnumResolver

    /// Cached field number decoded from `schema` at initialization time to avoid re-decoding the 5-byte base-128
    /// integer on every extension lookup.
    @usableFromInline package let cachedFieldNumber: UInt32

    /// Lock-free cache for the resolved submessage or enum schema (allocated only for message, group, and enum
    /// extensions).
    private let subschemaCache: ResolvedSubschemaCache?

    /// Creates a new extension schema for an extension field that is not a message or enum field.
    @_spi(ForGeneratedCodeOnly)
    public convenience init(schema: StaticString, extendedMessageResolver: @escaping ExtendedMessageResolver) {
        self.init(
            schema: schema,
            extendedMessageResolver: extendedMessageResolver,
            submessageOrEnumResolver: {
                preconditionFailure("submessageOrEnumResolver called on non-message/group extension field")
            }
        )
    }

    /// Creates a new extension schema and submessage operations from the given values.
    @_spi(ForGeneratedCodeOnly)
    public init(
        schema: StaticString,
        extendedMessageResolver: @escaping ExtendedMessageResolver,
        submessageOrEnumResolver: @escaping SubmessageOrEnumResolver
    ) {
        precondition(
            schema.hasPointerRepresentation,
            "The schema string should have a pointer-based representation; this is a generator bug"
        )
        let schemaBuffer = schema.rawBufferPointer
        assert(
            schemaBuffer.count >= extensionSchemaHeaderSize,
            "The schema is too short to contain an extension schema header; this is a generator bug"
        )
        precondition(
            Self.version(from: schemaBuffer) == 0,
            "This runtime only supports version 0 extension schemas"
        )
        let nameLengthOffset = extensionSchemaHeaderSize + fieldSchemaSize
        assert(
            schemaBuffer.count >= nameLengthOffset + 2,
            "The schema is too short to contain an extension field schema and name length; this is a generator bug"
        )
        assert(
            schemaBuffer.count
                >= nameLengthOffset + 2 + fixed2ByteBase128(in: schemaBuffer, atByteOffset: nameLengthOffset),
            "The schema is too short to contain the extension field name; this is a generator bug"
        )
        self.schema = schemaBuffer
        self.extendedMessageResolver = extendedMessageResolver
        self.submessageOrEnumResolver = submessageOrEnumResolver
        let field = MessageSchema.Field(
            slice: schemaBuffer[extensionSchemaHeaderSize..<(extensionSchemaHeaderSize + fieldSchemaSize)]
        )
        self.cachedFieldNumber = field.fieldNumber
        switch field.rawFieldType {
        case .message, .group, .enum:
            self.subschemaCache = ResolvedSubschemaCache(count: 1)
        default:
            self.subschemaCache = nil
        }
    }
}

/// The size, in bytes, of the header the describes the overall extension schema.
private var extensionSchemaHeaderSize: Int { 1 }

extension ExtensionSchema {
    /// The `MessageSchema` of the message that this extension field extends.
    package var extendedMessage: MessageSchema { extendedMessageResolver() }

    /// Returns whether `self` and `other` describe the same extension field type and in-memory storage layout.
    @inlinable
    func isCompatible(with other: ExtensionSchema) -> Bool {
        if self === other {
            return true
        }
        return isStructurallyCompatible(with: other)
    }

    /// Cold-path structural compatibility check used when two distinct `ExtensionSchema` instances are compared.
    @usableFromInline @inline(never)
    func isStructurallyCompatible(with other: ExtensionSchema) -> Bool {
        guard cachedFieldNumber == other.cachedFieldNumber else {
            return false
        }
        let selfField = self.field
        let otherField = other.field
        guard
            selfField.fieldMode.cardinality == otherField.fieldMode.cardinality,
            selfField.rawFieldType == otherField.rawFieldType
        else {
            return false
        }
        switch selfField.rawFieldType {
        case .group, .message:
            return self.messageSchema === other.messageSchema
        case .enum:
            return self.enumSchema === other.enumSchema
        default:
            return true
        }
    }

    /// Helper function to read the version of the given schema string.
    ///
    /// Currently, the runtime only supports version 0. If the schema needs to change in a breaking way, the generator
    /// should increment the version and the runtime implementation should detect the new version while maintaining the
    /// ability to read the older schemas.
    private static func version(from schema: UnsafeRawBufferPointer) -> UInt8 {
        schema.load(fromByteOffset: 0, as: UInt8.self)
    }

    /// The schema of the extension field.
    @usableFromInline var field: MessageSchema.Field {
        MessageSchema.Field(slice: schema[extensionSchemaHeaderSize..<(extensionSchemaHeaderSize + fieldSchemaSize)])
    }

    /// The field number of the extension field.
    public var fieldNumber: Int {
        Int(cachedFieldNumber)
    }

    /// The name of the extension field.
    public var fieldName: String {
        String(protobufUTF8Name: utf8FieldName)
    }

    /// The UTF-8 name of the extension field.
    var utf8FieldName: UTF8Name {
        let lengthOffset = extensionSchemaHeaderSize + fieldSchemaSize
        let length = fixed2ByteBase128(in: schema, atByteOffset: lengthOffset)
        let nameStart = lengthOffset + 2
        return UTF8Name(start: schema.baseAddress! + nameStart, count: length)
    }

    /// The message schema for this extension field, if it is a message or group.
    ///
    /// - Precondition: The extension field must be a message or group field.
    @usableFromInline
    var messageSchema: MessageSchema {
        if let subschemaCache {
            return subschemaCache.messageSchema(at: 1) { resolveMessageSchema() }
        }
        return resolveMessageSchema()
    }

    private func resolveMessageSchema() -> MessageSchema {
        switch submessageOrEnumResolver() {
        case nil:
            #if arch(wasm32) || hasFeature(Embedded)
            preconditionFailure(
                "Missing message schema; implicit weak linkage fallbacks are not supported on this platform"
            )
            #else
            return SwiftProtobuf_ImplicitWeakMessage.messageSchema
            #endif
        case .message(let messageSchema)?:
            return messageSchema
        case .enum?:
            fatalError("messageSchema called on non-message/group extension field")
        }
    }

    /// The enum schema for this extension field, if it is an enum.
    ///
    /// - Precondition: The extension field must be an enum field.
    @usableFromInline
    var enumSchema: EnumSchema {
        if let subschemaCache {
            return subschemaCache.enumSchema(at: 1) { resolveEnumSchema() }
        }
        return resolveEnumSchema()
    }

    private func resolveEnumSchema() -> EnumSchema {
        switch submessageOrEnumResolver() {
        case nil:
            #if arch(wasm32) || hasFeature(Embedded)
            preconditionFailure(
                "Missing enum schema; implicit weak linkage fallbacks are not supported on this platform"
            )
            #else
            return SwiftProtobuf_ImplicitWeakEnum.enumSchema
            #endif
        case .enum(let enumSchema)?:
            return enumSchema
        case .message?:
            fatalError("enumSchema called on non-enum extension field")
        }
    }
}
