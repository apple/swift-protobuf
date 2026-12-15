// Sources/SwiftProtobuf/AnyMessageStorage.swift - Custom storage for Any WKT
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Hand written storage class for Google_Protobuf_Any to support on demand
/// transforms between the formats.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

private func serializeAnyJSON(
    for message: any Message,
    typeURL: String,
    options: JSONEncodingOptions
) throws -> String {
    var visitor = try JSONEncodingVisitor(type: type(of: message), options: options)
    visitor.startObject(message: message)
    visitor.encodeField(name: "@type", stringValue: typeURL)
    if let value = message as? Google_Protobuf_Value, value.kind == nil {
        // A `google.protobuf.Value` with nothing set has no JSON form, so like
        // C++, leave out "value" instead of failing.
    } else if let m = message as? (any _CustomJSONCodable) {
        let value = try m.encodedJSONString(options: options)
        visitor.encodeField(name: "value", jsonText: value)
    } else {
        try message.traverse(visitor: &visitor)
    }
    visitor.endObject()
    return visitor.stringResult
}

private func emitVerboseTextForm(visitor: inout TextFormatEncodingVisitor, message: any Message, typeURL: String) {
    let url: String
    if typeURL.isEmpty {
        url = buildTypeURL(forMessage: message, typePrefix: defaultAnyTypeURLPrefix)
    } else {
        url = typeURL
    }
    visitor.visitAnyVerbose(value: message, typeURL: url)
}

private func hasNonEmptyTypeURLPrefixAndName(_ typeURL: String) -> Bool {
    let utf8 = typeURL.utf8
    guard let lastSlash = utf8.lastIndex(of: UInt8(ascii: "/")),
        utf8[utf8.startIndex] != UInt8(ascii: "/"),
        utf8.index(after: lastSlash) < utf8.endIndex
    else {
        return false
    }
    return true
}

// The verbose text form writes the type URL unquoted between "[" and "]", so it
// can only be used for a URL that has a non-empty prefix before "/", a non-empty
// type name after "/", and is read back unchanged by
// TextFormatScanner.parseComplexFieldName(). Anything else (e.g. "]", "{" or
// whitespace) could end the name early or produce unparseable output.
private func canUseVerboseTextForm(typeURL: String) -> Bool {
    func isHexDigit(_ c: UInt8?) -> Bool {
        guard let c = c else { return false }
        return (c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9"))
            || (c >= UInt8(ascii: "a") && c <= UInt8(ascii: "f"))
            || (c >= UInt8(ascii: "A") && c <= UInt8(ascii: "F"))
    }
    guard hasNonEmptyTypeURLPrefixAndName(typeURL) else {
        return false
    }
    var bytes = typeURL.utf8.makeIterator()
    while let c = bytes.next() {
        switch c {
        case UInt8(ascii: "a")...UInt8(ascii: "z"),
            UInt8(ascii: "A")...UInt8(ascii: "Z"),
            UInt8(ascii: "0")...UInt8(ascii: "9"):
            continue
        case UInt8(ascii: "%"):
            guard isHexDigit(bytes.next()), isHexDigit(bytes.next()) else {
                return false
            }
        default:
            guard "_.-~!$&()*=+,;/".utf8.contains(c) else {
                return false
            }
        }
    }
    return true
}

private func asJSONObject(body: [UInt8]) -> Data {
    let asciiOpenCurlyBracket = UInt8(ascii: "{")
    let asciiCloseCurlyBracket = UInt8(ascii: "}")

    var result = Data()
    result.reserveCapacity(body.count + 2)
    result.append(asciiOpenCurlyBracket)
    result.append(contentsOf: body)
    result.append(asciiCloseCurlyBracket)
    return result
}

private func unpack(
    contentJSON: [UInt8],
    extensions: any ExtensionMap,
    options: JSONDecodingOptions,
    as messageType: any Message.Type
) throws -> any Message {
    guard messageType is any _CustomJSONCodable.Type else {
        let contentJSONAsObject = asJSONObject(body: contentJSON)
        return try messageType.init(jsonUTF8Bytes: contentJSONAsObject, extensions: extensions, options: options)
    }

    var value: String?
    try contentJSON.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
        if body.count > 0 {
            // contentJSON will be the valid JSON for inside an object (everything but
            // the '{' and '}', so minimal validation is needed.
            var scanner = JSONScanner(source: body, options: options, extensions: extensions)
            while !scanner.complete {
                let key = try scanner.nextQuotedString()
                try scanner.skipRequiredColon()
                if key == "value" {
                    // A WKT should only ever have one "value".
                    guard value == nil else {
                        throw AnyUnpackError.malformedWellKnownTypeJSON
                    }
                    value = try scanner.skip()
                } else if options.ignoreUnknownFields {
                    let _ = try scanner.skip()
                } else {
                    // The only thing within a WKT should be "value".
                    throw AnyUnpackError.malformedWellKnownTypeJSON
                }
                if !scanner.complete {
                    try scanner.skipRequiredComma()
                }
            }
        }
    }
    guard options.messageDepthLimit > 1 else {
        throw JSONDecodingError.messageDepthLimit
    }
    guard let value else {
        // An omitted "value" means the WKT has its default value (this matches
        // what the other protobuf implementations do).
        return messageType.init()
    }
    var nestedOptions = options
    nestedOptions.messageDepthLimit -= 1
    return try messageType.init(jsonString: value, extensions: extensions, options: nestedOptions)
}

internal class AnyMessageStorage {
    // The two properties generated Google_Protobuf_Any will reference.
    var _typeURL = String()
    var _value: Data {
        // Remapped to the internal `state`.
        get {
            switch state {
            case .binary(let value):
                return value
            case .message(let message):
                do {
                    return try message.serializedBytes(partial: true)
                } catch {
                    return Data()
                }
            case .contentJSON(let contentJSON, let options):
                guard let messageType = Google_Protobuf_Any.messageType(forTypeURL: _typeURL) else {
                    return Data()
                }
                do {
                    let m = try unpack(
                        contentJSON: contentJSON,
                        extensions: SimpleExtensionMap(),
                        options: options,
                        as: messageType
                    )
                    return try m.serializedBytes(partial: true)
                } catch {
                    return Data()
                }
            }
        }
        set {
            state = .binary(newValue)
        }
    }

    /// Visits the fields of this Any with the contained message encoded in place
    /// of the `value` bytes, and returns true. Returns false, having visited
    /// nothing, when the value is already held as bytes; the caller then uses the
    /// generated `traverse(visitor:)`.
    ///
    /// Building `_value` for a `.message` or `.contentJSON` state serializes the
    /// contained message, and the binary encoders read it during both the size
    /// and the write pass (and the generated `traverse` reads it twice). If that
    /// message holds another such Any, every level multiplies the work, so the
    /// contained message is encoded in place instead.
    ///
    /// This mirrors the generated `Google_Protobuf_Any.traverse(visitor:)`,
    /// including skipping an empty `value`, so the two binary encoders only have
    /// to supply `visitValue`: writing field 2 from the contained message and the
    /// size already computed for it here.
    internal func traverseForBinaryEncoding<V: Visitor>(
        visitor: inout V,
        unknownFields: UnknownStorage,
        visitValue: (inout V, any Message, Int) throws -> Void
    ) throws -> Bool {
        let valueMessage: any Message
        switch state {
        case .binary:
            return false
        case .message(let message):
            valueMessage = message
        case .contentJSON(let contentJSON, let options):
            // The generated traverse() gets this check from preTraverse(), but the
            // binary encoders no longer reach it for this state, so the decode that
            // is allowed to fail happens here instead.
            guard let messageType = Google_Protobuf_Any.messageType(forTypeURL: _typeURL) else {
                throw BinaryEncodingError.anyTranscodeFailure
            }
            do {
                valueMessage = try unpack(
                    contentJSON: contentJSON,
                    extensions: SimpleExtensionMap(),
                    options: options,
                    as: messageType
                )
            } catch {
                throw BinaryEncodingError.anyTranscodeFailure
            }
        }
        if !_typeURL.isEmpty {
            try visitor.visitSingularStringField(value: _typeURL, fieldNumber: 1)
        }
        let valueSize = try BinaryEncodingSizeVisitor.serializedSize(of: valueMessage)
        if valueSize > 0 {
            try visitValue(&visitor, valueMessage, valueSize)
        }
        try unknownFields.traverse(visitor: &visitor)
        return true
    }

    enum InternalState {
        // a serialized binary
        // Note: Unlike contentJSON below, binary does not bother to capture the
        // decoding options. This is because the actual binary format is the binary
        // blob, i.e. - when decoding from binary, the spec doesn't include decoding
        // the binary blob, it is pass through. Instead there is a public api for
        // unpacking that takes new options when a developer decides to decode it.
        case binary(Data)
        // a message
        case message(any Message)
        // parsed JSON with the @type removed and the decoding options.
        case contentJSON([UInt8], JSONDecodingOptions)
    }
    var state: InternalState = .binary(Data()) {
        didSet {
            _binaryRemainingDepth = nil
        }
    }
    var _binaryRemainingDepth: Int?

    internal func recordDecodedBinaryDepthBudget(_ budget: Int) {
        guard self !== AnyMessageStorage.defaultInstance else { return }
        if case .binary = state {
            _binaryRemainingDepth = budget
        }
    }

    // This property is used as the initial default value for new instances of the type.
    // The type itself is protecting the reference to its storage via CoW semantics.
    // This will force a copy to be made of this reference when the first mutation occurs;
    // hence, it is safe to mark this as `nonisolated(unsafe)`.
    static nonisolated(unsafe) let defaultInstance = AnyMessageStorage()

    private init() {}

    init(copying source: AnyMessageStorage) {
        _typeURL = source._typeURL
        state = source.state
        _binaryRemainingDepth = source._binaryRemainingDepth
    }

    func isA<M: Message>(_ type: M.Type) -> Bool {
        if _typeURL.isEmpty {
            return false
        }
        let encodedType = typeName(fromURL: _typeURL)
        return encodedType == M.protoMessageName
    }

    // This is only ever called with the expectation that target will be fully
    // replaced during the unpacking and never as a merge.
    func unpackTo<M: Message>(
        target: inout M,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions
    ) throws {
        guard isA(M.self) else {
            throw AnyUnpackError.typeMismatch
        }

        switch state {
        case .binary(let data):
            var unpackOptions = options
            if let remainingDepth = _binaryRemainingDepth, remainingDepth < unpackOptions.messageDepthLimit {
                unpackOptions.messageDepthLimit = remainingDepth
            }
            guard unpackOptions.messageDepthLimit > 0 else {
                throw BinaryDecodingError.messageDepthLimit
            }
            target = try M(serializedBytes: data, extensions: extensions, partial: true, options: unpackOptions)

        case .message(let msg):
            if let message = msg as? M {
                // Already right type, copy it over.
                target = message
            } else {
                // Different type, serialize and parse.
                let bytes: [UInt8] = try msg.serializedBytes(partial: true)
                target = try M(serializedBytes: bytes, extensions: extensions, partial: true)
            }

        case .contentJSON(let contentJSON, let options):
            target =
                try unpack(
                    contentJSON: contentJSON,
                    extensions: extensions ?? SimpleExtensionMap(),
                    options: options,
                    as: M.self
                ) as! M
        }
    }

    // Called before the message is traversed to do any error preflights.
    // Since traverse() will use _value, this is our chance to throw
    // when _value can't.
    func preTraverse() throws {
        switch state {
        case .binary:
            // Nothing to be checked.
            break

        case .message:
            // When set from a developer provided message, partial support
            // is done. Any message that comes in from another format isn't
            // checked, and transcoding the isInitialized requirement is
            // never inserted.
            break

        case .contentJSON(let contentJSON, let options):
            // contentJSON requires we have the type available for decoding.
            guard let messageType = Google_Protobuf_Any.messageType(forTypeURL: _typeURL) else {
                throw BinaryEncodingError.anyTranscodeFailure
            }
            do {
                // Decodes the full JSON and then discard the result.
                // The regular traversal will decode this again by querying the
                // `value` field, but that has no way to fail.  As a result,
                // we need this to accurately handle decode errors.
                _ = try unpack(
                    contentJSON: contentJSON,
                    extensions: SimpleExtensionMap(),
                    options: options,
                    as: messageType
                )
            } catch {
                throw BinaryEncodingError.anyTranscodeFailure
            }
        }
    }

    #if FieldMaskUtilities
    internal func serializedContentJSONBytes(
        contentJSON: [UInt8],
        options: JSONDecodingOptions
    ) throws -> Data {
        guard let messageType = Google_Protobuf_Any.messageType(forTypeURL: _typeURL) else {
            throw BinaryEncodingError.anyTranscodeFailure
        }
        do {
            let m = try unpack(
                contentJSON: contentJSON,
                extensions: SimpleExtensionMap(),
                options: options,
                as: messageType
            )
            return try m.serializedBytes(partial: true)
        } catch {
            throw BinaryEncodingError.anyTranscodeFailure
        }
    }
    #endif
}

/// Custom handling for Text format.
extension AnyMessageStorage {
    func decodeTextFormat(typeURL url: String, decoder: inout TextFormatDecoder) throws {
        // Decoding the verbose form requires a non-empty prefix and type name
        // around "/" as well as a registered message type.
        guard hasNonEmptyTypeURLPrefixAndName(url),
            let messageType = Google_Protobuf_Any.messageType(forTypeURL: url)
        else {
            throw TextFormatDecodingError.malformedText
        }
        _ = decoder.scanner.skipOptionalColon()
        let terminator = try decoder.scanner.skipObjectStart()
        var subDecoder = try TextFormatDecoder(
            messageType: messageType,
            scanner: decoder.scanner,
            terminator: terminator
        )
        let decodedMessage: any Message
        if messageType == Google_Protobuf_Any.self {
            var any = Google_Protobuf_Any()
            try any.decodeTextFormat(decoder: &subDecoder)
            decodedMessage = any
        } else {
            var m = messageType.init()
            try m.decodeMessage(decoder: &subDecoder)
            decodedMessage = m
        }
        decoder.scanner = subDecoder.scanner
        _typeURL = url
        state = .message(decodedMessage)
    }

    // Specialized traverse for writing out a Text form of the Any.
    // This prefers the more-legible "verbose" format if it can
    // use it, otherwise will fall back to simpler forms.
    internal func textTraverse(visitor: inout TextFormatEncodingVisitor) {
        switch state {
        case .binary(let valueData):
            let effectiveBudget =
                _binaryRemainingDepth.map { min(visitor.recursionBudget, $0) } ?? visitor.recursionBudget
            if effectiveBudget > 0,
                canUseVerboseTextForm(typeURL: _typeURL),
                let messageType = Google_Protobuf_Any.messageType(forTypeURL: _typeURL)
            {
                // If we can decode it within the remaining recursion budget, we can
                // write the readable verbose form:
                do {
                    var binaryOptions = BinaryDecodingOptions()
                    binaryOptions.messageDepthLimit = effectiveBudget
                    let m = try messageType.init(
                        serializedBytes: valueData,
                        partial: true,
                        options: binaryOptions
                    )
                    let savedBudget = visitor.recursionBudget
                    visitor.recursionBudget = effectiveBudget
                    emitVerboseTextForm(visitor: &visitor, message: m, typeURL: _typeURL)
                    visitor.recursionBudget = savedBudget
                    return
                } catch {
                    // Fall through to just print the type and raw binary data.
                }
            }
            if !_typeURL.isEmpty {
                try! visitor.visitSingularStringField(value: _typeURL, fieldNumber: 1)
            }
            if !valueData.isEmpty {
                try! visitor.visitSingularBytesField(value: valueData, fieldNumber: 2)
            }

        case .message(let msg):
            if visitor.recursionBudget > 0 && (_typeURL.isEmpty || canUseVerboseTextForm(typeURL: _typeURL)) {
                emitVerboseTextForm(visitor: &visitor, message: msg, typeURL: _typeURL)
            } else {
                let url =
                    _typeURL.isEmpty ? buildTypeURL(forMessage: msg, typePrefix: defaultAnyTypeURLPrefix) : _typeURL
                if !url.isEmpty {
                    try! visitor.visitSingularStringField(value: url, fieldNumber: 1)
                }
                let valueData = _value
                if !valueData.isEmpty {
                    try! visitor.visitSingularBytesField(value: valueData, fieldNumber: 2)
                }
            }

        case .contentJSON(let contentJSON, let options):
            // If we can decode it within the remaining recursion budget, we can
            // write the readable verbose form:
            if canUseVerboseTextForm(typeURL: _typeURL),
                let messageType = Google_Protobuf_Any.messageType(forTypeURL: _typeURL)
            {
                let isCustomCodable = messageType is any _CustomJSONCodable.Type
                let effectiveBudget = min(
                    visitor.recursionBudget,
                    isCustomCodable ? options.messageDepthLimit - 1 : options.messageDepthLimit
                )
                if effectiveBudget > 0 {
                    do {
                        var unpackOptions = options
                        unpackOptions.messageDepthLimit =
                            isCustomCodable ? effectiveBudget + 1 : effectiveBudget
                        let m = try unpack(
                            contentJSON: contentJSON,
                            extensions: SimpleExtensionMap(),
                            options: unpackOptions,
                            as: messageType
                        )
                        let savedBudget = visitor.recursionBudget
                        visitor.recursionBudget = effectiveBudget
                        emitVerboseTextForm(visitor: &visitor, message: m, typeURL: _typeURL)
                        visitor.recursionBudget = savedBudget
                        return
                    } catch {
                        // Fall through to just print the raw JSON data
                    }
                }
            }
            if !_typeURL.isEmpty {
                try! visitor.visitSingularStringField(value: _typeURL, fieldNumber: 1)
            }
            // Build a readable form of the JSON:
            let contentJSONAsObject = asJSONObject(body: contentJSON)
            visitor.visitAnyJSONBytesField(value: contentJSONAsObject)
        }
    }
}

/// The obvious goal for Hashable/Equatable conformance would be for
/// hash and equality to behave as if we always decoded the inner
/// object and hashed or compared that.  Unfortunately, Any typically
/// stores serialized contents and we don't always have the ability to
/// deserialize it.  Since none of our supported serializations are
/// fully deterministic, we can't even ensure that equality will
/// behave this way when the Any contents are in the same
/// serialization.
///
/// As a result, we can only really perform a "best effort" equality
/// test.  Of course, regardless of the above, we must guarantee that
/// hashValue is compatible with equality.
extension AnyMessageStorage {
    // Can't use _valueData for a few reasons:
    // 1. Since decode is done on demand, two objects could be equal
    //    but created differently (one from JSON, one for Message, etc.),
    //    and the hash values have to be equal even if we don't have data
    //    yet.
    // 2. map<> serialization order is undefined. At the time of writing
    //    the Swift, Objective-C, and Go runtimes all tend to have random
    //    orders, so the messages could be identical, but in binary form
    //    they could differ.
    public func hash(into hasher: inout Hasher) {
        if !_typeURL.isEmpty {
            hasher.combine(_typeURL)
        }
    }

    func isEqualTo(other: AnyMessageStorage) -> Bool {
        if _typeURL != other._typeURL {
            return false
        }

        // Since the library does lazy Any decode, equality is a very hard problem.
        // It things exactly match, that's pretty easy, otherwise, one ends up having
        // to error on saying they aren't equal.
        //
        // The best option would be to have Message forms and compare those, as that
        // removes issues like map<> serialization order, some other protocol buffer
        // implementation details/bugs around serialized form order, etc.; but that
        // would also greatly slow down equality tests.
        //
        // Do our best to compare what is present have...

        // If both have messages, check if they are the same.
        if case .message(let myMsg) = state, case .message(let otherMsg) = other.state,
            type(of: myMsg) == type(of: otherMsg)
        {
            // Since the messages are known to be same type, we can claim both equal and
            // not equal based on the equality comparison.
            return myMsg.isEqualTo(message: otherMsg)
        }

        // If both have serialized data, and they exactly match; the messages are equal.
        // Because there could be map in the message, the fact that the data isn't the
        // same doesn't always mean the messages aren't equal. Likewise, the binary could
        // have been created by a library that doesn't order the fields, or the binary was
        // created using the appending ability in of the binary format.
        if case .binary(let myValue) = state, case .binary(let otherValue) = other.state, myValue == otherValue {
            return true
        }

        // If both have contentJSON, and they exactly match; the messages are equal.
        // Because there could be map in the message (or the JSON could just be in a different
        // order), the fact that the JSON isn't the same doesn't always mean the messages
        // aren't equal.
        if case .contentJSON(let myJSON, _) = state,
            case .contentJSON(let otherJSON, _) = other.state,
            myJSON == otherJSON
        {
            return true
        }

        // Out of options. To do more compares, the states conversions would have to be
        // done to do comparisons; and since equality can be used somewhat removed from
        // a developer (if they put protos in a Set, use them as keys to a Dictionary, etc),
        // the conversion cost might be to high for those uses.  Give up and say they aren't equal.
        return false
    }
}

// _CustomJSONCodable support for Google_Protobuf_Any
extension AnyMessageStorage {
    // Spec for Any says this should contain atleast one slash. Looking at upstream languages, most
    // actually look up the value in their runtime registries, but since we do deferred parsing
    // we can't assume the registry is complete, thus just do this minimal validation check.
    fileprivate func isTypeURLValid() -> Bool {
        _typeURL.contains(where: { $0 == "/" })
    }

    // Override the traversal-based JSON encoding
    // This builds an Any JSON representation from one of:
    //  * The message we were initialized with,
    //  * The JSON fields we last deserialized, or
    //  * The protobuf field we were deserialized from.
    // The last case requires locating the type, deserializing
    // into an object, then reserializing back to JSON.
    func encodedJSONString(options: JSONEncodingOptions) throws -> String {
        guard options.recursionBudget > 0 else {
            throw JSONEncodingError.anyTranscodeFailure
        }
        switch state {
        case .binary(let valueData):
            // Follow the C++ protostream_objectsource.cc's
            // ProtoStreamObjectSource::RenderAny() special casing of an empty value.
            if valueData.isEmpty && _typeURL.isEmpty {
                return "{}"
            }
            guard isTypeURLValid() else {
                if _typeURL.isEmpty {
                    throw SwiftProtobufError.JSONEncoding.emptyAnyTypeURL()
                }
                throw SwiftProtobufError.JSONEncoding.invalidAnyTypeURL(type_url: _typeURL)
            }
            let messageType = Google_Protobuf_Any.messageType(forTypeURL: _typeURL)
            // Empty data is a default-valued message. A regular message has no fields
            // to write, and an unregistered type can't be decoded, so just write the
            // type URL. A well-known type with a custom JSON representation still has
            // to write its default (e.g. `"value":0`), so it goes through the normal
            // transcode below, matching what an Any holding the message would write.
            if valueData.isEmpty && !(messageType is any _CustomJSONCodable.Type) {
                var jsonEncoder = JSONEncoder()
                jsonEncoder.startObject()
                jsonEncoder.startField(name: "@type")
                jsonEncoder.putStringValue(value: _typeURL)
                jsonEncoder.endObject()
                return jsonEncoder.stringResult
            }
            // Transcode by decoding the binary data to a message object
            // and then recode back into JSON.
            guard let messageType = messageType else {
                // If we don't have the type available, we can't decode the
                // binary value, so we're stuck.  (The Google spec does not
                // provide a way to just package the binary value for someone
                // else to decode later.)
                throw JSONEncodingError.anyTranscodeFailure
            }
            var nestedOptions = options
            nestedOptions.recursionBudget -= 1
            if let remainingDepth = _binaryRemainingDepth, remainingDepth < nestedOptions.recursionBudget {
                nestedOptions.recursionBudget = remainingDepth
            }
            guard nestedOptions.recursionBudget > 0 else {
                throw JSONEncodingError.anyTranscodeFailure
            }
            var binaryOptions = BinaryDecodingOptions()
            binaryOptions.messageDepthLimit = nestedOptions.recursionBudget
            guard
                let m = try? messageType.init(
                    serializedBytes: valueData,
                    partial: true,
                    options: binaryOptions
                )
            else {
                throw JSONEncodingError.anyTranscodeFailure
            }
            return try serializeAnyJSON(for: m, typeURL: _typeURL, options: nestedOptions)

        case .message(let msg):
            // We should have been initialized with a typeURL, make sure it is valid.
            if !_typeURL.isEmpty && !isTypeURLValid() {
                throw SwiftProtobufError.JSONEncoding.invalidAnyTypeURL(type_url: _typeURL)
            }
            var nestedOptions = options
            nestedOptions.recursionBudget -= 1
            guard nestedOptions.recursionBudget > 0 else {
                throw JSONEncodingError.anyTranscodeFailure
            }
            // If it was cleared, default it.
            let url = !_typeURL.isEmpty ? _typeURL : buildTypeURL(forMessage: msg, typePrefix: defaultAnyTypeURLPrefix)
            return try serializeAnyJSON(for: msg, typeURL: url, options: nestedOptions)

        case .contentJSON(let contentJSON, _):
            guard isTypeURLValid() else {
                if _typeURL.isEmpty {
                    throw SwiftProtobufError.JSONEncoding.emptyAnyTypeURL()
                }
                throw SwiftProtobufError.JSONEncoding.invalidAnyTypeURL(type_url: _typeURL)
            }
            var jsonEncoder = JSONEncoder()
            jsonEncoder.startObject()
            jsonEncoder.startField(name: "@type")
            jsonEncoder.putStringValue(value: _typeURL)
            if !contentJSON.isEmpty {
                jsonEncoder.append(staticText: ",")
                // NOTE: This doesn't really take `options` into account since it is
                // just reflecting out what was taken in originally.
                jsonEncoder.append(utf8Bytes: contentJSON)
            }
            jsonEncoder.endObject()
            return jsonEncoder.stringResult
        }
    }

    // TODO: If the type is well-known or has already been registered,
    // we should consider decoding eagerly.  Eager decoding would
    // catch certain errors earlier (good) but would probably be
    // a performance hit if the Any contents were never accessed (bad).
    // Of course, we can't always decode eagerly (we don't always have the
    // message type available), so the deferred logic here is still needed.
    func decodeJSON(from decoder: inout JSONDecoder) throws {
        try decoder.scanner.skipRequiredObjectStart()
        // Reset state
        _typeURL = String()
        state = .binary(Data())
        if decoder.scanner.skipOptionalObjectEnd() {
            return
        }

        var jsonEncoder = JSONEncoder()
        while true {
            let key = try decoder.scanner.nextQuotedString()
            try decoder.scanner.skipRequiredColon()
            if key == "@type" {
                let typeURL = try decoder.scanner.nextQuotedString()
                guard _typeURL.isEmpty else {
                    throw SwiftProtobufError.JSONDecoding.duplicateAnyTypeURL(
                        type_url: _typeURL,
                        duplicate_type_url: typeURL
                    )
                }
                _typeURL = typeURL
                guard isTypeURLValid() else {
                    throw SwiftProtobufError.JSONDecoding.invalidAnyTypeURL(type_url: _typeURL)
                }
            } else {
                jsonEncoder.startField(name: key)
                let keyValueJSON = try decoder.scanner.skip()
                jsonEncoder.append(text: keyValueJSON)
            }
            if decoder.scanner.skipOptionalObjectEnd() {
                if _typeURL.isEmpty {
                    throw SwiftProtobufError.JSONDecoding.emptyAnyTypeURL()
                }
                // Capture the options, but set the messageDepthLimit to be what
                // was left right now, as that is the limit when the JSON is finally
                // parsed.
                var updatedOptions = decoder.options
                updatedOptions.messageDepthLimit = decoder.scanner.recursionBudget
                state = .contentJSON(Array(jsonEncoder.dataResult), updatedOptions)
                return
            }
            try decoder.scanner.skipRequiredComma()
        }
    }
}
