// Sources/SwiftProtobuf/Google_Protobuf_Timestamp+Extensions.swift - Timestamp extensions
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Extend the generated Timestamp message with customized JSON coding,
/// arithmetic operations, and convenience methods.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

private let minTimestampSeconds: Int64 = -62_135_596_800  // 0001-01-01T00:00:00Z
private let maxTimestampSeconds: Int64 = 253_402_300_799  // 9999-12-31T23:59:59Z
// From timestamp.proto:
//     Non-negative fractions of a second at nanosecond resolution. Negative
//     second values with fractions must still have non-negative nanos values
//     that count forward in time. Must be from 0 to 999,999,999
//     inclusive.
private let minTimestampNanos: Int32 = 0
private let maxTimestampNanos: Int32 = 999_999_999

// TODO: Add convenience methods to interoperate with standard
// date/time classes:  an initializer that accepts Unix timestamp as
// Int or Double, an easy way to convert to/from Foundation's
// NSDateTime (on Apple platforms only?), others?

// Parse an RFC3339 timestamp into a pair of seconds-since-1970 and nanos.
private func parseTimestamp(s: String) throws -> (Int64, Int32) {
    // Convert to an array of integer character values
    let value = s.utf8.map { Int($0) }
    if value.count < 20 {
        throw JSONDecodingError.malformedTimestamp
    }
    // Since the format is fixed-layout, we can just decode
    // directly as follows.
    let zero = Int(48)
    let nine = Int(57)
    let dash = Int(45)
    let colon = Int(58)
    let plus = Int(43)
    let letterT = Int(84)
    let letterZ = Int(90)
    let period = Int(46)

    func fromAscii2(_ digit0: Int, _ digit1: Int) throws -> Int {
        if digit0 < zero || digit0 > nine || digit1 < zero || digit1 > nine {
            throw JSONDecodingError.malformedTimestamp
        }
        return digit0 * 10 + digit1 - 528
    }

    func fromAscii4(
        _ digit0: Int,
        _ digit1: Int,
        _ digit2: Int,
        _ digit3: Int
    ) throws -> Int {
        if digit0 < zero || digit0 > nine
            || digit1 < zero || digit1 > nine
            || digit2 < zero || digit2 > nine
            || digit3 < zero || digit3 > nine
        {
            throw JSONDecodingError.malformedTimestamp
        }
        return digit0 * 1000 + digit1 * 100 + digit2 * 10 + digit3 - 53328
    }

    // Year: 4 digits followed by '-'
    let year = try fromAscii4(value[0], value[1], value[2], value[3])
    if value[4] != dash || year < Int(1) || year > Int(9999) {
        throw JSONDecodingError.malformedTimestamp
    }

    // Month: 2 digits followed by '-'
    let month = try fromAscii2(value[5], value[6])
    if value[7] != dash || month < Int(1) || month > Int(12) {
        throw JSONDecodingError.malformedTimestamp
    }

    let isleap = (year % 400 == 0) || ((year % 100 != 0) && (year % 4 == 0))

    // Day: 2 digits followed by 'T'
    let mday = try fromAscii2(value[8], value[9])
    let mdayMax: [Int] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    let maxDays = (month == 2 && isleap) ? 29 : mdayMax[month - 1]
    if value[10] != letterT || mday < Int(1) || mday > maxDays {
        throw JSONDecodingError.malformedTimestamp
    }

    // Hour: 2 digits followed by ':'
    let hour = try fromAscii2(value[11], value[12])
    if value[13] != colon || hour > Int(23) {
        throw JSONDecodingError.malformedTimestamp
    }

    // Minute: 2 digits followed by ':'
    let minute = try fromAscii2(value[14], value[15])
    if value[16] != colon || minute > Int(59) {
        throw JSONDecodingError.malformedTimestamp
    }

    // Second: 2 digits (following char is checked below)
    let second = try fromAscii2(value[17], value[18])
    if second > Int(59) {
        throw JSONDecodingError.malformedTimestamp
    }

    // timegm() is almost entirely useless.  It's nonexistent on
    // some platforms, broken on others.  Everything else I've tried
    // is even worse.  Hence the code below.
    // (If you have a better way to do this, try it and see if it
    // passes the test suite on both Linux and OS X.)

    // Day of year
    let mdayStart: [Int] = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
    var yday = Int64(mdayStart[month - 1])
    if isleap && (month > 2) {
        yday += 1
    }
    yday += Int64(mday - 1)

    // Days since start of epoch (including leap days)
    var daysSinceEpoch = yday
    daysSinceEpoch += Int64(365 * year) - Int64(719527)
    daysSinceEpoch += Int64((year - 1) / 4)
    daysSinceEpoch -= Int64((year - 1) / 100)
    daysSinceEpoch += Int64((year - 1) / 400)

    // Second within day
    var daySec = Int64(hour)
    daySec *= 60
    daySec += Int64(minute)
    daySec *= 60
    daySec += Int64(second)

    // Seconds since start of epoch
    let t = daysSinceEpoch * Int64(86400) + daySec

    // After seconds, comes various optional bits
    var pos = 19

    var nanos: Int32 = 0
    if value[pos] == period {  // "." begins fractional seconds
        pos += 1
        var digitValue = 100_000_000
        var fractionalDigits = 0
        while pos < value.count && value[pos] >= zero && value[pos] <= nine {
            fractionalDigits += 1
            // Protobuf encodes sub-second time as nanoseconds, so the fraction
            // is limited to 9 digits. Reject as soon as a tenth digit appears
            // so we fail fast, and so the Int32 accumulation below cannot
            // overflow on pathological input.
            if fractionalDigits > 9 {
                throw JSONDecodingError.malformedTimestamp
            }
            nanos += Int32(digitValue * (value[pos] - zero))
            digitValue /= 10
            pos += 1
        }
        // Protobuf JSON also requires at least one digit after the decimal
        // point. The reference parser rejects an empty fraction.
        if fractionalDigits < 1 {
            throw JSONDecodingError.malformedTimestamp
        }
    }

    var seconds: Int64 = 0
    // "Z" or "+" or "-" starts Timezone offset
    if pos >= value.count {
        throw JSONDecodingError.malformedTimestamp
    } else if value[pos] == plus || value[pos] == dash {
        if pos + 6 > value.count {
            throw JSONDecodingError.malformedTimestamp
        }
        let hourOffset = try fromAscii2(value[pos + 1], value[pos + 2])
        let minuteOffset = try fromAscii2(value[pos + 4], value[pos + 5])
        // RFC 3339 time-numoffset: hours 00-23, minutes 00-59.
        if hourOffset > Int(23) || minuteOffset > Int(59) || value[pos + 3] != colon {
            throw JSONDecodingError.malformedTimestamp
        }
        var adjusted: Int64 = t
        if value[pos] == plus {
            adjusted -= Int64(hourOffset) * Int64(3600)
            adjusted -= Int64(minuteOffset) * Int64(60)
        } else {
            adjusted += Int64(hourOffset) * Int64(3600)
            adjusted += Int64(minuteOffset) * Int64(60)
        }
        seconds = adjusted
        pos += 6
    } else if value[pos] == letterZ {  // "Z" indicator for UTC
        seconds = t
        pos += 1
    } else {
        throw JSONDecodingError.malformedTimestamp
    }
    if pos != value.count {
        throw JSONDecodingError.malformedTimestamp
    }
    guard seconds >= minTimestampSeconds && seconds <= maxTimestampSeconds else {
        throw JSONDecodingError.malformedTimestamp
    }
    return (seconds, nanos)
}

private func formatTimestamp(seconds: Int64, nanos: Int32) -> String? {
    guard
        (seconds >= minTimestampSeconds && seconds <= maxTimestampSeconds)
            && (nanos >= minTimestampNanos && nanos <= maxTimestampNanos)
    else {
        return nil
    }

    let (hh, mm, ss) = timeOfDayFromSecondsSince1970(seconds: seconds)
    let (YY, MM, DD) = gregorianDateFromSecondsSince1970(seconds: seconds)

    let dateString = "\(fourDigit(YY))-\(twoDigit(MM))-\(twoDigit(DD))"
    let timeString = "\(twoDigit(hh)):\(twoDigit(mm)):\(twoDigit(ss))"
    let nanosString = nanosToString(nanos: nanos)  // Includes leading '.' if needed

    return "\(dateString)T\(timeString)\(nanosString)Z"
}

extension Google_Protobuf_Timestamp {
    /// Creates a new ``Google_Protobuf_Timestamp`` equal to the given number of
    /// seconds and nanoseconds.
    ///
    /// - Parameter seconds: The number of seconds.
    /// - Parameter nanos: The number of nanoseconds.
    public init(seconds: Int64 = 0, nanos: Int32 = 0) {
        self.init()
        self.seconds = seconds
        self.nanos = nanos
    }
}

extension Google_Protobuf_Timestamp: _CustomJSONCodable {
    mutating func decodeJSON(from decoder: inout JSONDecoder) throws {
        let s = try decoder.scanner.nextQuotedString()
        (seconds, nanos) = try parseTimestamp(s: s)
    }

    func encodedJSONString(options: JSONEncodingOptions) throws -> String {
        if let formatted = formatTimestamp(seconds: seconds, nanos: nanos) {
            return "\"\(formatted)\""
        } else {
            throw JSONEncodingError.timestampRange
        }
    }
}

extension Google_Protobuf_Timestamp {
    #if !REMOVE_DEPRECATED_APIS
    /// Creates a new ``Google_Protobuf_Timestamp`` initialized relative to 00:00:00
    /// UTC on 1 January 1970 by a given number of seconds.
    ///
    /// - Parameter timeIntervalSince1970: The `TimeInterval`, interpreted as
    ///   seconds relative to 00:00:00 UTC on 1 January 1970.
    @available(*, deprecated, renamed: "init(roundingTimeIntervalSince1970:rule:)")
    public init(timeIntervalSince1970: TimeInterval) {
        self.init(roundingTimeIntervalSince1970: timeIntervalSince1970, rule: .toNearestOrAwayFromZero)
    }
    #endif  // !REMOVE_DEPRECATED_APIS

    /// Creates a new ``Google_Protobuf_Timestamp`` initialized relative to 00:00:00
    /// UTC on 1 January 1970 by a given number of seconds, rounded to the nearest
    /// nanosecond according to the given rounding rule.
    ///
    /// - Parameters:
    ///   - timeIntervalSince1970: The `TimeInterval`, interpreted as
    ///     seconds relative to 00:00:00 UTC on 1 January 1970.
    ///   - rule: The rounding rule to use.
    public init(
        roundingTimeIntervalSince1970 timeIntervalSince1970: TimeInterval,
        rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero
    ) {
        let sd = Int64(timeIntervalSince1970)
        let nd = ((timeIntervalSince1970 - Double(sd)) * TimeInterval(nanosPerSecond)).rounded(rule)
        // Normalize is here incase things round to a full second worth of nanos.
        let (s, n) = normalizeForTimestamp(seconds: sd, nanos: Int64(nd))
        self.init(seconds: s, nanos: n)
    }

    #if !REMOVE_DEPRECATED_APIS
    /// Creates a new ``Google_Protobuf_Timestamp`` initialized relative to 00:00:00
    /// UTC on 1 January 2001 by a given number of seconds.
    ///
    /// - Parameter timeIntervalSinceReferenceDate: The `TimeInterval`,
    ///   interpreted as seconds relative to 00:00:00 UTC on 1 January 2001.
    @available(*, deprecated, renamed: "init(roundingTimeIntervalSinceReferenceDate:rule:)")
    public init(timeIntervalSinceReferenceDate: TimeInterval) {
        self.init(
            roundingTimeIntervalSinceReferenceDate: timeIntervalSinceReferenceDate,
            rule: .toNearestOrAwayFromZero
        )
    }
    #endif  // !REMOVE_DEPRECATED_APIS

    /// Creates a new ``Google_Protobuf_Timestamp`` initialized relative to 00:00:00
    /// UTC on 1 January 2001 by a given number of seconds, rounded to the nearest
    /// nanosecond according to the given rounding rule.
    ///
    /// - Parameters:
    ///   - timeIntervalSinceReferenceDate: The `TimeInterval`,
    ///     interpreted as seconds relative to 00:00:00 UTC on 1 January 2001.
    ///   - rule: The rounding rule to use.
    public init(
        roundingTimeIntervalSinceReferenceDate timeIntervalSinceReferenceDate: TimeInterval,
        rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero
    ) {
        let sd = Int64(timeIntervalSinceReferenceDate)
        let nd = ((timeIntervalSinceReferenceDate - Double(sd)) * TimeInterval(nanosPerSecond)).rounded(rule)

        // The addition of timeIntervalBetween1970And... is deliberately delayed
        // until the input is separated into an integer part and a fraction
        // part, so that we don't unnecessarily lose precision.
        //
        // Normalize is here incase things round to a full second worth of nanos.
        let (s, n) = normalizeForTimestamp(
            seconds: sd + Int64(Date.timeIntervalBetween1970AndReferenceDate),
            nanos: Int64(nd)
        )
        self.init(seconds: s, nanos: n)
    }

    /// Creates a new ``Google_Protobuf_Timestamp`` initialized to the same time as
    /// the given `Date`.
    ///
    /// - Parameter date: The `Date` with which to initialize the timestamp.
    public init(date: Date) {
        // Note: Internally, Date uses the "reference date," not the 1970 date.
        // We use it when interacting with Dates so that Date doesn't perform
        // any double arithmetic on our behalf, which might cost us precision.
        //
        // Even though this goes through a rounding api, the api doesn't bother
        // to expose any controls on it. `Date` doesn't seem to document the
        // internal precision and looking at current (Jan 2025) Foundation
        // sources, the precision of the operations used just to get the
        // _current_ time are platform-dependent. So it doesn't seem
        // like exposing the control for something that vague is worthwhile.
        self.init(roundingTimeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate)
    }

    /// The interval between the timestamp and 00:00:00 UTC on 1 January 1970.
    public var timeIntervalSince1970: TimeInterval {
        TimeInterval(self.seconds) + TimeInterval(self.nanos) / TimeInterval(nanosPerSecond)
    }

    /// The interval between the timestamp and 00:00:00 UTC on 1 January 2001.
    public var timeIntervalSinceReferenceDate: TimeInterval {
        let (secondsSinceReferenceDate, overflow) = self.seconds.subtractingReportingOverflow(
            Int64(Date.timeIntervalBetween1970AndReferenceDate)
        )
        // Keep exact integer subtraction for in-range values, and fall back to
        // floating-point subtraction only when subtracting the epoch offset
        // would underflow Int64.
        let wholeSeconds: TimeInterval
        if overflow {
            wholeSeconds = TimeInterval(self.seconds) - Date.timeIntervalBetween1970AndReferenceDate
        } else {
            wholeSeconds = TimeInterval(secondsSinceReferenceDate)
        }
        return wholeSeconds + TimeInterval(self.nanos) / TimeInterval(nanosPerSecond)
    }

    /// A `Date` initialized to the same time as the timestamp.
    public var date: Date {
        Date(
            timeIntervalSinceReferenceDate: self.timeIntervalSinceReferenceDate
        )
    }
}

private func normalizeForTimestamp(
    seconds: Int64,
    nanos: Int64
) -> (seconds: Int64, nanos: Int32) {
    // The Timestamp spec says that nanos must be in the range [0, 999999999),
    // as in actual modular arithmetic.
    let nanosPerSecond64 = Int64(nanosPerSecond)
    let s = seconds + div(nanos, nanosPerSecond64)
    let n = Int32(truncatingIfNeeded: mod(nanos, nanosPerSecond64))
    return (seconds: s, nanos: n)
}

public func + (
    lhs: Google_Protobuf_Timestamp,
    rhs: Google_Protobuf_Duration
) -> Google_Protobuf_Timestamp {
    let (s, n) = normalizeForTimestamp(
        seconds: lhs.seconds + rhs.seconds,
        nanos: Int64(lhs.nanos) &+ Int64(rhs.nanos)
    )
    return Google_Protobuf_Timestamp(seconds: s, nanos: n)
}

public func + (
    lhs: Google_Protobuf_Duration,
    rhs: Google_Protobuf_Timestamp
) -> Google_Protobuf_Timestamp {
    let (s, n) = normalizeForTimestamp(
        seconds: lhs.seconds + rhs.seconds,
        nanos: Int64(lhs.nanos) &+ Int64(rhs.nanos)
    )
    return Google_Protobuf_Timestamp(seconds: s, nanos: n)
}

public func - (
    lhs: Google_Protobuf_Timestamp,
    rhs: Google_Protobuf_Duration
) -> Google_Protobuf_Timestamp {
    let (s, n) = normalizeForTimestamp(
        seconds: lhs.seconds - rhs.seconds,
        nanos: Int64(lhs.nanos) &- Int64(rhs.nanos)
    )
    return Google_Protobuf_Timestamp(seconds: s, nanos: n)
}

/// The counterpart of `normalizeForTimestamp(seconds:nanos:)` that wraps on
/// overflow instead of trapping, reporting whether the final normalized
/// `seconds` overflowed `Int64`.
private func normalizeForTimestampReportingOverflow(
    seconds: Int64,
    secondsOverflow: Bool,
    nanos: Int64
) -> (seconds: Int64, nanos: Int32, overflow: Bool) {
    // The Timestamp spec says that nanos must be in the range [0, 999999999),
    // as in actual modular arithmetic.
    let nanosPerSecond64 = Int64(nanosPerSecond)
    var hi = secondsOverflow ? (seconds < 0 ? 1 : -1) : 0
    let carry = div(nanos, nanosPerSecond64)
    let (s, carryOverflow) = seconds.addingReportingOverflow(carry)
    if carryOverflow {
        hi += carry > 0 ? 1 : -1
    }
    let n = Int32(truncatingIfNeeded: mod(nanos, nanosPerSecond64))
    return (seconds: s, nanos: n, overflow: hi != 0)
}

extension Google_Protobuf_Timestamp {
    /// Returns this timestamp advanced by the given duration, along with a
    /// value indicating whether overflow occurred in the operation.
    ///
    /// - Parameter rhs: The duration to add to this timestamp.
    /// - Returns: A tuple containing the result of the addition and a value
    ///   indicating whether overflow occurred. If `overflow` is `true`, the
    ///   `seconds` of `partialValue` have wrapped around, in the same way the
    ///   stdlib's `Int64.addingReportingOverflow(_:)` wraps.
    public func addingReportingOverflow(
        _ rhs: Google_Protobuf_Duration
    ) -> (partialValue: Google_Protobuf_Timestamp, overflow: Bool) {
        let (seconds, secondsOverflow) = self.seconds.addingReportingOverflow(rhs.seconds)
        let (s, n, overflow) = normalizeForTimestampReportingOverflow(
            seconds: seconds,
            secondsOverflow: secondsOverflow,
            nanos: Int64(self.nanos) &+ Int64(rhs.nanos)
        )
        return (
            partialValue: Google_Protobuf_Timestamp(seconds: s, nanos: n),
            overflow: overflow
        )
    }

    /// Returns this timestamp moved back by the given duration, along with a
    /// value indicating whether overflow occurred in the operation.
    ///
    /// - Parameter rhs: The duration to subtract from this timestamp.
    /// - Returns: A tuple containing the result of the subtraction and a value
    ///   indicating whether overflow occurred. If `overflow` is `true`, the
    ///   `seconds` of `partialValue` have wrapped around, in the same way the
    ///   stdlib's `Int64.subtractingReportingOverflow(_:)` wraps.
    public func subtractingReportingOverflow(
        _ rhs: Google_Protobuf_Duration
    ) -> (partialValue: Google_Protobuf_Timestamp, overflow: Bool) {
        let (seconds, secondsOverflow) = self.seconds.subtractingReportingOverflow(rhs.seconds)
        let (s, n, overflow) = normalizeForTimestampReportingOverflow(
            seconds: seconds,
            secondsOverflow: secondsOverflow,
            nanos: Int64(self.nanos) &- Int64(rhs.nanos)
        )
        return (
            partialValue: Google_Protobuf_Timestamp(seconds: s, nanos: n),
            overflow: overflow
        )
    }
}
