// Sources/SwiftProtobufPluginLibrary/SourcePrinter.swift - Structured code printer
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// A structured, template-driven source code printer with typed ambient environments, automatic relative indentation,
/// single-space and empty-line elision, delimited lists, codegen tracing, and UTF-8 byte-offset source annotations.
///
// -----------------------------------------------------------------------------

import Foundation

/// A structured source code printer backed by a UTF-8 byte buffer.
///
/// `SourcePrinter` emits `SourceTemplate` literals with automatic relative indentation, compile-time-checked typed
/// parameterization (`SourceEnvironment`, `ParameterProxy`, and `KeyPath`), single-space and empty-line elision,
/// first-class delimited lists, and exact UTF-8 byte-offset source annotations.
public struct SourcePrinter {
    /// Configuration options for a `SourcePrinter`.
    public struct Options: Sendable, Hashable {
        /// Indentation string for one nesting level (default: two spaces).
        public var singleIndent: String

        /// Prefix for comments inside template literals that are stripped before output. Set to `nil` to disable
        /// template comment stripping.
        public var ignoredCommentPrefix: String?

        /// Emit `// @<fileID>:<line>` before each `emit` call for debugging codegen. Defaults to whether the
        /// `PROTOC_CODEGEN_TRACE` environment variable is set when `Options` is initialized.
        public var enableCodegenTrace: Bool

        /// Creates printer options.
        public init(
            singleIndent: String = "  ",
            ignoredCommentPrefix: String? = "//~",
            enableCodegenTrace: Bool = ProcessInfo.processInfo.environment["PROTOC_CODEGEN_TRACE"] != nil
        ) {
            self.singleIndent = singleIndent
            self.ignoredCommentPrefix = ignoredCommentPrefix
            self.enableCodegenTrace = enableCodegenTrace
        }
    }

    private struct FragmentAnnotationCollector: SourceAnnotationCollector {
        var annotations: [SourceFragment.RecordedAnnotation] = []

        mutating func addAnnotation(
            beginByteOffset: Int,
            endByteOffset: Int,
            annotation: SourceAnnotation
        ) {
            annotations.append(
                SourceFragment.RecordedAnnotation(
                    beginByteOffset: beginByteOffset,
                    endByteOffset: endByteOffset,
                    annotation: annotation
                )
            )
        }
    }

    private struct PendingSubstitution {
        var prefixBytes: [UInt8]
        var prefixFlushed: Bool = false
        var contentStartOffset: Int?
    }

    private struct PendingCodegenTrace {
        var commentBytes: [UInt8]
        var outerPendingCount: Int
        var indentByteCount: Int
    }

    private static let initialBufferCapacity = 65_536
    private static let newlineByte: UInt8 = 0x0A
    private static let spaceByte: UInt8 = 0x20

    /// The printer configuration options.
    public let options: Options

    /// The ambient typed environment inherited across scopes and child captures.
    public var environment: SourceEnvironment

    /// Optional collector receiving UTF-8 byte-offset source annotations during emission.
    public var annotationCollector: (any SourceAnnotationCollector)?

    private var buffer: [UInt8]
    private let singleIndentBytes: [UInt8]
    private var baseIndentBytes: [UInt8]
    private var atLineStart: Bool
    private var pendingSubstitutions: [PendingSubstitution]
    private var pendingCodegenTrace: PendingCodegenTrace?
    private var capturedTraces: [SourceFragment.RecordedTrace]?

    /// Creates a new `SourcePrinter`.
    ///
    /// - Parameters:
    ///   - options: Indentation, comment-stripping, and codegen-trace options.
    ///   - environment: Initial ambient typed environment values.
    ///   - annotationCollector: Optional collector for UTF-8 byte-offset source annotations.
    public init(
        options: Options = Options(),
        environment: SourceEnvironment = SourceEnvironment(),
        annotationCollector: (any SourceAnnotationCollector)? = nil
    ) {
        self.options = options
        self.environment = environment
        self.annotationCollector = annotationCollector
        self.buffer = []
        self.buffer.reserveCapacity(Self.initialBufferCapacity)
        self.singleIndentBytes = Array(options.singleIndent.utf8)
        self.baseIndentBytes = []
        self.atLineStart = true
        self.pendingSubstitutions = []
        self.pendingCodegenTrace = nil
        self.capturedTraces = nil
    }

    private init(forCaptureFrom parent: SourcePrinter) {
        self.options = parent.options
        self.environment = parent.environment
        self.annotationCollector = parent.annotationCollector != nil ? FragmentAnnotationCollector() : nil
        self.buffer = []
        self.singleIndentBytes = parent.singleIndentBytes
        self.baseIndentBytes = []
        self.atLineStart = true
        self.pendingSubstitutions = []
        self.pendingCodegenTrace = nil
        self.capturedTraces = parent.options.enableCodegenTrace ? [] : nil
    }

    /// The emitted source code as a UTF-8 `String`.
    public var content: String {
        String(decoding: buffer, as: UTF8.self)
    }

    /// Whether no bytes have been emitted yet.
    public var isEmpty: Bool {
        buffer.isEmpty
    }

    // MARK: - Scoping

    /// Temporarily mutates `environment` for the duration of `body`, restoring the previous environment on scope exit
    /// (including when `configure` or `body` throws).
    public mutating func withEnvironment<R>(
        _ configure: (inout SourceEnvironment) throws -> Void,
        body: (inout SourcePrinter) throws -> R
    ) rethrows -> R {
        let savedEnvironment = environment
        defer { environment = savedEnvironment }
        try configure(&environment)
        return try body(&self)
    }

    /// Increases the ambient indentation by `levels` steps of `options.singleIndent` for the duration of `body`,
    /// restoring the previous indentation on scope exit.
    public mutating func indented<R>(
        _ levels: Int = 1,
        body: (inout SourcePrinter) throws -> R
    ) rethrows -> R {
        precondition(levels >= 0, "Indentation levels must be non-negative")
        let savedIndentCount = baseIndentBytes.count
        for _ in 0..<levels {
            baseIndentBytes.append(contentsOf: singleIndentBytes)
        }
        defer {
            if baseIndentBytes.count > savedIndentCount {
                baseIndentBytes.removeSubrange(savedIndentCount...)
            }
        }
        return try body(&self)
    }

    /// Captures output emitted inside `body` into a `SourceFragment` at relative indentation 0.
    ///
    /// The child printer inherits `options`, `environment`, and annotation collection state without mutating `self`.
    public func capture(
        _ body: (inout SourcePrinter) throws -> Void
    ) rethrows -> SourceFragment {
        var child = SourcePrinter(forCaptureFrom: self)
        try body(&child)
        return child.makeFragment()
    }

    /// Captures a sequence of items rendered by `body` and joined using `style` into a single `SourceFragment` at
    /// relative indentation 0.
    ///
    /// Each rendered item has at most one trailing `\n` stripped before attaching `style.separator` or
    /// `style.trailingDelimiter`, ensuring multi-line items attach delimiters cleanly to the end of their last line.
    public func captureList<S: Sequence>(
        _ items: S,
        style: ListStyle,
        body: (inout SourcePrinter, S.Element) throws -> Void
    ) rethrows -> SourceFragment {
        var resultBytes: [UInt8] = []
        var resultAnnotations: [SourceFragment.RecordedAnnotation] = []
        var resultTraces: [SourceFragment.RecordedTrace] = []
        let separatorBytes = Array(style.separator.utf8)
        let trailingBytes = Array(style.trailingDelimiter.utf8)
        var emittedItemCount = 0

        for item in items {
            var itemPrinter = SourcePrinter(forCaptureFrom: self)
            try body(&itemPrinter, item)
            var fragment = itemPrinter.makeFragment()

            if style.skipEmpty && fragment.isEmpty {
                continue
            }

            // Strip only the single implicit trailing newline added by `emit` so
            // intentional trailing blank lines inside an item are preserved.
            if fragment.bytes.last == Self.newlineByte {
                fragment.bytes.removeLast()
            }

            if emittedItemCount > 0 {
                resultBytes.append(contentsOf: separatorBytes)
            }

            let itemOffset = resultBytes.count
            resultBytes.append(contentsOf: fragment.bytes)

            if !fragment.recordedAnnotations.isEmpty {
                let itemByteCount = fragment.bytes.count
                for recorded in fragment.recordedAnnotations {
                    let clampedEnd = min(recorded.endByteOffset, itemByteCount)
                    let clampedBegin = min(recorded.beginByteOffset, clampedEnd)
                    resultAnnotations.append(
                        SourceFragment.RecordedAnnotation(
                            beginByteOffset: clampedBegin + itemOffset,
                            endByteOffset: clampedEnd + itemOffset,
                            annotation: recorded.annotation
                        )
                    )
                }
            }

            if !fragment.recordedTraces.isEmpty {
                let itemByteCount = fragment.bytes.count
                for recorded in fragment.recordedTraces where recorded.byteOffset < itemByteCount {
                    resultTraces.append(
                        SourceFragment.RecordedTrace(
                            byteOffset: recorded.byteOffset + itemOffset,
                            indentBytes: recorded.indentBytes,
                            commentBytes: recorded.commentBytes
                        )
                    )
                }
            }

            emittedItemCount += 1
        }

        guard emittedItemCount > 0 else {
            return SourceFragment()
        }

        if !trailingBytes.isEmpty {
            resultBytes.append(contentsOf: trailingBytes)
        }

        return SourceFragment(
            bytes: resultBytes,
            recordedAnnotations: resultAnnotations,
            recordedTraces: resultTraces
        )
    }

    private func makeFragment() -> SourceFragment {
        let annotations = (annotationCollector as? FragmentAnnotationCollector)?.annotations ?? []
        return SourceFragment(
            bytes: buffer,
            recordedAnnotations: annotations,
            recordedTraces: capturedTraces ?? []
        )
    }

    // MARK: - Emission

    /// Emits a single blank line.
    public mutating func emit(
        fileID: String = #fileID,
        line: UInt = #line
    ) {
        let savedTrace = pendingCodegenTrace
        if options.enableCodegenTrace && atLineStart {
            pendingCodegenTrace = PendingCodegenTrace(
                commentBytes: Array("// @\(fileID):\(line)\n".utf8),
                outerPendingCount: pendingSubstitutions.count,
                indentByteCount: baseIndentBytes.count
            )
        }
        flushPendingSubstitutions(firstByteIsNewline: true)
        if pendingCodegenTrace != nil {
            pendingCodegenTrace = savedTrace
        }
        buffer.append(Self.newlineByte)
        atLineStart = true
    }

    /// Emits a template evaluated against the printer's current `environment`.
    public mutating func emit(
        _ template: SourceTemplate<SourceEnvironment>,
        terminator: String = "\n",
        fileID: String = #fileID,
        line: UInt = #line
    ) {
        emitTemplate(
            template,
            with: environment,
            terminator: terminator,
            emitTrace: true,
            fileID: fileID,
            line: line
        )
    }

    /// Emits a template constructed with a `ParameterProxy<SourceEnvironment>`.
    public mutating func emit(
        terminator: String = "\n",
        fileID: String = #fileID,
        line: UInt = #line,
        _ build: (ParameterProxy<SourceEnvironment>) -> SourceTemplate<SourceEnvironment>
    ) {
        let template = build(ParameterProxy<SourceEnvironment>())
        emitTemplate(
            template,
            with: environment,
            terminator: terminator,
            emitTrace: true,
            fileID: fileID,
            line: line
        )
    }

    /// Emits a template constructed with a `ParameterProxy<Context>` bound to `context`.
    public mutating func emit<Context>(
        with context: Context,
        terminator: String = "\n",
        fileID: String = #fileID,
        line: UInt = #line,
        _ build: (ParameterProxy<Context>) -> SourceTemplate<Context>
    ) {
        let template = build(ParameterProxy<Context>())
        emitTemplate(
            template,
            with: context,
            terminator: terminator,
            emitTrace: true,
            fileID: fileID,
            line: line
        )
    }

    /// Emits a reusable `SourceTemplate<Context>` bound to `context`.
    public mutating func emit<Context>(
        _ template: SourceTemplate<Context>,
        with context: Context,
        terminator: String = "\n",
        fileID: String = #fileID,
        line: UInt = #line
    ) {
        emitTemplate(
            template,
            with: context,
            terminator: terminator,
            emitTrace: true,
            fileID: fileID,
            line: line
        )
    }

    /// Appends `text` verbatim to the output buffer without indentation, space elision, comment stripping, or automatic
    /// newline termination.
    public mutating func emitRaw(_ text: String) {
        guard !text.isEmpty else { return }
        if !pendingSubstitutions.isEmpty {
            flushPendingSubstitutionsForRaw()
        }
        buffer.append(contentsOf: text.utf8)
        atLineStart = (buffer.last == Self.newlineByte)
    }

    // MARK: - Internal Emission Engine

    internal mutating func emitList<S: Sequence>(
        _ items: S,
        style: ListStyle,
        body: (inout SourcePrinter, S.Element) throws -> Void
    ) rethrows {
        let fragment = try captureList(items, style: style, body: body)
        fragment.emitSource(into: &self)
    }

    internal mutating func emitTemplate<Context>(
        _ template: SourceTemplate<Context>,
        with context: Context,
        terminator: String,
        emitTrace: Bool,
        fileID: String = #fileID,
        line: UInt = #line
    ) {
        let savedTrace = pendingCodegenTrace
        let installedTrace: Bool
        if emitTrace && options.enableCodegenTrace && atLineStart {
            pendingCodegenTrace = PendingCodegenTrace(
                commentBytes: Array("// @\(fileID):\(line)\n".utf8),
                outerPendingCount: pendingSubstitutions.count,
                indentByteCount: baseIndentBytes.count
            )
            installedTrace = true
        } else {
            installedTrace = false
        }
        defer {
            if installedTrace && pendingCodegenTrace != nil {
                pendingCodegenTrace = savedTrace
            }
        }

        let lines = template.lines
        let ignoredPrefix = options.ignoredCommentPrefix.flatMap { $0.isEmpty ? nil : $0 }

        for lineIndex in lines.indices {
            let isLastLine = (lineIndex == lines.count - 1)
            let lineTerminator = isLastLine ? terminator : "\n"
            emitTemplateLine(
                lines[lineIndex],
                with: context,
                lineTerminator: lineTerminator,
                ignoredCommentPrefix: ignoredPrefix
            )
        }
    }

    private mutating func emitTemplateLine<Context>(
        _ line: SourceTemplate<Context>.TemplateLine,
        with context: Context,
        lineTerminator: String,
        ignoredCommentPrefix: String?
    ) {
        let resolvedParts: [SourceTemplate<Context>.LinePart]
        let hadIgnoredComment: Bool

        if let ignoredPrefix = ignoredCommentPrefix {
            (resolvedParts, hadIgnoredComment) = stripIgnoredComments(from: line.parts, prefix: ignoredPrefix)
        } else {
            resolvedParts = line.parts
            hadIgnoredComment = false
        }

        // Extract leading indentation (ASCII spaces and tabs) from the start of the line.
        let (leadingIndent, contentParts) = extractLeadingIndent(from: resolvedParts)

        var hasSubstitutions = false
        var hasNonWhitespaceLiteral = false
        var hadRawSubstitution = false
        for part in contentParts {
            switch part {
            case .literal(let text):
                if !isASCIIHorizontalWhitespace(text) {
                    hasNonWhitespaceLiteral = true
                }
            case .substitution(let sub):
                hasSubstitutions = true
                if sub.isRaw {
                    hadRawSubstitution = true
                }
            }
        }

        // Comment-only line (for example, `  //~ template note`) is stripped completely at line start;
        // mid-line (after `terminator: ""`), preserve its `lineTerminator` so lines are not fused.
        if hadIgnoredComment && !hasSubstitutions && !hasNonWhitespaceLiteral {
            if atLineStart {
                return
            }
            if !lineTerminator.isEmpty {
                let firstIsNewline = (lineTerminator.utf8.first == Self.newlineByte)
                flushPendingSubstitutions(firstByteIsNewline: firstIsNewline)
                buffer.append(contentsOf: lineTerminator.utf8)
                atLineStart = (buffer.last == Self.newlineByte)
            }
            return
        }

        // Explicit blank line (no substitutions and no non-whitespace literal text).
        // Preserve leading whitespace when emitting mid-line or without a newline terminator
        // (for example, `return\(if: hasVal, " ")\(val)` or `emit(" ", terminator: "")`).
        if !hasSubstitutions && !hasNonWhitespaceLiteral {
            if atLineStart && (leadingIndent.isEmpty || lineTerminator == "\n") {
                if !lineTerminator.isEmpty {
                    let firstIsNewline = (lineTerminator.utf8.first == Self.newlineByte)
                    flushPendingSubstitutions(firstByteIsNewline: firstIsNewline)
                    buffer.append(contentsOf: lineTerminator.utf8)
                    atLineStart = (buffer.last == Self.newlineByte)
                }
                return
            }

            if !leadingIndent.isEmpty {
                flushPendingSubstitutions(firstByteIsNewline: false)
                if atLineStart {
                    buffer.append(contentsOf: baseIndentBytes)
                    atLineStart = false
                }
                buffer.append(contentsOf: leadingIndent.utf8)
            }
            if !lineTerminator.isEmpty {
                let firstIsNewline = (lineTerminator.utf8.first == Self.newlineByte)
                flushPendingSubstitutions(firstByteIsNewline: firstIsNewline)
                buffer.append(contentsOf: lineTerminator.utf8)
                atLineStart = (buffer.last == Self.newlineByte)
            }
            return
        }

        let isInterpolationOnly = hasSubstitutions && !hasNonWhitespaceLiteral
        let savedAtLineStart = atLineStart
        let lineStartBufferOffset = buffer.count
        let hadPendingSubstitutions = !pendingSubstitutions.isEmpty
        let savedPendingStates: [(prefixFlushed: Bool, contentStartOffset: Int?)] =
            hadPendingSubstitutions
            ? pendingSubstitutions.map { ($0.prefixFlushed, $0.contentStartOffset) }
            : []
        let savedPendingTrace = pendingCodegenTrace
        let savedCapturedTracesCount = capturedTraces?.count ?? 0

        // When starting mid-line (e.g. after `emit(..., terminator: "")`), leading spaces
        // in line 0 are inline text rather than line-start indentation for continuation lines.
        let inlineLeadingBytes: [UInt8] = savedAtLineStart ? [] : Array(leadingIndent.utf8)
        let lineIndentBytes: [UInt8] = savedAtLineStart ? Array(leadingIndent.utf8) : []

        var emittedAnyContentOnLine = !savedAtLineStart
        var anySubstitutionEmittedBytes = false
        var elideNextLeadingSpace = false
        var pendingSpaceTrimFromEmptyTrailingSub = false
        var lastEmittedWasLiteralSpace = false

        if !inlineLeadingBytes.isEmpty {
            flushPendingSubstitutions(firstByteIsNewline: false)
            buffer.append(contentsOf: inlineLeadingBytes)
            lastEmittedWasLiteralSpace = (inlineLeadingBytes.last == Self.spaceByte)
        }

        for part in contentParts {
            switch part {
            case .literal(let rawText):
                var text = rawText[...]
                if elideNextLeadingSpace {
                    if text.utf8.first == Self.spaceByte {
                        text = text.dropFirst()
                    }
                    elideNextLeadingSpace = false
                }
                pendingSpaceTrimFromEmptyTrailingSub = false
                guard !text.isEmpty else { continue }

                if atLineStart {
                    let savedBaseCount = baseIndentBytes.count
                    baseIndentBytes.append(contentsOf: lineIndentBytes)
                    flushPendingSubstitutions(firstByteIsNewline: false)
                    if atLineStart {
                        buffer.append(contentsOf: baseIndentBytes)
                        atLineStart = false
                    }
                    if baseIndentBytes.count > savedBaseCount {
                        baseIndentBytes.removeSubrange(savedBaseCount...)
                    }
                } else {
                    flushPendingSubstitutions(firstByteIsNewline: false)
                }

                buffer.append(contentsOf: text.utf8)
                emittedAnyContentOnLine = true
                lastEmittedWasLiteralSpace = (text.utf8.last == Self.spaceByte)

            case .substitution(let sub):
                let inBlockPosition = !emittedAnyContentOnLine && atLineStart
                let savedBaseIndentCount = baseIndentBytes.count
                baseIndentBytes.append(contentsOf: lineIndentBytes)

                let emitted = emitSubstitution(sub, with: context)

                if baseIndentBytes.count > savedBaseIndentCount {
                    baseIndentBytes.removeSubrange(savedBaseIndentCount...)
                }

                if emitted {
                    anySubstitutionEmittedBytes = true
                    emittedAnyContentOnLine = true
                    elideNextLeadingSpace = false
                    pendingSpaceTrimFromEmptyTrailingSub = false
                    lastEmittedWasLiteralSpace = false
                } else {
                    if sub.isRaw {
                        // Opt out of automatic space elision and prevent trimming prior literal space.
                        elideNextLeadingSpace = false
                        pendingSpaceTrimFromEmptyTrailingSub = false
                        lastEmittedWasLiteralSpace = false
                    } else if inBlockPosition {
                        // Rule 1: empty substitution at line start elides one leading space
                        // on the next literal (and chains across consecutive empty modifiers).
                        elideNextLeadingSpace = true
                    } else if lastEmittedWasLiteralSpace {
                        // Rules 2 & 3: mid-line collapses double space; line-end trims trailing space.
                        elideNextLeadingSpace = true
                        pendingSpaceTrimFromEmptyTrailingSub = true
                    }
                }
            }
        }

        // Empty interpolation-only line elision (Rule 2 of Blank-Line Semantics).
        if isInterpolationOnly && !anySubstitutionEmittedBytes && !hadRawSubstitution {
            if buffer.count > lineStartBufferOffset {
                buffer.removeSubrange(lineStartBufferOffset...)
            }
            if hadPendingSubstitutions {
                for index in savedPendingStates.indices where index < pendingSubstitutions.count {
                    pendingSubstitutions[index].prefixFlushed = savedPendingStates[index].prefixFlushed
                    pendingSubstitutions[index].contentStartOffset = savedPendingStates[index].contentStartOffset
                }
            }
            pendingCodegenTrace = savedPendingTrace
            if let count = capturedTraces?.count, count > savedCapturedTracesCount {
                capturedTraces?.removeSubrange(savedCapturedTracesCount...)
            }
            atLineStart = savedAtLineStart
            if savedAtLineStart {
                return
            }
            if !lineTerminator.isEmpty {
                let firstIsNewline = (lineTerminator.utf8.first == Self.newlineByte)
                flushPendingSubstitutions(firstByteIsNewline: firstIsNewline)
                buffer.append(contentsOf: lineTerminator.utf8)
                atLineStart = (buffer.last == Self.newlineByte)
            }
            return
        }

        // Rule 3 of Space Elision: trim trailing space before an empty substitution at line end.
        if pendingSpaceTrimFromEmptyTrailingSub && lastEmittedWasLiteralSpace && buffer.last == Self.spaceByte {
            buffer.removeLast()
        }

        // Suppress redundant `\n` when the line ended with an embedded block/fragment that
        // already terminated with `\n` (Rule 3 of Blank-Line Semantics).
        if lineTerminator == "\n" && emittedAnyContentOnLine && atLineStart {
            return
        }

        if !lineTerminator.isEmpty {
            let firstIsNewline = (lineTerminator.utf8.first == Self.newlineByte)
            flushPendingSubstitutions(firstByteIsNewline: firstIsNewline)
            buffer.append(contentsOf: lineTerminator.utf8)
            atLineStart = (buffer.last == Self.newlineByte)
        }
    }

    private mutating func emitSubstitution<Context>(
        _ sub: SourceTemplate<Context>.Substitution,
        with context: Context
    ) -> Bool {
        let annotation: SourceAnnotation?
        if annotationCollector != nil, let resolver = sub.annotationResolver {
            annotation = resolver(context)
        } else {
            annotation = nil
        }

        let needsTracking = !sub.prefix.isEmpty || !sub.suffix.isEmpty || annotation != nil
        guard needsTracking else {
            let beforeCount = buffer.count
            sub.emit(context, &self)
            return buffer.count > beforeCount
        }

        let pendingIndex = pendingSubstitutions.count
        pendingSubstitutions.append(
            PendingSubstitution(
                prefixBytes: Array(sub.prefix.utf8),
                contentStartOffset: nil
            )
        )

        sub.emit(context, &self)

        let entry = pendingSubstitutions.remove(at: pendingIndex)
        guard let contentStartOffset = entry.contentStartOffset else {
            return false
        }

        let contentEndOffset = buffer.count
        if let annotation, contentEndOffset > contentStartOffset {
            annotationCollector?.addAnnotation(
                beginByteOffset: contentStartOffset,
                endByteOffset: contentEndOffset,
                annotation: annotation
            )
        }

        if !sub.suffix.isEmpty {
            writeIndentedBytesRaw(sub.suffix.utf8)
        }

        return true
    }

    // MARK: - Low-Level Byte Writers & Fragment Splicing

    internal mutating func writeIndentedBytes<C: Collection>(_ bytes: C) where C.Element == UInt8 {
        guard let firstByte = bytes.first else { return }
        flushPendingSubstitutions(firstByteIsNewline: firstByte == Self.newlineByte)
        writeIndentedBytesRaw(bytes)
    }

    private mutating func writeIndentedBytesRaw<C: Collection>(_ bytes: C) where C.Element == UInt8 {
        var cursor = bytes.startIndex
        let end = bytes.endIndex
        while cursor < end {
            if bytes[cursor] == Self.newlineByte {
                buffer.append(Self.newlineByte)
                atLineStart = true
                cursor = bytes.index(after: cursor)
                continue
            }
            if atLineStart {
                buffer.append(contentsOf: baseIndentBytes)
                atLineStart = false
            }
            var lineEnd = bytes.index(after: cursor)
            while lineEnd < end && bytes[lineEnd] != Self.newlineByte {
                lineEnd = bytes.index(after: lineEnd)
            }
            buffer.append(contentsOf: bytes[cursor..<lineEnd])
            cursor = lineEnd
        }
    }

    internal mutating func spliceFragment(_ fragment: SourceFragment) {
        let bytes = fragment.bytes
        guard let firstByte = bytes.first else { return }

        flushPendingSubstitutions(firstByteIsNewline: firstByte == Self.newlineByte)

        let trackAnnotations = annotationCollector != nil && !fragment.recordedAnnotations.isEmpty
        var lineOffsets: [(fragStart: Int, shift: Int)] = []
        let traces = fragment.recordedTraces
        var traceIndex = 0

        var cursor = 0
        let count = bytes.count
        while cursor < count {
            while traceIndex < traces.count && traces[traceIndex].byteOffset < cursor {
                traceIndex += 1
            }
            while traceIndex < traces.count && traces[traceIndex].byteOffset == cursor {
                let trace = traces[traceIndex]
                traceIndex += 1
                if atLineStart {
                    if capturedTraces != nil {
                        var combinedIndent = baseIndentBytes
                        combinedIndent.append(contentsOf: trace.indentBytes)
                        capturedTraces?.append(
                            SourceFragment.RecordedTrace(
                                byteOffset: buffer.count,
                                indentBytes: combinedIndent,
                                commentBytes: trace.commentBytes
                            )
                        )
                    } else {
                        buffer.append(contentsOf: baseIndentBytes)
                        buffer.append(contentsOf: trace.indentBytes)
                        buffer.append(contentsOf: trace.commentBytes)
                        atLineStart = true
                    }
                }
            }

            if bytes[cursor] == Self.newlineByte {
                if trackAnnotations {
                    lineOffsets.append((fragStart: cursor, shift: buffer.count - cursor))
                }
                buffer.append(Self.newlineByte)
                atLineStart = true
                cursor += 1
                continue
            }

            if atLineStart {
                buffer.append(contentsOf: baseIndentBytes)
                atLineStart = false
            }

            if trackAnnotations {
                lineOffsets.append((fragStart: cursor, shift: buffer.count - cursor))
            }

            var lineEnd = cursor + 1
            while lineEnd < count && bytes[lineEnd] != Self.newlineByte {
                lineEnd += 1
            }
            if lineEnd < count && bytes[lineEnd] == Self.newlineByte {
                lineEnd += 1
                buffer.append(contentsOf: bytes[cursor..<lineEnd])
                atLineStart = true
            } else {
                buffer.append(contentsOf: bytes[cursor..<lineEnd])
            }
            cursor = lineEnd
        }

        guard trackAnnotations, !lineOffsets.isEmpty else { return }

        for recorded in fragment.recordedAnnotations {
            let mappedBegin = Self.mapFragmentOffset(
                recorded.beginByteOffset,
                isEnd: false,
                lineOffsets: lineOffsets
            )
            let mappedEnd = Self.mapFragmentOffset(
                recorded.endByteOffset,
                isEnd: true,
                lineOffsets: lineOffsets
            )
            if mappedEnd > mappedBegin {
                annotationCollector?.addAnnotation(
                    beginByteOffset: mappedBegin,
                    endByteOffset: mappedEnd,
                    annotation: recorded.annotation
                )
            }
        }
    }

    private static func mapFragmentOffset(
        _ offset: Int,
        isEnd: Bool,
        lineOffsets: [(fragStart: Int, shift: Int)]
    ) -> Int {
        // Binary search for the last line whose fragStart <= offset (or < offset for non-zero end).
        var low = 0
        var high = lineOffsets.count - 1
        var best = 0
        while low <= high {
            let mid = low + (high - low) / 2
            let matches =
                isEnd && offset > 0 ? (lineOffsets[mid].fragStart < offset) : (lineOffsets[mid].fragStart <= offset)
            if matches {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return offset + lineOffsets[best].shift
    }

    private mutating func flushPendingSubstitutions(firstByteIsNewline: Bool) {
        if let trace = pendingCodegenTrace {
            let outerCount = min(trace.outerPendingCount, pendingSubstitutions.count)
            for index in 0..<outerCount {
                if !pendingSubstitutions[index].prefixFlushed {
                    if !pendingSubstitutions[index].prefixBytes.isEmpty {
                        let prefix = pendingSubstitutions[index].prefixBytes
                        writeIndentedBytesRaw(prefix)
                    }
                    pendingSubstitutions[index].prefixFlushed = true
                    if !atLineStart {
                        pendingSubstitutions[index].contentStartOffset = buffer.count
                    }
                }
            }
            pendingCodegenTrace = nil
            if atLineStart {
                let indentCount = min(trace.indentByteCount, baseIndentBytes.count)
                if capturedTraces != nil {
                    capturedTraces?.append(
                        SourceFragment.RecordedTrace(
                            byteOffset: buffer.count,
                            indentBytes: Array(baseIndentBytes[..<indentCount]),
                            commentBytes: trace.commentBytes
                        )
                    )
                } else {
                    buffer.append(contentsOf: baseIndentBytes[..<indentCount])
                    buffer.append(contentsOf: trace.commentBytes)
                    atLineStart = true
                }
            }
        }

        guard !pendingSubstitutions.isEmpty else { return }
        for index in pendingSubstitutions.indices {
            if pendingSubstitutions[index].contentStartOffset == nil {
                if !pendingSubstitutions[index].prefixFlushed {
                    if !pendingSubstitutions[index].prefixBytes.isEmpty {
                        let prefix = pendingSubstitutions[index].prefixBytes
                        writeIndentedBytesRaw(prefix)
                    }
                    pendingSubstitutions[index].prefixFlushed = true
                }
                if atLineStart && !firstByteIsNewline {
                    buffer.append(contentsOf: baseIndentBytes)
                    atLineStart = false
                }
                pendingSubstitutions[index].contentStartOffset = buffer.count
            }
        }
    }

    private mutating func flushPendingSubstitutionsForRaw() {
        pendingCodegenTrace = nil
        for index in pendingSubstitutions.indices {
            if pendingSubstitutions[index].contentStartOffset == nil {
                if !pendingSubstitutions[index].prefixFlushed {
                    if !pendingSubstitutions[index].prefixBytes.isEmpty {
                        let prefix = pendingSubstitutions[index].prefixBytes
                        writeIndentedBytesRaw(prefix)
                    }
                    pendingSubstitutions[index].prefixFlushed = true
                }
                pendingSubstitutions[index].contentStartOffset = buffer.count
            }
        }
    }

    // MARK: - Template Line Helpers

    private func stripIgnoredComments<Context>(
        from parts: [SourceTemplate<Context>.LinePart],
        prefix: String
    ) -> ([SourceTemplate<Context>.LinePart], Bool) {
        var result: [SourceTemplate<Context>.LinePart] = []
        result.reserveCapacity(parts.count)

        for part in parts {
            switch part {
            case .literal(let text):
                if let range = text.range(of: prefix) {
                    var before = text[..<range.lowerBound]
                    while let last = before.utf8.last, last == Self.spaceByte || last == 0x09 {
                        before = before.dropLast()
                    }
                    if !before.isEmpty {
                        result.append(.literal(String(before)))
                    }
                    return (result, true)
                }
                result.append(.literal(text))
            case .substitution:
                result.append(part)
            }
        }
        return (result, false)
    }

    private func extractLeadingIndent<Context>(
        from parts: [SourceTemplate<Context>.LinePart]
    ) -> (String, [SourceTemplate<Context>.LinePart]) {
        guard case .literal(let firstText) = parts.first else {
            return ("", parts)
        }
        var splitIndex = firstText.startIndex
        while splitIndex < firstText.endIndex {
            let char = firstText[splitIndex]
            if char == " " || char == "\t" {
                splitIndex = firstText.index(after: splitIndex)
            } else {
                break
            }
        }
        guard splitIndex > firstText.startIndex else {
            return ("", parts)
        }
        let indent = String(firstText[..<splitIndex])
        var remaining = parts
        if splitIndex == firstText.endIndex {
            remaining.removeFirst()
        } else {
            remaining[0] = .literal(String(firstText[splitIndex...]))
        }
        return (indent, remaining)
    }

    private func isASCIIHorizontalWhitespace(_ text: String) -> Bool {
        for byte in text.utf8 {
            if byte != Self.spaceByte && byte != 0x09 {
                return false
            }
        }
        return true
    }
}
