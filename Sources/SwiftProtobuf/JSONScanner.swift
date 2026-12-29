// Sources/SwiftProtobuf/JSONScanner.swift - JSON format decoding
//
// Copyright (c) 2014 - 2019 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// JSON format decoding engine.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

private let asciiBell = UInt8(7)
private let asciiBackspace = UInt8(8)
private let asciiTab = UInt8(9)
private let asciiNewLine = UInt8(10)
private let asciiVerticalTab = UInt8(11)
private let asciiFormFeed = UInt8(12)
private let asciiCarriageReturn = UInt8(13)
private let asciiZero = UInt8(ascii: "0")
private let asciiOne = UInt8(ascii: "1")
private let asciiSeven = UInt8(ascii: "7")
private let asciiNine = UInt8(ascii: "9")
private let asciiColon = UInt8(ascii: ":")
private let asciiPeriod = UInt8(ascii: ".")
private let asciiPlus = UInt8(ascii: "+")
private let asciiComma = UInt8(ascii: ",")
private let asciiSemicolon = UInt8(ascii: ";")
private let asciiDoubleQuote = UInt8(ascii: "\"")
private let asciiSingleQuote = UInt8(ascii: "\'")
private let asciiBackslash = UInt8(ascii: "\\")
private let asciiForwardSlash = UInt8(ascii: "/")
private let asciiHash = UInt8(ascii: "#")
private let asciiEqualSign = UInt8(ascii: "=")
private let asciiUnderscore = UInt8(ascii: "_")
private let asciiQuestionMark = UInt8(ascii: "?")
private let asciiSpace = UInt8(ascii: " ")
private let asciiOpenSquareBracket = UInt8(ascii: "[")
private let asciiCloseSquareBracket = UInt8(ascii: "]")
private let asciiOpenCurlyBracket = UInt8(ascii: "{")
private let asciiCloseCurlyBracket = UInt8(ascii: "}")
private let asciiOpenAngleBracket = UInt8(ascii: "<")
private let asciiCloseAngleBracket = UInt8(ascii: ">")
private let asciiMinus = UInt8(ascii: "-")
private let asciiLowerA = UInt8(ascii: "a")
private let asciiUpperA = UInt8(ascii: "A")
private let asciiLowerB = UInt8(ascii: "b")
private let asciiLowerE = UInt8(ascii: "e")
private let asciiUpperE = UInt8(ascii: "E")
private let asciiLowerF = UInt8(ascii: "f")
private let asciiUpperF = UInt8(ascii: "F")
private let asciiUpperI = UInt8(ascii: "I")
private let asciiLowerL = UInt8(ascii: "l")
private let asciiLowerN = UInt8(ascii: "n")
private let asciiUpperN = UInt8(ascii: "N")
private let asciiLowerR = UInt8(ascii: "r")
private let asciiLowerS = UInt8(ascii: "s")
private let asciiLowerT = UInt8(ascii: "t")
private let asciiLowerU = UInt8(ascii: "u")
private let asciiLowerZ = UInt8(ascii: "z")
private let asciiUpperZ = UInt8(ascii: "Z")

/// Parses 4 ASCII hexadecimal digits starting at `bytes`.
///
/// Caller must guarantee at least 4 readable bytes starting at `bytes`.
private func parseFourHexDigits(_ bytes: UnsafeRawPointer) -> UInt32? {
    var result: UInt32 = 0
    for i in 0..<4 {
        let byte = bytes.load(fromByteOffset: i, as: UInt8.self)
        let digit: UInt32
        switch byte {
        case asciiZero...asciiNine:
            digit = UInt32(byte - asciiZero)
        case asciiUpperA...asciiUpperF:
            digit = UInt32(byte - asciiUpperA) + 10
        case asciiLowerA...asciiLowerF:
            digit = UInt32(byte - asciiLowerA) + 10
        default:
            return nil
        }
        result = (result << 4) | digit
    }
    return result
}

// Decode both the RFC 4648 section 4 Base 64 encoding and the RFC
// 4648 section 5 Base 64 variant.  The section 5 variant is also
// known as "base64url" or the "URL-safe alphabet".
// Note that both "-" and "+" decode to 62 and "/" and "_" both
// decode as 63.
// swift-format-ignore: NoBlockComments
let base64Values: [Int] = [
    /* 0x00 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0x10 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0x20 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, 62, -1, 62, -1, 63,
    /* 0x30 */ 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, -1, -1, -1, -1, -1, -1,
    /* 0x40 */ -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14,
    /* 0x50 */ 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, -1, -1, -1, -1, 63,
    /* 0x60 */ -1, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40,
    /* 0x70 */ 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, -1, -1, -1, -1, -1,
    /* 0x80 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0x90 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0xa0 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0xb0 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0xc0 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0xd0 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0xe0 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
    /* 0xf0 */ -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
]

/// Returns a `Data` value containing bytes equivalent to the given
/// Base64-encoded string, or nil if the conversion fails.
///
/// Notes on Google's implementation (Base64Unescape() in strutil.cc):
///  * Google's C++ implementation accepts arbitrary whitespace
///    mixed in with the base-64 characters
///  * Google's C++ implementation ignores missing '=' characters
///    but if present, there must be the exact correct number of them.
///  * The conformance test requires us to accept both standard RFC4648
///    Base 64 encoding and the "URL and Filename Safe Alphabet" variant.
///
private func parseBytes(
    source: UnsafeRawBufferPointer,
    index: inout UnsafeRawBufferPointer.Index,
    end: UnsafeRawBufferPointer.Index
) throws -> Data {
    let c = source[index]
    if c != asciiDoubleQuote {
        throw JSONDecodingError.malformedString
    }
    source.formIndex(after: &index)

    // Count the base-64 digits
    // Ignore most unrecognized characters in this first pass,
    // stop at the closing double quote.
    let digitsStart = index
    var rawChars = 0
    var sawSection4Characters = false
    var sawSection5Characters = false
    while index != end {
        var digit = source[index]
        if digit == asciiDoubleQuote {
            break
        }

        if digit == asciiBackslash {
            source.formIndex(after: &index)
            if index == end {
                throw JSONDecodingError.malformedString
            }
            let escaped = source[index]
            switch escaped {
            case asciiLowerU:
                // TODO: Parse hex escapes such as \u0041.  Note that
                // such escapes are going to be extremely rare, so
                // there's little point in optimizing for them.
                throw JSONDecodingError.malformedString
            case asciiForwardSlash:
                digit = escaped
            default:
                // Reject \b \f \n \r \t \" or \\ and all illegal escapes
                throw JSONDecodingError.malformedString
            }
        }

        if digit == asciiPlus || digit == asciiForwardSlash {
            sawSection4Characters = true
        } else if digit == asciiMinus || digit == asciiUnderscore {
            sawSection5Characters = true
        }
        let k = base64Values[Int(digit)]
        if k >= 0 {
            rawChars += 1
        }
        source.formIndex(after: &index)
    }

    // We reached the end without seeing the close quote
    if index == end {
        throw JSONDecodingError.malformedString
    }
    // Reject mixed encodings.
    if sawSection4Characters && sawSection5Characters {
        throw JSONDecodingError.malformedString
    }

    // Allocate a Data object of exactly the right size
    var value = Data(count: rawChars * 3 / 4)

    // Scan the digits again and populate the Data object.
    // In this pass, we check for (and fail) if there are
    // unexpected characters.  But we don't check for end-of-input,
    // because the loop above already verified that there was
    // a closing double quote.
    //
    // This pass must run even when the output is empty (zero or one
    // digits), both to reject invalid characters and padding and to
    // leave `index` on the closing double quote.  Every output byte
    // written below corresponds to digits counted in the first pass,
    // so the writes always stay within `body`.
    index = digitsStart
    try value.withUnsafeMutableBytes {
        (body: UnsafeMutableRawBufferPointer) in
        var out = 0
        var n = 0
        var chars = 0  // # chars in current group
        var padding = 0  // # padding '=' chars
        digits: while true {
            let digit = source[index]
            var k = base64Values[Int(digit)]
            if k < 0 {
                switch digit {
                case asciiDoubleQuote:
                    break digits
                case asciiBackslash:
                    source.formIndex(after: &index)
                    let escaped = source[index]
                    switch escaped {
                    case asciiForwardSlash:
                        k = base64Values[Int(escaped)]
                    default:
                        // Note: Invalid backslash escapes were caught
                        // above; we should never get here.
                        throw JSONDecodingError.malformedString
                    }
                case asciiSpace:
                    source.formIndex(after: &index)
                    continue digits
                case asciiEqualSign:  // Count padding
                    while true {
                        switch source[index] {
                        case asciiDoubleQuote:
                            break digits
                        case asciiSpace:
                            break
                        case asciiEqualSign:
                            padding += 1
                        default:  // Only '=' and whitespace permitted
                            throw JSONDecodingError.malformedString
                        }
                        source.formIndex(after: &index)
                    }
                default:
                    throw JSONDecodingError.malformedString
                }
            }
            n <<= 6
            n |= k
            chars += 1
            if chars == 4 {
                body[out] = UInt8(truncatingIfNeeded: n >> 16)
                body[out + 1] = UInt8(truncatingIfNeeded: n >> 8)
                body[out + 2] = UInt8(truncatingIfNeeded: n)
                out += 3
                chars = 0
                n = 0
            }
            source.formIndex(after: &index)
        }
        switch chars {
        case 3:
            body[out] = UInt8(truncatingIfNeeded: n >> 10)
            body[out + 1] = UInt8(truncatingIfNeeded: n >> 2)
            if padding == 1 || padding == 0 {
                return
            }
        case 2:
            body[out] = UInt8(truncatingIfNeeded: n >> 4)
            if padding == 2 || padding == 0 {
                return
            }
        case 0:
            if padding == 0 {
                return
            }
        default:
            break
        }
        throw JSONDecodingError.malformedString
    }
    source.formIndex(after: &index)
    return value
}

/// Validates and decodes RFC 8259 backslash escapes in `rawBytes` in a single pass.
///
/// Precondition: `rawBytes` has already been verified as valid UTF-8, and when
/// `out != nil`, `out` points to at least `rawBytes.count` writable bytes.
/// `rawBytes.count` always upper-bounds the decoded UTF-8 length because
/// unescaped bytes copy 1:1 and every valid JSON escape sequence is strictly
/// longer than its decoded UTF-8 representation:
/// - 2-byte escapes (`\"`, `\\`, `\/`, `\b`, `\f`, `\n`, `\r`, `\t`) -> 1 byte
/// - 6-byte BMP `\uXXXX` escapes -> 1 to 3 bytes
/// - 12-byte surrogate pair `\uXXXX\uYYYY` escapes -> 4 bytes
///
/// When `out == nil`, escapes are validated without writing output.
/// Returns the number of decoded UTF-8 bytes, or `nil` if any escape is malformed.
private func decodeEscapedUTF8(
    rawBytes: UnsafeRawBufferPointer,
    into out: UnsafeMutablePointer<UInt8>?
) -> Int? {
    guard let rawBase = rawBytes.baseAddress else {
        return 0
    }
    let count = rawBytes.count
    var i = 0
    var written = 0

    while i < count {
        // Scan a contiguous run of non-backslash bytes. Because `rawBytes` is
        // already valid UTF-8 and ASCII backslash (0x5C) never occurs as part
        // of a multi-byte UTF-8 sequence, each run is valid UTF-8 and copies
        // verbatim.
        let runStart = i
        while i < count && rawBase.load(fromByteOffset: i, as: UInt8.self) != asciiBackslash {
            i += 1
        }
        let runLength = i - runStart
        if runLength > 0 {
            if let out = out {
                UnsafeMutableRawPointer(out + written).copyMemory(
                    from: rawBase + runStart,
                    byteCount: runLength
                )
            }
            written += runLength
        }
        if i == count {
            break
        }

        // Consume '\' and inspect the escaped byte.
        i += 1
        guard i < count else {
            return nil  // Input ends with backslash
        }
        let escaped = rawBase.load(fromByteOffset: i, as: UInt8.self)
        i += 1

        if escaped == asciiLowerU {  // "\u"
            // Exactly 4 hex digits:
            guard count - i >= 4, let codePoint = parseFourHexDigits(rawBase + i) else {
                return nil
            }
            i += 4

            let scalar: UnicodeScalar
            if let directScalar = UnicodeScalar(codePoint) {
                scalar = directScalar
            } else if codePoint < 0xD800 || codePoint >= 0xE000 {
                // Not a valid Unicode scalar.
                return nil
            } else if codePoint >= 0xDC00 {
                // Low surrogate without a preceding high surrogate.
                return nil
            } else {
                // We have a high surrogate (in the range 0xD800..<0xDC00), so
                // verify that it is followed by \u and a low surrogate.
                guard count - i >= 6,
                    rawBase.load(fromByteOffset: i, as: UInt8.self) == asciiBackslash,
                    rawBase.load(fromByteOffset: i + 1, as: UInt8.self) == asciiLowerU,
                    let follower = parseFourHexDigits(rawBase + i + 2),
                    0xDC00 <= follower && follower < 0xE000
                else {
                    return nil
                }
                i += 6
                let high = codePoint - 0xD800
                let low = follower - 0xDC00
                let composed = 0x1_0000 + (high << 10) + low
                guard let composedScalar = UnicodeScalar(composed) else {
                    // Composed value is not a valid Unicode scalar.
                    return nil
                }
                scalar = composedScalar
            }

            if let out = out {
                Unicode.UTF8.encode(scalar) { byte in
                    (out + written).initialize(to: byte)
                    written += 1
                }
            } else {
                written += Unicode.UTF8.width(scalar)
            }
        } else {
            let decodedByte: UInt8
            switch escaped {
            case asciiLowerB:  // \b
                decodedByte = asciiBackspace
            case asciiLowerF:  // \f
                decodedByte = asciiFormFeed
            case asciiLowerN:  // \n
                decodedByte = asciiNewLine
            case asciiLowerR:  // \r
                decodedByte = asciiCarriageReturn
            case asciiLowerT:  // \t
                decodedByte = asciiTab
            case asciiDoubleQuote, asciiBackslash, asciiForwardSlash:  // " \ /
                decodedByte = escaped
            default:
                return nil  // Unrecognized escape
            }
            if let out = out {
                (out + written).initialize(to: decodedByte)
            }
            written += 1
        }
    }
    return written
}

///
/// The basic scanner support is entirely private
///
/// For performance, it works directly against UTF-8 bytes in memory.
internal struct JSONScanner {
    private let source: UnsafeRawBufferPointer
    private var index: UnsafeRawBufferPointer.Index
    private var numberParser = DoubleParser()
    internal let options: JSONDecodingOptions
    internal let extensions: any ExtensionMap
    internal var recursionBudget: Int

    /// True if the scanner has read all of the data from the source, with the
    /// exception of any trailing whitespace (which is consumed by reading this
    /// property).
    internal var complete: Bool {
        mutating get {
            skipWhitespace()
            return !hasMoreContent
        }
    }

    /// True if the scanner has not yet reached the end of the source.
    private var hasMoreContent: Bool {
        index != source.endIndex
    }

    /// The byte (UTF-8 code unit) at the scanner's current position.
    private var currentByte: UInt8 {
        source[index]
    }

    internal init(
        source: UnsafeRawBufferPointer,
        options: JSONDecodingOptions,
        extensions: (any ExtensionMap)?
    ) {
        self.source = source
        self.index = source.startIndex
        self.recursionBudget = options.messageDepthLimit
        self.options = options
        self.extensions = extensions ?? SimpleExtensionMap()
    }

    internal mutating func incrementRecursionDepth() throws {
        recursionBudget -= 1
        if recursionBudget < 0 {
            throw JSONDecodingError.messageDepthLimit
        }
    }

    internal mutating func decrementRecursionDepth() {
        recursionBudget += 1
        // This should never happen, if it does, something is probably corrupting memory, and
        // simply throwing doesn't make much sense.
        if recursionBudget > options.messageDepthLimit {
            fatalError("Somehow JSONDecoding unwound more objects than it started")
        }
    }

    /// Advances the scanner to the next position in the source.
    private mutating func advance() {
        source.formIndex(after: &index)
    }

    /// Skip whitespace.
    private mutating func skipWhitespace() {
        while hasMoreContent {
            let u = currentByte
            switch u {
            case asciiSpace, asciiTab, asciiNewLine, asciiCarriageReturn:
                advance()
            default:
                return
            }
        }
    }

    /// Returns (but does not consume) the next non-whitespace
    /// character.  This is used by google.protobuf.Value, for
    /// example, for custom JSON parsing.
    internal mutating func peekOneCharacter() throws -> Character {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        return Character(UnicodeScalar(UInt32(currentByte))!)
    }

    // Parse the leading UInt64 from the provided utf8 bytes.
    //
    // This is called in three different situations:
    //
    // * Unquoted number.
    //
    // * Simple quoted number.  If a number is quoted but has no
    //   backslashes, the caller can use this directly on the UTF8 by
    //   just verifying the quote marks.  This code returns `nil` if it
    //   sees a backslash, in which case the caller will need to handle ...
    //
    // * Complex quoted number.  In this case, the caller must parse the
    //   quoted value as a string, then convert the string to utf8 and
    //   use this to parse the result.  This is slow but fortunately
    //   rare.
    //
    // Accumulate integer digits directly. Only decimal and exponent forms,
    // or a significand that needs a negative exponent to fit, take the slow path.
    //
    // If it encounters a "\" backslash character, it returns a nil.  This
    // is used by callers that are parsing quoted numbers.  See nextSInt()
    // and nextUInt() below.
    private func parseBareUInt64(
        source: UnsafeRawBufferPointer,
        index: inout UnsafeRawBufferPointer.Index,
        end: UnsafeRawBufferPointer.Index,
        quoted: Bool = false
    ) throws -> UInt64? {
        if index == end {
            throw JSONDecodingError.truncated
        }
        let start = index
        let c = source[index]
        switch c {
        case asciiZero:  // 0
            source.formIndex(after: &index)
            if index != end {
                let after = source[index]
                switch after {
                case asciiZero...asciiNine:  // 0...9
                    // leading '0' forbidden unless it is the only digit
                    throw JSONDecodingError.leadingZero
                case asciiPeriod, asciiLowerE, asciiUpperE:  // . e
                    index = start
                    return try parseDecimalUInt64(source: source, index: &index, end: end, quoted: quoted)
                case asciiBackslash:
                    return nil
                default:
                    return 0
                }
            }
            return 0
        case asciiOne...asciiNine:  // 1...9
            var n = 0 as UInt64
            while index != end {
                let digit = source[index]
                switch digit {
                case asciiZero...asciiNine:  // 0...9
                    let val = UInt64(digit - asciiZero)
                    if n > UInt64.max / 10 || n * 10 > UInt64.max - val {
                        // A negative exponent may bring a quoted value back into range.
                        guard quoted else { throw JSONDecodingError.numberRange }
                        index = start
                        return try parseDecimalUInt64(source: source, index: &index, end: end, quoted: quoted)
                    }
                    source.formIndex(after: &index)
                    n = n * 10 + val
                case asciiPeriod, asciiLowerE, asciiUpperE:  // . e
                    index = start
                    return try parseDecimalUInt64(source: source, index: &index, end: end, quoted: quoted)
                case asciiBackslash:
                    return nil
                default:
                    return n
                }
            }
            return n
        case asciiBackslash:
            return nil
        default:
            throw JSONDecodingError.malformedNumber
        }
    }

    // Unquoted decimals use Double precision. For quoted integers, apply the
    // exponent to the original digits so rounding cannot hide a fraction.
    private func parseDecimalUInt64(
        source: UnsafeRawBufferPointer,
        index: inout UnsafeRawBufferPointer.Index,
        end: UnsafeRawBufferPointer.Index,
        quoted: Bool
    ) throws -> UInt64? {
        if !quoted {
            guard let d = try parseBareDouble(source: source, index: &index, end: end),
                let value = UInt64(exactly: d)
            else {
                throw JSONDecodingError.malformedNumber
            }
            return value
        }

        guard let number = try scanBareNumber(source: source, index: &index, end: end) else {
            return nil
        }
        var digits = number.prefix { $0 != asciiLowerE && $0 != asciiUpperE }
        let exponentIndex = digits.endIndex
        var scale = digits.firstIndex(of: asciiPeriod).map { digits.endIndex - $0 - 1 } ?? 0
        // Trim before accumulating so that 184467440737095516150e-1 fits.
        while let last = digits.last, last == asciiZero || last == asciiPeriod {
            if last == asciiZero { scale -= 1 }
            digits.removeLast()
        }
        if digits.isEmpty { return 0 }

        var value: UInt64 = 0
        for byte in digits where byte != asciiPeriod {
            let digit = UInt64(byte - asciiZero)
            guard value <= (UInt64.max - digit) / 10 else { throw JSONDecodingError.numberRange }
            value = value * 10 + digit
        }

        var exponent = 0
        if exponentIndex < number.endIndex {
            let suffix = number[(exponentIndex + 1)...]
            for byte in suffix where byte != asciiPlus && byte != asciiMinus {
                let digit = Int(byte - asciiZero)
                guard exponent <= (Int.max - digit) / 10 else { throw JSONDecodingError.numberRange }
                exponent = exponent * 10 + digit
            }
            if suffix.first == asciiMinus { exponent = -exponent }
        }
        // The last significant digit is nonzero, so a negative shift leaves a fraction.
        guard exponent >= scale else { throw JSONDecodingError.malformedNumber }
        while scale < exponent {
            guard value <= UInt64.max / 10 else { throw JSONDecodingError.numberRange }
            value *= 10
            scale += 1
        }
        return value
    }

    // Parse the leading Int64 from the provided utf8.
    //
    // This uses parseBareUInt64() to do the heavy lifting;
    // we just check for a leading minus and negate the result
    // as necessary.
    //
    // As with parseBareUInt64(), if it encounters a "\" backslash
    // character, it returns a nil.  This allows callers to use this to
    // do a "fast-path" decode of simple quoted numbers by parsing the
    // UTF8 directly, only falling back to a full String decode when
    // absolutely necessary.
    private func parseBareSInt64(
        source: UnsafeRawBufferPointer,
        index: inout UnsafeRawBufferPointer.Index,
        end: UnsafeRawBufferPointer.Index,
        quoted: Bool = false
    ) throws -> Int64? {
        if index == end {
            throw JSONDecodingError.truncated
        }
        let c = source[index]
        if c == asciiMinus {  // -
            source.formIndex(after: &index)
            if index == end {
                throw JSONDecodingError.truncated
            }
            // character after '-' must be digit
            let digit = source[index]
            if digit == asciiBackslash { return nil }
            if digit < asciiZero || digit > asciiNine {
                throw JSONDecodingError.malformedNumber
            }
            if let n = try parseBareUInt64(source: source, index: &index, end: end, quoted: quoted) {
                let limit: UInt64 = 0x8000_0000_0000_0000  // -Int64.min
                if n >= limit {
                    if n > limit {
                        // Too large negative number
                        throw JSONDecodingError.numberRange
                    } else {
                        return Int64.min  // Special case for Int64.min
                    }
                }
                return -Int64(bitPattern: n)
            } else {
                return nil
            }
        } else if let n = try parseBareUInt64(source: source, index: &index, end: end, quoted: quoted) {
            if n > UInt64(bitPattern: Int64.max) {
                throw JSONDecodingError.numberRange
            }
            return Int64(bitPattern: n)
        } else {
            return nil
        }
    }

    private func parseBareDouble(
        source: UnsafeRawBufferPointer,
        index: inout UnsafeRawBufferPointer.Index,
        end: UnsafeRawBufferPointer.Index
    ) throws -> Double? {
        guard let number = try scanBareNumber(source: source, index: &index, end: end) else {
            return nil
        }
        guard let value = numberParser.utf8ToDouble(bytes: number) else {
            throw JSONDecodingError.invalidUTF8
        }
        return value
    }

    // Validate the JSON number grammar before converting to Double or an
    // exact quoted integer. Return nil for escapes and special float values.
    private func scanBareNumber(
        source: UnsafeRawBufferPointer,
        index: inout UnsafeRawBufferPointer.Index,
        end: UnsafeRawBufferPointer.Index
    ) throws -> UnsafeRawBufferPointer? {
        // RFC 7159 defines the grammar for JSON numbers as:
        // number = [ minus ] int [ frac ] [ exp ]
        if index == end {
            throw JSONDecodingError.truncated
        }
        let start = index
        var c = source[index]
        if c == asciiBackslash {
            return nil
        }

        // Optional leading minus sign
        if c == asciiMinus {  // -
            source.formIndex(after: &index)
            if index == end {
                index = start
                throw JSONDecodingError.truncated
            }
            c = source[index]
            if c == asciiBackslash {
                return nil
            }
        } else if c == asciiUpperN {  // Maybe NaN?
            // Return nil, let the caller deal with it.
            return nil
        }

        if c == asciiUpperI {  // Maybe Infinity, Inf, -Infinity, or -Inf ?
            // Return nil, let the caller deal with it.
            return nil
        }

        // Integer part can be zero or a series of digits not starting with zero
        // int = zero / (digit1-9 *DIGIT)
        switch c {
        case asciiZero:
            // First digit can be zero only if not followed by a digit
            source.formIndex(after: &index)
            if index == end {
                // Keep a terminal zero positive, including a standalone -0.
                return UnsafeRawBufferPointer(rebasing: source[(index - 1)..<index])
            }
            c = source[index]
            if c == asciiBackslash {
                return nil
            }
            if c >= asciiZero && c <= asciiNine {
                throw JSONDecodingError.leadingZero
            }
        case asciiOne...asciiNine:
            while c >= asciiZero && c <= asciiNine {
                source.formIndex(after: &index)
                if index == end {
                    return UnsafeRawBufferPointer(rebasing: source[start..<index])
                }
                c = source[index]
                if c == asciiBackslash {
                    return nil
                }
            }
        default:
            // Integer part cannot be empty
            throw JSONDecodingError.malformedNumber
        }

        // frac = decimal-point 1*DIGIT
        if c == asciiPeriod {
            source.formIndex(after: &index)
            if index == end {
                // decimal point must have a following digit
                throw JSONDecodingError.truncated
            }
            c = source[index]
            switch c {
            case asciiZero...asciiNine:  // 0...9
                while c >= asciiZero && c <= asciiNine {
                    source.formIndex(after: &index)
                    if index == end {
                        return UnsafeRawBufferPointer(rebasing: source[start..<index])
                    }
                    c = source[index]
                    if c == asciiBackslash {
                        return nil
                    }
                }
            case asciiBackslash:
                return nil
            default:
                // decimal point must be followed by at least one digit
                throw JSONDecodingError.malformedNumber
            }
        }

        // exp = e [ minus / plus ] 1*DIGIT
        if c == asciiLowerE || c == asciiUpperE {
            source.formIndex(after: &index)
            if index == end {
                // "e" must be followed by +,-, or digit
                throw JSONDecodingError.truncated
            }
            c = source[index]
            if c == asciiBackslash {
                return nil
            }
            if c == asciiPlus || c == asciiMinus {  // + -
                source.formIndex(after: &index)
                if index == end {
                    // must be at least one digit in exponent
                    throw JSONDecodingError.truncated
                }
                c = source[index]
                if c == asciiBackslash {
                    return nil
                }
            }
            switch c {
            case asciiZero...asciiNine:
                while c >= asciiZero && c <= asciiNine {
                    source.formIndex(after: &index)
                    if index == end {
                        return UnsafeRawBufferPointer(rebasing: source[start..<index])
                    }
                    c = source[index]
                    if c == asciiBackslash {
                        return nil
                    }
                }
            default:
                // must be at least one digit in exponent
                throw JSONDecodingError.malformedNumber
            }
        }
        return UnsafeRawBufferPointer(rebasing: source[start..<index])
    }

    /// Scans a quoted JSON string starting at the opening `"`, advancing past
    /// the closing `"`. Returns the raw byte slice inside the quotes and
    /// whether any backslash escape was seen, or `nil` if the string is
    /// unterminated or contains an unescaped control character.
    ///
    /// Assumes the leading quote has been verified (but not consumed).
    @inline(__always)
    private mutating func scanQuotedStringSlice() -> (UnsafeRawBufferPointer, Bool)? {
        // Caller has already asserted that currentByte == quote here
        var sawBackslash = false
        advance()
        let start = index
        while hasMoreContent {
            switch currentByte {
            case asciiDoubleQuote:  // "
                let slice = UnsafeRawBufferPointer(rebasing: source[start..<index])
                advance()
                return (slice, sawBackslash)
            case asciiBackslash:  // \
                advance()
                guard hasMoreContent else {
                    return nil  // Unterminated escape
                }
                sawBackslash = true
            case 0..<asciiSpace:
                // Unescaped control characters (U+0000...U+001F) are not
                // allowed inside a JSON string; they must be escaped.
                return nil
            default:
                break
            }
            advance()
        }
        return nil  // Unterminated quoted string
    }

    /// Returns a fully-parsed string with all backslash escapes
    /// correctly processed, or nil if next token is not a string.
    ///
    /// Assumes the leading quote has been verified (but not consumed)
    private mutating func parseOptionalQuotedString() -> String? {
        guard let (slice, sawBackslash) = scanQuotedStringSlice() else {
            return nil
        }
        if !sawBackslash {
            guard let base = slice.baseAddress else {
                return String()
            }
            return utf8ToString(bytes: base, count: slice.count)
        }
        guard isValidUTF8(bytes: slice) else {
            return nil
        }
        if #available(macOS 11.0, iOS 14.0, watchOS 7.0, tvOS 14.0, *) {
            var ok = false
            let str = String(unsafeUninitializedCapacity: slice.count) { buf in
                guard let base = buf.baseAddress,
                    let written = decodeEscapedUTF8(rawBytes: slice, into: base)
                else {
                    return 0
                }
                ok = true
                return written
            }
            return ok ? str : nil
        } else {
            let buf = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: slice.count)
            defer { buf.deallocate() }
            guard let base = buf.baseAddress,
                let written = decodeEscapedUTF8(rawBytes: slice, into: base)
            else {
                return nil
            }
            return String(
                decoding: UnsafeBufferPointer(start: base, count: written),
                as: Unicode.UTF8.self
            )
        }
    }

    /// Parse an unsigned integer, whether or not its quoted.
    /// This also handles cases such as quoted numbers that have
    /// backslash escapes in them.
    ///
    /// Quoted values preserve all integer digits. Unquoted decimal and
    /// exponent forms are decoded with Double precision.
    internal mutating func nextUInt() throws -> UInt64 {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let c = currentByte
        if c == asciiDoubleQuote {
            let start = index
            advance()
            if let u = try parseBareUInt64(
                source: source,
                index: &index,
                end: source.endIndex,
                quoted: true
            ) {
                guard hasMoreContent else {
                    throw JSONDecodingError.truncated
                }
                if currentByte != asciiDoubleQuote {
                    throw JSONDecodingError.malformedNumber
                }
                advance()
                return u
            } else {
                // Couldn't parse because it had a "\" in the string,
                // so parse out the quoted string and then reparse
                // the result to get a UInt.
                index = start
                let s = try nextQuotedString()
                let raw = s.data(using: String.Encoding.utf8)!
                let n = try raw.withUnsafeBytes {
                    (body: UnsafeRawBufferPointer) -> UInt64? in
                    if body.count > 0 {
                        var index = body.startIndex
                        let end = body.endIndex
                        if let u = try parseBareUInt64(
                            source: body,
                            index: &index,
                            end: end,
                            quoted: true
                        ) {
                            if index == end {
                                return u
                            }
                        }
                    }
                    return nil
                }
                if let n = n {
                    return n
                }
            }
        } else if let u = try parseBareUInt64(
            source: source,
            index: &index,
            end: source.endIndex
        ) {
            return u
        }
        throw JSONDecodingError.malformedNumber
    }

    /// Parse a signed integer, quoted or not, including handling
    /// backslash escapes for quoted values.
    ///
    /// Quoted values preserve all integer digits. Unquoted decimal and
    /// exponent forms are decoded with Double precision.
    internal mutating func nextSInt() throws -> Int64 {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let c = currentByte
        if c == asciiDoubleQuote {
            let start = index
            advance()
            if let s = try parseBareSInt64(
                source: source,
                index: &index,
                end: source.endIndex,
                quoted: true
            ) {
                guard hasMoreContent else {
                    throw JSONDecodingError.truncated
                }
                if currentByte != asciiDoubleQuote {
                    throw JSONDecodingError.malformedNumber
                }
                advance()
                return s
            } else {
                // Couldn't parse because it had a "\" in the string,
                // so parse out the quoted string and then reparse
                // the result as an SInt.
                index = start
                let s = try nextQuotedString()
                let raw = s.data(using: String.Encoding.utf8)!
                let n = try raw.withUnsafeBytes {
                    (body: UnsafeRawBufferPointer) -> Int64? in
                    if body.count > 0 {
                        var index = body.startIndex
                        let end = body.endIndex
                        if let s = try parseBareSInt64(
                            source: body,
                            index: &index,
                            end: end,
                            quoted: true
                        ) {
                            if index == end {
                                return s
                            }
                        }
                    }
                    return nil
                }
                if let n = n {
                    return n
                }
            }
        } else if let s = try parseBareSInt64(
            source: source,
            index: &index,
            end: source.endIndex
        ) {
            return s
        }
        throw JSONDecodingError.malformedNumber
    }

    /// Parse the next Float value, regardless of whether it
    /// is quoted, including handling backslash escapes for
    /// quoted strings.
    internal mutating func nextFloat() throws -> Float {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let c = currentByte
        if c == asciiDoubleQuote {  // "
            let start = index
            advance()
            if let d = try parseBareDouble(
                source: source,
                index: &index,
                end: source.endIndex
            ) {
                guard hasMoreContent else {
                    throw JSONDecodingError.truncated
                }
                if currentByte != asciiDoubleQuote {
                    throw JSONDecodingError.malformedNumber
                }
                advance()
                // A value that parses as a finite Double can still be out of
                // range for Float (for example "1e39"), in which case the
                // conversion yields an infinity. Reject it, matching the
                // unquoted path below.
                let f = Float(d)
                if f.isFinite {
                    return f
                }
                throw JSONDecodingError.malformedNumber
            } else {
                // Slow Path: parseBareDouble returned nil: It might be
                // a valid float, but had something that
                // parseBareDouble cannot directly handle.  So we reset,
                // try a full string parse, then examine the result:
                index = start
                let s = try nextQuotedString()
                switch s {
                case "NaN": return Float.nan
                case "Inf": return Float.infinity
                case "-Inf": return -Float.infinity
                case "Infinity": return Float.infinity
                case "-Infinity": return -Float.infinity
                default:
                    let raw = s.data(using: String.Encoding.utf8)!
                    let n = try raw.withUnsafeBytes {
                        (body: UnsafeRawBufferPointer) -> Float? in
                        if body.count > 0 {
                            var index = body.startIndex
                            let end = body.endIndex
                            if let d = try parseBareDouble(
                                source: body,
                                index: &index,
                                end: end
                            ) {
                                let f = Float(d)
                                if index == end && f.isFinite {
                                    return f
                                }
                            }
                        }
                        return nil
                    }
                    if let n = n {
                        return n
                    }
                }
            }
        } else {
            if let d = try parseBareDouble(
                source: source,
                index: &index,
                end: source.endIndex
            ) {
                let f = Float(d)
                if f.isFinite {
                    return f
                }
            }
        }
        throw JSONDecodingError.malformedNumber
    }

    /// Parse the next Double value, regardless of whether it
    /// is quoted, including handling backslash escapes for
    /// quoted strings.
    internal mutating func nextDouble() throws -> Double {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let c = currentByte
        if c == asciiDoubleQuote {  // "
            let start = index
            advance()
            if let d = try parseBareDouble(
                source: source,
                index: &index,
                end: source.endIndex
            ) {
                guard hasMoreContent else {
                    throw JSONDecodingError.truncated
                }
                if currentByte != asciiDoubleQuote {
                    throw JSONDecodingError.malformedNumber
                }
                advance()
                return d
            } else {
                // Slow Path: parseBareDouble returned nil: It might be
                // a valid float, but had something that
                // parseBareDouble cannot directly handle.  So we reset,
                // try a full string parse, then examine the result:
                index = start
                let s = try nextQuotedString()
                switch s {
                case "NaN": return Double.nan
                case "Inf": return Double.infinity
                case "-Inf": return -Double.infinity
                case "Infinity": return Double.infinity
                case "-Infinity": return -Double.infinity
                default:
                    let raw = s.data(using: String.Encoding.utf8)!
                    let n = try raw.withUnsafeBytes {
                        (body: UnsafeRawBufferPointer) -> Double? in
                        if body.count > 0 {
                            var index = body.startIndex
                            let end = body.endIndex
                            if let d = try parseBareDouble(
                                source: body,
                                index: &index,
                                end: end
                            ) {
                                if index == end {
                                    return d
                                }
                            }
                        }
                        return nil
                    }
                    if let n = n {
                        return n
                    }
                }
            }
        } else {
            if let d = try parseBareDouble(
                source: source,
                index: &index,
                end: source.endIndex
            ) {
                return d
            }
        }
        throw JSONDecodingError.malformedNumber
    }

    /// Return the contents of the following quoted string,
    /// or throw an error if the next token is not a string.
    internal mutating func nextQuotedString() throws -> String {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let c = currentByte
        if c != asciiDoubleQuote {
            throw JSONDecodingError.malformedString
        }
        if let s = parseOptionalQuotedString() {
            return s
        } else {
            throw JSONDecodingError.malformedString
        }
    }

    /// Return the contents of the following quoted string,
    /// or nil if the next token is not a string.
    /// This will only throw an error if the next token starts
    /// out as a string but is malformed in some way.
    internal mutating func nextOptionalQuotedString() throws -> String? {
        skipWhitespace()
        guard hasMoreContent else {
            return nil
        }
        let c = currentByte
        if c != asciiDoubleQuote {
            return nil
        }
        return try nextQuotedString()
    }

    /// Return a Data with the decoded contents of the
    /// following base-64 string.
    ///
    /// Notes on Google's implementation:
    ///  * Google's C++ implementation accepts arbitrary whitespace
    ///    mixed in with the base-64 characters
    ///  * Google's C++ implementation ignores missing '=' characters
    ///    but if present, there must be the exact correct number of them.
    ///  * Google's C++ implementation accepts both "regular" and
    ///    "web-safe" base-64 variants (it seems to prefer the
    ///    web-safe version as defined in RFC 4648
    internal mutating func nextBytesValue() throws -> Data {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        return try parseBytes(source: source, index: &index, end: source.endIndex)
    }

    /// Private function to help parse keywords.
    private mutating func skipOptionalKeyword(bytes: [UInt8]) -> Bool {
        let start = index
        for b in bytes {
            guard hasMoreContent else {
                index = start
                return false
            }
            let c = currentByte
            if c != b {
                index = start
                return false
            }
            advance()
        }
        if hasMoreContent {
            let c = currentByte
            if (c >= asciiUpperA && c <= asciiUpperZ) || (c >= asciiLowerA && c <= asciiLowerZ) {
                index = start
                return false
            }
        }
        return true
    }

    /// If the next token is the identifier "null", consume it and return true.
    internal mutating func skipOptionalNull() -> Bool {
        skipWhitespace()
        if hasMoreContent && currentByte == asciiLowerN {
            return skipOptionalKeyword(bytes: [
                asciiLowerN, asciiLowerU, asciiLowerL, asciiLowerL,
            ])
        }
        return false
    }

    /// Return the following Bool "true" or "false", including
    /// full processing of quoted boolean values.  (Used in map
    /// keys, for instance.)
    internal mutating func nextBool() throws -> Bool {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let c = currentByte
        switch c {
        case asciiLowerF:  // f
            if skipOptionalKeyword(bytes: [
                asciiLowerF, asciiLowerA, asciiLowerL, asciiLowerS, asciiLowerE,
            ]) {
                return false
            }
        case asciiLowerT:  // t
            if skipOptionalKeyword(bytes: [
                asciiLowerT, asciiLowerR, asciiLowerU, asciiLowerE,
            ]) {
                return true
            }
        default:
            break
        }
        throw JSONDecodingError.malformedBool
    }

    /// Return the following Bool "true" or "false", including
    /// full processing of quoted boolean values.  (Used in map
    /// keys, for instance.)
    internal mutating func nextQuotedBool() throws -> Bool {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        if currentByte != asciiDoubleQuote {
            throw JSONDecodingError.unquotedMapKey
        }
        if let s = parseOptionalQuotedString() {
            switch s {
            case "false": return false
            case "true": return true
            default: break
            }
        }
        throw JSONDecodingError.malformedBool
    }

    /// Returns pointer/count spanning the UTF8 bytes of the next regular
    /// key or nil if the key contains a backslash (and therefore requires
    /// the full string-parsing logic to properly parse).
    private mutating func nextOptionalKey() throws -> UnsafeRawBufferPointer? {
        skipWhitespace()
        let stringStart = index
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        if currentByte != asciiDoubleQuote {
            return nil
        }
        advance()
        let nameStart = index
        while hasMoreContent && currentByte != asciiDoubleQuote {
            if currentByte == asciiBackslash || currentByte < asciiSpace {
                // Backslash escapes go through the slow path; unescaped control
                // characters are invalid there and get rejected uniformly.
                index = stringStart  // Reset to open quote
                return nil
            }
            advance()
        }
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let buff = UnsafeRawBufferPointer(
            start: source.baseAddress! + nameStart,
            count: index - nameStart
        )
        advance()
        return buff
    }

    /// Parse a field name, look it up in the provided field name map,
    /// and return the corresponding field number.
    ///
    /// Throws if field name cannot be parsed.
    /// If it encounters an unknown field name, it throws
    /// unless `options.ignoreUnknownFields` is set, in which case
    /// it silently skips it.
    internal mutating func nextFieldNumber(
        names: _NameMap,
        messageType: any Message.Type
    ) throws -> Int? {
        while true {
            var fieldName: String
            if let key = try nextOptionalKey() {
                // Fast path:  We parsed it as UTF8 bytes...
                try skipRequiredCharacter(asciiColon)  // :
                if let fieldNumber = names.number(forJSONName: key) {
                    return fieldNumber
                }
                if let s = utf8ToString(bytes: key.baseAddress!, count: key.count) {
                    fieldName = s
                } else {
                    throw JSONDecodingError.invalidUTF8
                }
            } else {
                // Slow path:  We parsed a String; lookups from String are slower.
                fieldName = try nextQuotedString()
                try skipRequiredCharacter(asciiColon)  // :
                if let fieldNumber = names.number(forJSONName: fieldName) {
                    return fieldNumber
                }
            }
            if let first = fieldName.utf8.first, first == UInt8(ascii: "["),
                let last = fieldName.utf8.last, last == UInt8(ascii: "]")
            {
                fieldName.removeFirst()
                fieldName.removeLast()
                if let fieldNumber = extensions.fieldNumberForProto(messageType: messageType, protoFieldName: fieldName)
                {
                    return fieldNumber
                }
            }
            if !options.ignoreUnknownFields {
                throw JSONDecodingError.unknownField(fieldName)
            }
            // Unknown field, skip it and try to parse the next field name
            try skipValue()
            if skipOptionalObjectEnd() {
                return nil
            }
            try skipRequiredComma()
        }
    }

    /// Parse the next token as a string or numeric enum value.  Throws
    /// unrecognizedEnumValue if the string/number can't initialize the
    /// enum.  Will throw other errors if the JSON is malformed.
    internal mutating func nextEnumValue<E: Enum>() throws -> E? {
        func throwOrIgnore() throws -> E? {
            if options.ignoreUnknownFields {
                return nil
            } else {
                throw JSONDecodingError.unrecognizedEnumValue
            }
        }
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        if currentByte == asciiDoubleQuote {
            if let name = try nextOptionalKey() {
                if let e = E(forJSONName: name) {
                    return e
                } else {
                    guard isValidUTF8(bytes: name) else {
                        throw JSONDecodingError.malformedString
                    }
                    return try throwOrIgnore()
                }
            }
            let name = try nextQuotedString()
            if let e = E(forJSONName: name) {
                return e
            } else {
                return try throwOrIgnore()
            }
        } else {
            let n = try nextSInt()
            // Enum values are int32 on the wire; reject anything outside
            // that range like the text format decoder does.
            guard n >= Int64(Int32.min) && n <= Int64(Int32.max) else {
                throw JSONDecodingError.numberRange
            }
            if let e = E(rawValue: Int(n)) {
                return e
            } else {
                return try throwOrIgnore()
            }
        }
    }

    /// Helper for skipping a single-character token.
    private mutating func skipRequiredCharacter(_ required: UInt8) throws {
        skipWhitespace()
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        let next = currentByte
        if next == required {
            advance()
            return
        }
        throw JSONDecodingError.failure
    }

    /// Skip "{", throw if that's not the next character.
    internal mutating func skipRequiredObjectStart() throws {
        try skipRequiredCharacter(asciiOpenCurlyBracket)  // {
        try incrementRecursionDepth()
    }

    /// Skip ",", throw if that's not the next character.
    internal mutating func skipRequiredComma() throws {
        try skipRequiredCharacter(asciiComma)
    }

    /// Skip ":", throw if that's not the next character.
    internal mutating func skipRequiredColon() throws {
        try skipRequiredCharacter(asciiColon)
    }

    /// Skip "[", throw if that's not the next character.
    internal mutating func skipRequiredArrayStart() throws {
        try skipRequiredCharacter(asciiOpenSquareBracket)  // [
    }

    /// Helper for skipping optional single-character tokens.
    private mutating func skipOptionalCharacter(_ c: UInt8) -> Bool {
        skipWhitespace()
        if hasMoreContent && currentByte == c {
            advance()
            return true
        }
        return false
    }

    /// If the next non-whitespace character is "[", skip it
    /// and return true.  Otherwise, return false.
    internal mutating func skipOptionalArrayStart() -> Bool {
        skipOptionalCharacter(asciiOpenSquareBracket)
    }

    /// If the next non-whitespace character is "]", skip it
    /// and return true.  Otherwise, return false.
    internal mutating func skipOptionalArrayEnd() -> Bool {
        skipOptionalCharacter(asciiCloseSquareBracket)  // ]// ]
    }

    /// If the next non-whitespace character is "}", skip it
    /// and return true.  Otherwise, return false.
    internal mutating func skipOptionalObjectEnd() -> Bool {
        let result = skipOptionalCharacter(asciiCloseCurlyBracket)  // }
        if result {
            decrementRecursionDepth()
        }
        return result
    }

    /// Return the next complete JSON structure as a string.
    /// For example, this might return "true", or "123.456",
    /// or "{\"foo\": 7, \"bar\": [8, 9]}"
    ///
    /// Used by Any to get the upcoming JSON value as a string.
    /// Note: The value might be an object or array.
    internal mutating func skip() throws -> String {
        skipWhitespace()
        let start = index
        try skipValue()
        if let s = utf8ToString(bytes: source, start: start, end: index) {
            return s
        } else {
            throw JSONDecodingError.invalidUTF8
        }
    }

    /// Advance index past the next value.  This is used
    /// by skip() and by unknown field handling.
    /// Note: This handles objects {...} recursively but arrays [...] non-recursively
    /// This avoids us requiring excessive stack space for deeply nested
    /// arrays (which are not included in the recursion budget check).
    private mutating func skipValue() throws {
        skipWhitespace()
        var totalArrayDepth = 0
        while true {
            var arrayDepth = 0
            while skipOptionalArrayStart() {
                arrayDepth += 1
            }
            guard hasMoreContent else {
                throw JSONDecodingError.truncated
            }
            switch currentByte {
            case asciiDoubleQuote:  // " begins a string
                try skipString()
            case asciiOpenCurlyBracket:  // { begins an object
                try skipObject()
            case asciiCloseSquareBracket:  // ] ends an empty array
                if arrayDepth == 0 {
                    throw JSONDecodingError.failure
                }
                // We also close out [[]] or [[[]]] here
                while arrayDepth > 0 && skipOptionalArrayEnd() {
                    arrayDepth -= 1
                }
            case asciiLowerN:  // n must be null
                if !skipOptionalKeyword(bytes: [
                    asciiLowerN, asciiLowerU, asciiLowerL, asciiLowerL,
                ]) {
                    throw JSONDecodingError.truncated
                }
            case asciiLowerF:  // f must be false
                if !skipOptionalKeyword(bytes: [
                    asciiLowerF, asciiLowerA, asciiLowerL, asciiLowerS, asciiLowerE,
                ]) {
                    throw JSONDecodingError.truncated
                }
            case asciiLowerT:  // t must be true
                if !skipOptionalKeyword(bytes: [
                    asciiLowerT, asciiLowerR, asciiLowerU, asciiLowerE,
                ]) {
                    throw JSONDecodingError.truncated
                }
            default:  // everything else is a number token
                _ = try nextDouble()
            }
            totalArrayDepth += arrayDepth
            while totalArrayDepth > 0 && skipOptionalArrayEnd() {
                totalArrayDepth -= 1
            }
            if totalArrayDepth > 0 {
                try skipRequiredComma()
            } else {
                return
            }
        }
    }

    /// Advance the index past the next complete {...} construct.
    private mutating func skipObject() throws {
        try skipRequiredObjectStart()
        if skipOptionalObjectEnd() {
            return
        }
        while true {
            skipWhitespace()
            try skipString()
            try skipRequiredColon()
            try skipValue()
            if skipOptionalObjectEnd() {
                return
            }
            try skipRequiredComma()
        }
    }

    /// Advance the index past the next complete quoted string, validating
    /// UTF-8, control characters, and backslash escape sequences without
    /// allocating a `String`.
    private mutating func skipString() throws {
        guard hasMoreContent else {
            throw JSONDecodingError.truncated
        }
        guard currentByte == asciiDoubleQuote,
            let (slice, sawBackslash) = scanQuotedStringSlice(),
            isValidUTF8(bytes: slice)
        else {
            throw JSONDecodingError.malformedString
        }
        if sawBackslash && decodeEscapedUTF8(rawBytes: slice, into: nil) == nil {
            throw JSONDecodingError.malformedString
        }
    }
}
