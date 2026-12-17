// Sources/SwiftProtobufPluginLibrary/SourceTemplate.swift - Structured source templates
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Defines `SourceRepresentable`, `SourceFragment`, `SourceBlock`, `ListStyle`, and `SourceTemplate<Context>` with its
/// structured line-oriented string interpolation IR.
///
// -----------------------------------------------------------------------------

/// A value that can emit formatted source text into a `SourcePrinter`.
public protocol SourceRepresentable: SendableMetatype {
    /// Emits this value's source representation into `printer`.
    func emitSource(into printer: inout SourcePrinter)
}

extension String: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        printer.writeIndentedBytes(utf8)
    }
}

extension Substring: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        printer.writeIndentedBytes(utf8)
    }
}

extension Int: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        String(self).emitSource(into: &printer)
    }
}

extension Int32: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        String(self).emitSource(into: &printer)
    }
}

extension Int64: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        String(self).emitSource(into: &printer)
    }
}

extension UInt: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        String(self).emitSource(into: &printer)
    }
}

extension UInt32: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        String(self).emitSource(into: &printer)
    }
}

extension UInt64: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        String(self).emitSource(into: &printer)
    }
}

extension Optional: SourceRepresentable where Wrapped: SourceRepresentable {
    public func emitSource(into printer: inout SourcePrinter) {
        if let value = self {
            value.emitSource(into: &printer)
        }
    }
}

/// A deferred streaming emission block that writes directly into a `SourcePrinter` at the interpolation site's ambient
/// indentation.
public struct SourceBlock: SourceRepresentable, Sendable {
    private let body: @Sendable (inout SourcePrinter) -> Void

    /// Creates a streaming source block.
    public init(_ body: @escaping @Sendable (inout SourcePrinter) -> Void) {
        self.body = body
    }

    public func emitSource(into printer: inout SourcePrinter) {
        body(&printer)
    }
}

/// A captured piece of generated source code recorded at relative indentation 0, together with any relative UTF-8
/// byte-offset source annotations.
///
/// Splicing a `SourceFragment` into a parent `SourcePrinter` automatically re-indents every non-blank line to the
/// parent's effective indentation and shifts all recorded annotations to their final UTF-8 byte offsets.
public struct SourceFragment: SourceRepresentable, Sendable, Hashable {
    internal struct RecordedAnnotation: Sendable, Hashable {
        var beginByteOffset: Int
        var endByteOffset: Int
        var annotation: SourceAnnotation
    }

    internal struct RecordedTrace: Sendable, Hashable {
        var byteOffset: Int
        var indentBytes: [UInt8]
        var commentBytes: [UInt8]
    }

    internal var bytes: [UInt8]
    internal var recordedAnnotations: [RecordedAnnotation]
    internal var recordedTraces: [RecordedTrace]

    /// Creates an empty source fragment.
    public init() {
        self.bytes = []
        self.recordedAnnotations = []
        self.recordedTraces = []
    }

    internal init(
        bytes: [UInt8],
        recordedAnnotations: [RecordedAnnotation] = [],
        recordedTraces: [RecordedTrace] = []
    ) {
        self.bytes = bytes
        self.recordedAnnotations = recordedAnnotations
        self.recordedTraces = recordedTraces
    }

    /// Whether this fragment contains no emitted bytes.
    public var isEmpty: Bool {
        bytes.isEmpty
    }

    /// The captured source text at relative indentation 0.
    public var content: String {
        String(decoding: bytes, as: UTF8.self)
    }

    public func emitSource(into printer: inout SourcePrinter) {
        printer.spliceFragment(self)
    }
}

/// Formatting configuration for joining a sequence of emitted items in a template or `SourcePrinter.captureList`.
public struct ListStyle: Sendable, Hashable {
    /// Inserted between consecutive emitted items (for example, `", "`, `",\n"`, `"\n"`, or `"\n\n"`).
    public var separator: String

    /// Appended after the final emitted item when the list is non-empty (for example, `","`).
    public var trailingDelimiter: String

    /// When `true` (default), items that emit zero bytes are skipped before joining.
    public var skipEmpty: Bool

    /// Creates a list style.
    public init(
        separator: String,
        trailingDelimiter: String = "",
        skipEmpty: Bool = true
    ) {
        self.separator = separator
        self.trailingDelimiter = trailingDelimiter
        self.skipEmpty = skipEmpty
    }

    /// `a, b, c`
    public static let commaSeparated = ListStyle(separator: ", ")

    /// `a,\nb,\nc`
    public static let multilineComma = ListStyle(separator: ",\n")

    /// `a,\nb,\nc,`
    public static let multilineCommaTrailing = ListStyle(separator: ",\n", trailingDelimiter: ",")

    /// `a\nb\nc`
    public static let lines = ListStyle(separator: "\n")

    /// `a\n\nb\n\nc`
    public static let blankLineSeparated = ListStyle(separator: "\n\n")
}

/// A structured, line-oriented source code template parameterized by a `Context` type.
///
/// `SourceTemplate` preserves literal chunks and typed interpolations separately in a pre-tokenized line representation
/// so `SourcePrinter` can perform automatic indentation, single-space elision, empty-line elision, conditional
/// prefix/suffix handling, and exact UTF-8 byte-offset annotation tracking.
public struct SourceTemplate<Context>: ExpressibleByStringInterpolation, Sendable {
    internal struct Substitution: Sendable {
        var prefix: String
        var suffix: String
        var isRaw: Bool
        var annotationResolver: (@Sendable (Context) -> SourceAnnotation?)?
        var emit: @Sendable (Context, inout SourcePrinter) -> Void
    }

    internal enum LinePart: Sendable {
        case literal(String)
        case substitution(Substitution)
    }

    internal struct TemplateLine: Sendable {
        var parts: [LinePart] = []

        mutating func appendLiteral(_ text: String) {
            guard !text.isEmpty else { return }
            if case .literal(let existing) = parts.last {
                parts[parts.count - 1] = .literal(existing + text)
            } else {
                parts.append(.literal(text))
            }
        }

        mutating func appendSubstitution(_ substitution: Substitution) {
            parts.append(.substitution(substitution))
        }
    }

    internal let lines: [TemplateLine]

    /// Creates a template from a plain string literal.
    public init(stringLiteral value: String) {
        var interpolation = StringInterpolation(literalCapacity: value.utf8.count, interpolationCount: 0)
        interpolation.appendLiteral(value)
        self.lines = interpolation.lines
    }

    /// Creates a template from a structured string interpolation.
    public init(stringInterpolation: StringInterpolation) {
        self.lines = stringInterpolation.lines
    }

    /// Convenience initializer for building reusable templates with a `@dynamicMemberLookup` proxy
    /// (`SourceTemplate<MyVars> { v in """...""" }`).
    public init(_ build: (ParameterProxy<Context>) -> SourceTemplate<Context>) {
        self = build(ParameterProxy<Context>())
    }

    /// Records literal chunks and structured substitutions into a line-oriented IR.
    public struct StringInterpolation: StringInterpolationProtocol {
        internal var lines: [TemplateLine] = [TemplateLine()]

        public init(literalCapacity: Int, interpolationCount: Int) {
            lines.reserveCapacity(max(1, interpolationCount + 1))
        }

        public mutating func appendLiteral(_ literal: String) {
            guard !literal.isEmpty else { return }
            let splitLines = literal.split(separator: "\n", omittingEmptySubsequences: false)
            lines[lines.count - 1].appendLiteral(String(splitLines[0]))
            for index in 1..<splitLines.count {
                var nextLine = TemplateLine()
                nextLine.appendLiteral(String(splitLines[index]))
                lines.append(nextLine)
            }
        }

        private mutating func appendSubstitution(_ substitution: Substitution) {
            lines[lines.count - 1].appendSubstitution(substitution)
        }

        private static func constantAnnotation(
            _ annotation: SourceAnnotation?
        ) -> (@Sendable (Context) -> SourceAnnotation?)? {
            guard let annotation else { return nil }
            return { _ in annotation }
        }

        // MARK: - Direct values

        /// Interpolates any `SourceRepresentable & Sendable` value with optional conditional `prefix`/`suffix` and
        /// optional `SourceAnnotation`.
        public mutating func appendInterpolation<T: SourceRepresentable & Sendable>(
            _ value: T,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: resolver,
                    emit: { _, printer in
                        value.emitSource(into: &printer)
                    }
                )
            )
        }

        /// Interpolates an optional `SourceRepresentable & Sendable` value without triggering Swift's
        /// optional-interpolation debug-description warning. Emits nothing when `nil`.
        public mutating func appendInterpolation<T: SourceRepresentable & Sendable>(
            _ value: T?,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            if let value {
                appendInterpolation(value, prefix: prefix, suffix: suffix, annotatedWith: annotation)
            } else {
                appendSubstitution(
                    Substitution(
                        prefix: "",
                        suffix: "",
                        isRaw: false,
                        annotationResolver: nil,
                        emit: { _, _ in }
                    )
                )
            }
        }

        /// Interpolates a value verbatim without automatic single-space elision around it.
        public mutating func appendInterpolation<T: SourceRepresentable & Sendable>(
            raw value: T,
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: "",
                    suffix: "",
                    isRaw: true,
                    annotationResolver: resolver,
                    emit: { _, printer in
                        value.emitSource(into: &printer)
                    }
                )
            )
        }

        /// Interpolates an optional value verbatim without automatic single-space elision around it.
        public mutating func appendInterpolation<T: SourceRepresentable & Sendable>(
            raw value: T?,
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            if let value {
                appendInterpolation(raw: value, annotatedWith: annotation)
            } else {
                appendSubstitution(
                    Substitution(
                        prefix: "",
                        suffix: "",
                        isRaw: true,
                        annotationResolver: nil,
                        emit: { _, _ in }
                    )
                )
            }
        }

        // MARK: - Typed ParameterRef<Context, T>

        /// Interpolates a property referenced through `ParameterProxy<Context>`.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            _ ref: ParameterRef<Context, T>,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let keyPath = ref.keyPath
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: resolver,
                    emit: { context, printer in
                        context[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        /// Interpolates a property referenced through `ParameterProxy<Context>` with a `SourceAnnotation` also read
        /// from `Context`.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            _ ref: ParameterRef<Context, T>,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotationRef: ParameterRef<Context, SourceAnnotation>
        ) {
            let keyPath = ref.keyPath
            let annotationKeyPath = annotationRef.keyPath
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: { context in context[keyPath: annotationKeyPath] },
                    emit: { context, printer in
                        context[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        /// Interpolates a property referenced through `ParameterProxy<Context>` with an optional `SourceAnnotation`
        /// also read from `Context`.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            _ ref: ParameterRef<Context, T>,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotationRef: ParameterRef<Context, SourceAnnotation?>
        ) {
            let keyPath = ref.keyPath
            let annotationKeyPath = annotationRef.keyPath
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: { context in context[keyPath: annotationKeyPath] },
                    emit: { context, printer in
                        context[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        /// Interpolates a `ParameterRef` without automatic single-space elision around it.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            raw ref: ParameterRef<Context, T>,
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let keyPath = ref.keyPath
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: "",
                    suffix: "",
                    isRaw: true,
                    annotationResolver: resolver,
                    emit: { context, printer in
                        context[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        // MARK: - Typed EnvironmentRef<T>

        /// Interpolates an ambient `SourceEnvironment` property referenced through `EnvironmentProxy`.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            _ ref: EnvironmentRef<T>,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let keyPath = ref.keyPath
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: resolver,
                    emit: { _, printer in
                        printer.environment[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        /// Interpolates an `EnvironmentRef` without automatic single-space elision around it.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            raw ref: EnvironmentRef<T>,
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let keyPath = ref.keyPath
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: "",
                    suffix: "",
                    isRaw: true,
                    annotationResolver: resolver,
                    emit: { _, printer in
                        printer.environment[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        // MARK: - Direct KeyPath<Context, T>

        /// Interpolates a property directly via a `KeyPath<Context, T>` (for example, `\(\.visibility)`).
        public mutating func appendInterpolation<T: SourceRepresentable>(
            _ keyPath: any KeyPath<Context, T> & Sendable,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: resolver,
                    emit: { context, printer in
                        context[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        /// Interpolates a `KeyPath<Context, T>` without automatic single-space elision around it.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            raw keyPath: any KeyPath<Context, T> & Sendable,
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: "",
                    suffix: "",
                    isRaw: true,
                    annotationResolver: resolver,
                    emit: { context, printer in
                        context[keyPath: keyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        // MARK: - Conditional interpolations

        /// Conditionally interpolates a nested `SourceTemplate<Context>` when `condition` is `true`.
        ///
        /// The nested template is evaluated lazily via `@autoclosure` only when `condition` is `true`.
        public mutating func appendInterpolation(
            if condition: Bool,
            _ template: @autoclosure () -> SourceTemplate<Context>,
            prefix: String = "",
            suffix: String = ""
        ) {
            if condition {
                let evaluated = template()
                appendSubstitution(
                    Substitution(
                        prefix: prefix,
                        suffix: suffix,
                        isRaw: false,
                        annotationResolver: nil,
                        emit: { context, printer in
                            printer.emitTemplate(evaluated, with: context, terminator: "", emitTrace: false)
                        }
                    )
                )
            } else {
                appendSubstitution(
                    Substitution(
                        prefix: "",
                        suffix: "",
                        isRaw: false,
                        annotationResolver: nil,
                        emit: { _, _ in }
                    )
                )
            }
        }

        /// Conditionally interpolates a `SourceRepresentable & Sendable` value when `condition` is `true`.
        ///
        /// The value expression is evaluated lazily via `@autoclosure` only when `condition` is `true`.
        @_disfavoredOverload
        public mutating func appendInterpolation<T: SourceRepresentable & Sendable>(
            if condition: Bool,
            _ value: @autoclosure () -> T,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            if condition {
                let evaluated = value()
                let resolver = Self.constantAnnotation(annotation)
                appendSubstitution(
                    Substitution(
                        prefix: prefix,
                        suffix: suffix,
                        isRaw: false,
                        annotationResolver: resolver,
                        emit: { _, printer in
                            evaluated.emitSource(into: &printer)
                        }
                    )
                )
            } else {
                appendSubstitution(
                    Substitution(
                        prefix: "",
                        suffix: "",
                        isRaw: false,
                        annotationResolver: nil,
                        emit: { _, _ in }
                    )
                )
            }
        }

        /// Conditionally interpolates an optional `SourceRepresentable & Sendable` value when `condition` is `true`.
        /// Emits nothing when `condition` is `false` or the value is `nil`.
        @_disfavoredOverload
        public mutating func appendInterpolation<T: SourceRepresentable & Sendable>(
            if condition: Bool,
            _ value: @autoclosure () -> T?,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            if condition, let evaluated = value() {
                appendInterpolation(evaluated, prefix: prefix, suffix: suffix, annotatedWith: annotation)
            } else {
                appendSubstitution(
                    Substitution(
                        prefix: "",
                        suffix: "",
                        isRaw: false,
                        annotationResolver: nil,
                        emit: { _, _ in }
                    )
                )
            }
        }

        /// Conditionally interpolates a `ParameterRef` when `condition` is `true`.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            if condition: Bool,
            _ ref: ParameterRef<Context, T>,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            if condition {
                appendInterpolation(ref, prefix: prefix, suffix: suffix, annotatedWith: annotation)
            } else {
                appendSubstitution(
                    Substitution(
                        prefix: "",
                        suffix: "",
                        isRaw: false,
                        annotationResolver: nil,
                        emit: { _, _ in }
                    )
                )
            }
        }

        /// Conditionally interpolates an `EnvironmentRef` when `condition` is `true`.
        public mutating func appendInterpolation<T: SourceRepresentable>(
            if condition: Bool,
            _ ref: EnvironmentRef<T>,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            if condition {
                appendInterpolation(ref, prefix: prefix, suffix: suffix, annotatedWith: annotation)
            } else {
                appendSubstitution(
                    Substitution(
                        prefix: "",
                        suffix: "",
                        isRaw: false,
                        annotationResolver: nil,
                        emit: { _, _ in }
                    )
                )
            }
        }

        /// Conditionally interpolates a nested `SourceTemplate<Context>` driven by a `Bool` property on `Context` (for
        /// reusable templates).
        public mutating func appendInterpolation(
            if conditionRef: ParameterRef<Context, Bool>,
            _ template: SourceTemplate<Context>,
            prefix: String = "",
            suffix: String = ""
        ) {
            let conditionKeyPath = conditionRef.keyPath
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: nil,
                    emit: { context, printer in
                        guard context[keyPath: conditionKeyPath] else { return }
                        printer.emitTemplate(template, with: context, terminator: "", emitTrace: false)
                    }
                )
            )
        }

        /// Conditionally interpolates a `ParameterRef` driven by a `Bool` property on `Context` (for reusable
        /// templates).
        public mutating func appendInterpolation<T: SourceRepresentable>(
            if conditionRef: ParameterRef<Context, Bool>,
            _ valueRef: ParameterRef<Context, T>,
            prefix: String = "",
            suffix: String = "",
            annotatedWith annotation: SourceAnnotation? = nil
        ) {
            let conditionKeyPath = conditionRef.keyPath
            let valueKeyPath = valueRef.keyPath
            let resolver = Self.constantAnnotation(annotation)
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: resolver,
                    emit: { context, printer in
                        guard context[keyPath: conditionKeyPath] else { return }
                        context[keyPath: valueKeyPath].emitSource(into: &printer)
                    }
                )
            )
        }

        // MARK: - Streaming blocks

        /// Interpolates a streaming closure directly at the current line's ambient indentation.
        public mutating func appendInterpolation(
            block: @escaping @Sendable (inout SourcePrinter) -> Void,
            prefix: String = "",
            suffix: String = ""
        ) {
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: nil,
                    emit: { _, printer in
                        block(&printer)
                    }
                )
            )
        }

        /// Interpolates a streaming closure receiving the template's `Context` and `SourcePrinter`.
        public mutating func appendInterpolation(
            block: @escaping @Sendable (Context, inout SourcePrinter) -> Void,
            prefix: String = "",
            suffix: String = ""
        ) {
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: nil,
                    emit: { context, printer in
                        block(context, &printer)
                    }
                )
            )
        }

        // MARK: - Delimited lists

        /// Interpolates a sequence of `SourceRepresentable` items joined using `style`.
        public mutating func appendInterpolation<S: Sequence>(
            _ items: S,
            style: ListStyle,
            prefix: String = "",
            suffix: String = ""
        ) where S.Element: SourceRepresentable & Sendable {
            let elements = Array(items)
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: nil,
                    emit: { _, printer in
                        printer.emitList(elements, style: style) { itemPrinter, element in
                            element.emitSource(into: &itemPrinter)
                        }
                    }
                )
            )
        }

        /// Interpolates a sequence of `SourceRepresentable` items joined with `separator`.
        public mutating func appendInterpolation<S: Sequence>(
            _ items: S,
            separator: String,
            prefix: String = "",
            suffix: String = ""
        ) where S.Element: SourceRepresentable & Sendable {
            appendInterpolation(items, style: ListStyle(separator: separator), prefix: prefix, suffix: suffix)
        }

        /// Interpolates a sequence property from `Context` joined using `style`.
        public mutating func appendInterpolation<S: Sequence & SendableMetatype>(
            _ ref: ParameterRef<Context, S>,
            style: ListStyle,
            prefix: String = "",
            suffix: String = ""
        ) where S.Element: SourceRepresentable {
            let keyPath = ref.keyPath
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: nil,
                    emit: { context, printer in
                        printer.emitList(context[keyPath: keyPath], style: style) { itemPrinter, element in
                            element.emitSource(into: &itemPrinter)
                        }
                    }
                )
            )
        }

        /// Interpolates a sequence property from `Context` joined with `separator`.
        public mutating func appendInterpolation<S: Sequence & SendableMetatype>(
            _ ref: ParameterRef<Context, S>,
            separator: String,
            prefix: String = "",
            suffix: String = ""
        ) where S.Element: SourceRepresentable {
            appendInterpolation(ref, style: ListStyle(separator: separator), prefix: prefix, suffix: suffix)
        }

        /// Interpolates each item in `items` rendered by `body` and joined using `style`.
        public mutating func appendInterpolation<S: Sequence>(
            each items: S,
            style: ListStyle,
            prefix: String = "",
            suffix: String = "",
            body: @escaping @Sendable (inout SourcePrinter, S.Element) -> Void
        ) where S.Element: Sendable {
            let elements = Array(items)
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: nil,
                    emit: { _, printer in
                        printer.emitList(elements, style: style, body: body)
                    }
                )
            )
        }

        /// Interpolates each item in `items` rendered by `body` and joined with `separator`.
        public mutating func appendInterpolation<S: Sequence>(
            each items: S,
            separator: String,
            prefix: String = "",
            suffix: String = "",
            body: @escaping @Sendable (inout SourcePrinter, S.Element) -> Void
        ) where S.Element: Sendable {
            appendInterpolation(
                each: items,
                style: ListStyle(separator: separator),
                prefix: prefix,
                suffix: suffix,
                body: body
            )
        }

        /// Interpolates each item in a `Context` sequence property rendered by `body` and joined using `style`.
        public mutating func appendInterpolation<S: Sequence & SendableMetatype>(
            each ref: ParameterRef<Context, S>,
            style: ListStyle,
            prefix: String = "",
            suffix: String = "",
            body: @escaping @Sendable (Context, inout SourcePrinter, S.Element) -> Void
        ) where S.Element: SendableMetatype {
            let keyPath = ref.keyPath
            appendSubstitution(
                Substitution(
                    prefix: prefix,
                    suffix: suffix,
                    isRaw: false,
                    annotationResolver: nil,
                    emit: { context, printer in
                        printer.emitList(context[keyPath: keyPath], style: style) { itemPrinter, element in
                            body(context, &itemPrinter, element)
                        }
                    }
                )
            )
        }
    }
}
