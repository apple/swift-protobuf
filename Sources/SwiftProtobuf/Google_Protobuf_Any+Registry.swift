// Sources/SwiftProtobuf/Google_Protobuf_Any+Registry.swift - Registry for JSON support
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Support for registering and looking up Message types. Used
/// in support of Google_Protobuf_Any.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

#if !os(WASI) && canImport(Dispatch)
import Dispatch
private let knownTypesQueue =
    DispatchQueue(
        label: "org.swift.protobuf.typeRegistry",
        attributes: .concurrent
    )
#endif

// TODO: Should these first four be exposed as methods to go with
// the general registry support?

internal func buildTypeURL(forMessage message: any Message, typePrefix: String) -> String {
    var url = typePrefix
    let needsSlash = typePrefix.isEmpty || typePrefix.last != "/"
    if needsSlash {
        url += "/"
    }
    return url + typeName(fromMessage: message)
}

internal func typeName(fromMessage message: any Message) -> String {
    let messageType = type(of: message)
    return messageType.protoMessageName
}

internal func typeName(fromURL s: String) -> String {
    var typeStart = s.startIndex
    var i = typeStart
    while i < s.endIndex {
        let c = s[i]
        i = s.index(after: i)
        if c == "/" {
            typeStart = i
        }
    }

    return String(s[typeStart..<s.endIndex])
}

// This is adapted from SwiftNIO so sendable checks don't flag issues with
// `knownTypes`. Another options would be something like NIO's `LockedValueBox`
// or moving the entire handling to a Task.
private final class UnsafeMutableTransferBox<Wrapped> {
    var wrappedValue: Wrapped
    init(_ wrappedValue: Wrapped) {
        self.wrappedValue = wrappedValue
    }
}

extension UnsafeMutableTransferBox: @unchecked Sendable {}

// All access to this should be done on `knownTypesQueue`.
private let knownTypes: UnsafeMutableTransferBox<[String: any Message.Type]> = .init([
    // Seeded with the Well Known Types.
    "google.protobuf.Any": Google_Protobuf_Any.self,
    "google.protobuf.BoolValue": Google_Protobuf_BoolValue.self,
    "google.protobuf.BytesValue": Google_Protobuf_BytesValue.self,
    "google.protobuf.DoubleValue": Google_Protobuf_DoubleValue.self,
    "google.protobuf.Duration": Google_Protobuf_Duration.self,
    "google.protobuf.Empty": Google_Protobuf_Empty.self,
    "google.protobuf.FieldMask": Google_Protobuf_FieldMask.self,
    "google.protobuf.FloatValue": Google_Protobuf_FloatValue.self,
    "google.protobuf.Int32Value": Google_Protobuf_Int32Value.self,
    "google.protobuf.Int64Value": Google_Protobuf_Int64Value.self,
    "google.protobuf.ListValue": Google_Protobuf_ListValue.self,
    "google.protobuf.StringValue": Google_Protobuf_StringValue.self,
    "google.protobuf.Struct": Google_Protobuf_Struct.self,
    "google.protobuf.Timestamp": Google_Protobuf_Timestamp.self,
    "google.protobuf.UInt32Value": Google_Protobuf_UInt32Value.self,
    "google.protobuf.UInt64Value": Google_Protobuf_UInt64Value.self,
    "google.protobuf.Value": Google_Protobuf_Value.self,
])

extension Google_Protobuf_Any {

    /// Register a message type so that Any objects can use
    /// them for decoding contents.
    ///
    /// This is currently only required in two cases:
    ///
    /// * When decoding Protobuf Text format.  Currently,
    ///   Any objects do not defer deserialization from Text
    ///   format.  Depending on how the Any objects are stored
    ///   in text format, the Any object may need to look up
    ///   the message type in order to deserialize itself.
    ///
    /// * When re-encoding an Any object into a different
    ///   format than it was decoded from.  For example, if
    ///   you decode a message containing an Any object from
    ///   JSON format and then re-encode the message into Protobuf
    ///   Binary format, the Any object will need to complete the
    ///   deferred deserialization of the JSON object before it
    ///   can re-encode.
    ///
    /// Note that well-known types are pre-registered for you and
    /// you do not need to register them from your code.
    ///
    /// Also note that this is not needed if you only decode and encode
    /// to and from the same format.
    ///
    /// Returns: true if the type was registered, false if something
    ///   else was already registered for the messageName.
    @discardableResult public static func register(messageType: any Message.Type) -> Bool {
        let messageTypeName = messageType.protoMessageName
        // Fast path: check under a concurrent read before taking an exclusive barrier lock.
        var existing: (any Message.Type)?
        execute(flags: .none) {
            existing = knownTypes.wrappedValue[messageTypeName]
        }
        if let existing {
            return existing == messageType
        }

        var result: Bool = false
        execute(flags: .barrier) {
            if let alreadyRegistered = knownTypes.wrappedValue[messageTypeName] {
                // Success/failure when something was already registered is
                // based on if they are registering the same class or trying
                // to register a different type
                result = alreadyRegistered == messageType
            } else {
                knownTypes.wrappedValue[messageTypeName] = messageType
                result = true
            }
        }

        return result
    }

    /// Returns the Message.Type expected for the given type URL.
    public static func messageType(forTypeURL url: String) -> (any Message.Type)? {
        let messageTypeName = typeName(fromURL: url)
        return messageType(forMessageName: messageTypeName)
    }

    /// Returns the Message.Type expected for the given proto message name.
    public static func messageType(forMessageName name: String) -> (any Message.Type)? {
        var result: (any Message.Type)?
        execute(flags: .none) {
            result = knownTypes.wrappedValue[name]
        }
        return result
    }

    /// Returns the message schema expected for the given type URL.
    public static func messageSchema(forTypeURL url: String) -> MessageSchema? {
        let messageTypeName = typeName(fromURL: url)
        guard let messageType = self.messageType(forMessageName: messageTypeName) else {
            return nil
        }
        if let generatedType = messageType as? any GeneratedMessage.Type {
            return generatedType.messageSchema
        }
        return messageType.init().messageSchema
    }
}

private enum DispatchFlags {
    case barrier
    case none
}

private func execute(flags: DispatchFlags, _ closure: () -> Void) {
    #if !os(WASI) && canImport(Dispatch)
    switch flags {
    case .barrier:
        knownTypesQueue.sync(flags: .barrier) {
            closure()
        }
    case .none:
        knownTypesQueue.sync {
            closure()
        }
    }
    #else
    closure()
    #endif
}
