// Tests/SwiftProtobufPluginLibraryTests/Test_SourcePrinter.swift - Test SourcePrinter
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Unit tests for `SourcePrinter`, `SourceTemplate`, `SourceEnvironment`, `ParameterProxy`, `ListStyle`, and
/// `SourceAnnotation` / `GeneratedCodeInfoAnnotationCollector`.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary
import Testing

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(Darwin)
import Darwin
#endif

private struct VisibilityKey: SourceVariableKey {
    static let defaultValue: String = ""
}

private struct ProtobufPrefixKey: SourceVariableKey {
    static let defaultValue: String = "DefaultPrefix."
}

private struct OptionalTagKey: SourceVariableKey {
    static let defaultValue: String? = "defaultTag"
}

extension SourceEnvironment {
    fileprivate var visibility: String {
        get { self[VisibilityKey.self] }
        set { self[VisibilityKey.self] = newValue }
    }

    fileprivate var pb: String {
        get { self[ProtobufPrefixKey.self] }
        set { self[ProtobufPrefixKey.self] = newValue }
    }

    fileprivate var optionalTag: String? {
        get { self[OptionalTagKey.self] }
        set { self[OptionalTagKey.self] = newValue }
    }
}

/// Intentionally non-`Sendable` class mirroring `protoc-gen-swift` generator classes to verify that
/// `static let SourceTemplate<NonSendableContext>` compiles cleanly under Swift 6.
private final class NonSendableFieldContext {
    let comments: String
    let swiftName: String
    let swiftType: String
    let storedProperty: String
    let defaultValue: String?
    let isMap: Bool
    let traitsType: String
    let conformances: [String]
    let fieldAnnotation: SourceAnnotation
    let clearAnnotation: SourceAnnotation?

    init(
        comments: String = "",
        swiftName: String,
        swiftType: String,
        storedProperty: String,
        defaultValue: String? = nil,
        isMap: Bool = false,
        traitsType: String = "",
        conformances: [String] = [],
        fieldAnnotation: SourceAnnotation,
        clearAnnotation: SourceAnnotation? = nil
    ) {
        self.comments = comments
        self.swiftName = swiftName
        self.swiftType = swiftType
        self.storedProperty = storedProperty
        self.defaultValue = defaultValue
        self.isMap = isMap
        self.traitsType = traitsType
        self.conformances = conformances
        self.fieldAnnotation = fieldAnnotation
        self.clearAnnotation = clearAnnotation
    }
}

private struct CustomKeyword: SourceRepresentable, Sendable {
    let text: String

    func emitSource(into printer: inout SourcePrinter) {
        printer.emit("\(text)", terminator: "")
    }
}

private struct RecordingAnnotationCollector: SourceAnnotationCollector, Sendable {
    struct Entry: Equatable, Sendable {
        let begin: Int
        let end: Int
        let annotation: SourceAnnotation
    }

    var entries: [Entry] = []

    mutating func addAnnotation(
        beginByteOffset: Int,
        endByteOffset: Int,
        annotation: SourceAnnotation
    ) {
        entries.append(Entry(begin: beginByteOffset, end: endByteOffset, annotation: annotation))
    }
}

private enum TestSampleError: Error, Equatable {
    case intentional
}

/// Serialized because `codegenTraceOptionAndEnvFallback` mutates the process-wide `PROTOC_CODEGEN_TRACE` environment
/// variable read by `SourcePrinter.init()`.
@Suite(.serialized)
struct SourcePrinterTests {
    private static let reusableFieldTemplate = SourceTemplate<NonSendableFieldContext> { v in
        """
        \(v.comments)
        \(v.env.visibility) var \(v.swiftName, annotatedWith: v.fieldAnnotation): \(v.swiftType) {
          get { \(v.storedProperty)\(v.defaultValue, prefix: " ?? ") }
          set { _uniqueStorage().\(v.swiftName) = newValue }
        }
        \(if: v.isMap, "typealias Traits = \(v.traitsType)")
        \(v.conformances, style: .commaSeparated, prefix: "// Conformances: ")
        """
    }

    private static let reusableClearTemplate = SourceTemplate<NonSendableFieldContext> { v in
        """
        \(v.env.visibility) mutating func clear\(v.swiftName, annotatedWith: v.clearAnnotation)() {}
        """
    }

    private static let reusableEachTemplate = SourceTemplate<NonSendableFieldContext> { v in
        """
        [\(each: v.conformances, style: .commaSeparated, body: { _, p, item in
          p.emit("\(item).self", terminator: "")
        })]
        """
    }

    private func sliceUTF8(
        _ string: String,
        begin: Int,
        end: Int,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> String {
        let bytes = Array(string.utf8)
        try #require(begin >= 0, sourceLocation: sourceLocation)
        try #require(begin <= end, sourceLocation: sourceLocation)
        try #require(end <= bytes.count, sourceLocation: sourceLocation)
        return String(decoding: bytes[begin..<end], as: UTF8.self)
    }

    private func assertSendable<T: Sendable>(_: T) {}

    // MARK: - Basic emission, terminators, raw, representables

    @Test func emptyAndBasicEmit() {
        var p = SourcePrinter()
        #expect(p.isEmpty)
        #expect(p.content == "")

        p.emit("let x = 1")
        #expect(!p.isEmpty)
        #expect(p.content == "let x = 1\n")

        p.emit()
        p.emit("let y = 2")
        #expect(p.content == "let x = 1\n\nlet y = 2\n")
    }

    @Test func terminatorsAndEmitRaw() {
        var p = SourcePrinter()
        p.emit("let a", terminator: "")
        p.emit(" = 1")
        #expect(p.content == "let a = 1\n")

        p.indented { p in
            p.emitRaw("RAW_UNINDENTED\n")
            p.emit("indentedLine")
        }
        #expect(p.content == "let a = 1\nRAW_UNINDENTED\n  indentedLine\n")

        var p2 = SourcePrinter()
        p2.emitRaw("")
        #expect(p2.isEmpty)
        p2.emitRaw("hello")
        p2.emit(" world", terminator: ";\n")
        #expect(p2.content == "hello world;\n")
    }

    @Test func standardSourceRepresentableConformances() {
        var p = SourcePrinter()
        let full = "hello_world"
        let sub: Substring = full.dropFirst(6)
        let i: Int = -1
        let i32: Int32 = -32
        let i64: Int64 = -64
        let u: UInt = 1
        let u32: UInt32 = 32
        let u64: UInt64 = 64
        let someVal: String? = "present"
        let nilVal: String? = nil
        let custom = CustomKeyword(text: "nonisolated")
        let block = SourceBlock { p in
            p.emit("blockLine")
        }

        p.emit(
            """
            sub=\(sub)
            ints=\(i),\(i32),\(i64),\(u),\(u32),\(u64)
            opt=\(someVal) nil=\(nilVal)
            \(custom) struct S {
              \(block)
            }
            """
        )

        #expect(
            p.content
                == """
                sub=world
                ints=-1,-32,-64,1,32,64
                opt=present nil=
                nonisolated struct S {
                  blockLine
                }

                """
        )
    }

    // MARK: - Indentation & nesting

    @Test func indentedScopingAndCustomSingleIndent() {
        var p = SourcePrinter(options: SourcePrinter.Options(singleIndent: "    "))
        p.emit("struct Foo {")
        p.indented { p in
            p.emit("var a: Int")
            p.indented(2) { p in
                p.emit("var deep: Int")
            }
            p.emit("var b: Int")
        }
        p.emit("}")

        #expect(
            p.content
                == """
                struct Foo {
                    var a: Int
                            var deep: Int
                    var b: Int
                }

                """
        )
    }

    @Test func indentedRestoresOnThrow() {
        var p = SourcePrinter()
        p.emit("before")
        #expect(throws: TestSampleError.intentional) {
            try p.indented { p in
                p.emit("inside")
                throw TestSampleError.intentional
            }
        }
        p.emit("after")
        #expect(p.content == "before\n  inside\nafter\n")
    }

    @Test func multiLineSubstitutionsBlockVsMidLine() {
        var p = SourcePrinter()
        let multiLineString = "line1\n\nline3"
        let frag = p.capture { p in
            p.emit(
                """
                Foo(
                  a: 1
                )
                """
            )
        }

        p.indented { p in
            p.emit(
                """
                // Block position:
                  \(multiLineString)
                // Mid-line position:
                let x = \(frag)
                """
            )
        }

        // Verify blank line in multiLineString has zero trailing spaces.
        #expect(
            p.content
                == "  // Block position:\n"
                + "    line1\n"
                + "\n"
                + "    line3\n"
                + "  // Mid-line position:\n"
                + "  let x = Foo(\n"
                + "    a: 1\n"
                + "  )\n"
        )
    }

    @Test func captureIsNonMutatingAndAlwaysReindentsAccurately() {
        var p = SourcePrinter()
        p.environment.visibility = "public"
        p.emit("outer")

        let fragment = p.indented { p in
            p.capture { child in
                child.emit { v in
                    """
                    \(v.visibility) func helper() {
                      return
                    }
                    """
                }
            }
        }

        // Fragment was recorded at relative indent 0 even though captured inside `indented`.
        #expect(fragment.content == "public func helper() {\n  return\n}\n")
        #expect(!fragment.isEmpty)

        // Splicing at indent level 0 and indent level 2 both indent accurately.
        p.emit("\(fragment)")
        p.indented(2) { p in
            p.emit("\(fragment)")
        }

        #expect(
            p.content
                == """
                outer
                public func helper() {
                  return
                }
                    public func helper() {
                      return
                    }

                """
        )
    }

    // MARK: - Typed Environment, ParameterProxy, KeyPath, Zero Overload Ambiguity

    @Test func environmentScopingAndThrowRestoration() {
        var p = SourcePrinter()
        #expect(p.environment.visibility == "")
        #expect(p.environment.pb == "DefaultPrefix.")
        #expect(p.environment.optionalTag == "defaultTag")

        p.withEnvironment { env in
            env.visibility = "public"
            env.pb = ""
            env.optionalTag = nil
        } body: { p in
            #expect(p.environment.visibility == "public")
            #expect(p.environment.pb == "")
            // Explicitly setting an optional key to nil must override a non-nil defaultValue.
            #expect(p.environment.optionalTag == nil)

            p.emit { v in
                "\(v.visibility) var unknownFields = \(v.pb)UnknownStorage() // tag:\(v.optionalTag)"
            }

            #expect(throws: TestSampleError.intentional) {
                try p.withEnvironment { env in
                    env.visibility = "package"
                } body: { p in
                    p.emit { v in "\(v.visibility) var inner = 1" }
                    throw TestSampleError.intentional
                }
            }

            // Restored to outer scope after inner throw.
            #expect(p.environment.visibility == "public")
        }

        // Restored to initial defaults after outer scope exit.
        #expect(p.environment.visibility == "")
        #expect(p.environment.pb == "DefaultPrefix.")
        #expect(p.environment.optionalTag == "defaultTag")

        #expect(
            p.content
                == """
                public var unknownFields = UnknownStorage() // tag:
                package var inner = 1

                """
        )
    }

    @Test func zeroOverloadAmbiguityWhenContextIsSourceEnvironment() {
        var p = SourcePrinter()
        p.environment.visibility = "public"
        p.environment.pb = "SwiftProtobuf."

        // Style 1: closure with ParameterProxy<SourceEnvironment> using BOTH v.prop and v.env.prop,
        // plus raw:, KeyPath, and direct values in the exact same template.
        p.emit { v in
            """
            \(v.visibility) struct A {}
            \(v.env.visibility) struct B {}
            \(\.visibility) struct C {}
            \(raw: v.visibility) \(raw: v.env.pb)\(raw: \.pb)X
            \(if: true, v.visibility) \(if: true, v.env.pb)Y
            """
        }

        // Style 2: direct emit without closure using raw KeyPaths.
        p.emit(
            """
            \(\.visibility) var unknownFields = \(\.pb)UnknownStorage()
            """
        )

        #expect(
            p.content
                == """
                public struct A {}
                public struct B {}
                public struct C {}
                public SwiftProtobuf.SwiftProtobuf.X
                public SwiftProtobuf.Y
                public var unknownFields = SwiftProtobuf.UnknownStorage()

                """
        )
    }

    @Test func customContextAndReusableStaticTemplate() throws {
        let fieldAnn = SourceAnnotation(sourceFile: "foo.proto", path: [4, 0, 2, 0])
        let clearAnn = SourceAnnotation(sourceFile: "foo.proto", path: [4, 0, 2, 0], semantic: .set)
        let ctx = NonSendableFieldContext(
            comments: "/// The user ID.\n",
            swiftName: "userID",
            swiftType: "Int64",
            storedProperty: "_storage._userID",
            defaultValue: "0",
            isMap: true,
            traitsType: "Int64Traits",
            conformances: ["Sendable", "Hashable"],
            fieldAnnotation: fieldAnn,
            clearAnnotation: clearAnn
        )

        var p = SourcePrinter(annotationCollector: GeneratedCodeInfoAnnotationCollector())
        p.withEnvironment { env in
            env.visibility = "public"
        } body: { p in
            // Style 3: inline parameterized emit(with:)
            p.emit(with: ctx) { v in
                """
                \(v.env.visibility) let fieldName = "\(v.swiftName)"
                """
            }
            // Style 4: reusable static let SourceTemplate<NonSendableFieldContext>
            p.emit(Self.reusableFieldTemplate, with: ctx)
            p.emit(Self.reusableClearTemplate, with: ctx)
            p.emit(Self.reusableEachTemplate, with: ctx)
        }

        #expect(
            p.content
                == """
                public let fieldName = "userID"
                /// The user ID.
                public var userID: Int64 {
                  get { _storage._userID ?? 0 }
                  set { _uniqueStorage().userID = newValue }
                }
                typealias Traits = Int64Traits
                // Conformances: Sendable, Hashable
                public mutating func clearuserID() {}
                [Sendable.self, Hashable.self]

                """
        )

        let collector = try #require(p.annotationCollector as? GeneratedCodeInfoAnnotationCollector)
        let annotations = collector.generatedCodeInfo.annotation
        try #require(annotations.count == 2)
        #expect(try sliceUTF8(p.content, begin: Int(annotations[0].begin), end: Int(annotations[0].end)) == "userID")
        #expect(!annotations[0].hasSemantic)
        #expect(try sliceUTF8(p.content, begin: Int(annotations[1].begin), end: Int(annotations[1].end)) == "userID")
        #expect(annotations[1].semantic == .set)
    }

    // MARK: - Automatic Single-Space Elision, Prefix/Suffix, Conditionals

    @Test func automaticSingleSpaceElisionRules() {
        var p = SourcePrinter()
        let empty = ""
        let vis = "public"
        let iso = "nonisolated"
        let nilStr: String? = nil

        p.emit(
            """
              \(empty) nonisolated struct LineStart
              \(empty) \(empty) struct ChainedLineStart
              \(vis) \(empty) struct ChainedSecondEmpty
              \(empty) \(iso) struct ChainedFirstEmpty
              public \(empty) func midLine()
              public \(empty) \(nilStr) func chainedMidLine()
              struct LineEnd \(empty)
              struct ChainedLineEnd \(empty) \(nilStr)
              struct BeforeBrace \(empty) {
              \(empty)UnknownStorage()
              \(empty)  twoSpacesPreservesOne
              foo( \(empty))
            """
        )

        #expect(
            p.content
                == """
                  nonisolated struct LineStart
                  struct ChainedLineStart
                  public struct ChainedSecondEmpty
                  nonisolated struct ChainedFirstEmpty
                  public func midLine()
                  public func chainedMidLine()
                  struct LineEnd
                  struct ChainedLineEnd
                  struct BeforeBrace {
                  UnknownStorage()
                   twoSpacesPreservesOne
                  foo( )

                """
        )
    }

    @Test func rawOptOutPreservesLiteralSpaces() {
        var p = SourcePrinter()
        let empty = ""

        p.emit(
            """
              \(raw: empty) lineStartKept
            public \(raw: empty) func midLineDoubleSpace()
            trailing \(raw: empty)
            """
        )

        #expect(
            p.content
                == "   lineStartKept\n"
                + "public  func midLineDoubleSpace()\n"
                + "trailing \n"
        )
    }

    @Test func emptySubAfterAnnotatedSpaceEndingSubDoesNotCorruptBytes() throws {
        var p = SourcePrinter(annotationCollector: RecordingAnnotationCollector())
        let ann = SourceAnnotation(sourceFile: "a.proto", path: [1])
        let valueEndingInSpace = "val "
        let empty = ""

        p.emit("x = \(valueEndingInSpace, annotatedWith: ann)\(empty)")
        #expect(p.content == "x = val \n")

        let collector = try #require(p.annotationCollector as? RecordingAnnotationCollector)
        try #require(collector.entries.count == 1)
        let entry = collector.entries[0]
        #expect(try sliceUTF8(p.content, begin: entry.begin, end: entry.end) == "val ")
    }

    @Test func conditionalPrefixSuffixAndAutoclosure() {
        var p = SourcePrinter()
        let present: String? = "0"
        let absent: String? = nil
        var evaluatedWhenFalse = false
        func expensiveValue() -> String {
            evaluatedWhenFalse = true
            return "NEVER"
        }

        let isMap = true
        let notMap = false
        let traitsType = "Traits"

        p.environment.visibility = ""
        p.emit { v in
            """
            get { _x\(present, prefix: " ?? ") }
            get { _y\(absent, prefix: " ?? ") }
            decoder.decode(\(if: isMap, traitsType, prefix: "fieldType: ", suffix: ".self, ")value: &_x)
            decoder.decode(\(if: notMap, expensiveValue(), prefix: "fieldType: ", suffix: ".self, ")value: &_y)
            \(if: true, "\(v.visibility) typealias RawValue = Int")
            \(if: false, "\(v.visibility) typealias Elided = Int")
            optIf=\(if: true, present, prefix: "[")\(if: true, absent, prefix: "[")
            """
        }

        #expect(!evaluatedWhenFalse, "@autoclosure must not evaluate when condition is false")
        #expect(
            p.content
                == """
                get { _x ?? 0 }
                get { _y }
                decoder.decode(fieldType: Traits.self, value: &_x)
                decoder.decode(value: &_y)
                typealias RawValue = Int
                optIf=[0

                """
        )
    }

    @Test func streamingBlockPrefixSuffixOnlyEmittedWhenBlockWrites() {
        var p = SourcePrinter()

        p.emit(
            """
            start
            \(block: { _ in }, prefix: "// empty header\n", suffix: "// empty footer\n")
            \(block: { p in
              let empty: String? = nil
              p.emit("\(empty)")
            }, prefix: "// elided header\n", suffix: "// elided footer\n")
            \(block: { p in
              p.emit("let body = 1")
            }, prefix: "// Header\n", suffix: "// Footer\n")
            end
            """
        )

        #expect(
            p.content
                == """
                start
                // Header
                let body = 1
                // Footer
                end

                """
        )
    }

    // MARK: - Blank-Line and Newline Semantics

    @Test func blankLineAndEmptyLineElisionSemantics() {
        var p = SourcePrinter()
        let empty = ""
        let nilStr: String? = nil
        let emptyFrag = SourceFragment()
        let comments = "/// Doc line 1\n/// Doc line 2\n"
        let blockA = p.capture { $0.emit("func a() {}") }
        let blockB = p.capture { $0.emit("func b() {}") }

        p.indented { p in
            p.emit(
                """

                \(empty)
                \(nilStr)  \(empty)
                \(emptyFrag)
                \(comments)
                struct S {
                  \(blockA)

                  \(blockB)
                }

                """
            )
        }

        #expect(
            p.content
                == "\n"
                + "  /// Doc line 1\n"
                + "  /// Doc line 2\n"
                + "  struct S {\n"
                + "    func a() {}\n"
                + "\n"
                + "    func b() {}\n"
                + "  }\n"
                + "\n"
        )
    }

    // MARK: - Delimited Lists

    @Test func listStylesAndMultiLineItemCommaAttachment() {
        var p = SourcePrinter()
        let inlineItems = ["Int", "", "SwiftProtobuf.Enum", "Swift.CaseIterable"]
        let multiLineItems = [
            p.capture { p in
                p.emit(
                    """
                    Foo(
                      a: 1
                    )
                    """
                )
            },
            SourceFragment(),
            p.capture { p in
                p.emit(
                    """
                    Bar(
                      b: 2
                    )
                    """
                )
            },
        ]

        p.emit(
            """
            enum E: \(inlineItems, style: .commaSeparated) {
              static let items = [
                \(multiLineItems, style: .multilineComma)
              ]
              static let trailing = [
                \(["a", "b"], style: .multilineCommaTrailing)
              ]
              static let custom = [\(inlineItems, separator: " | ")]
            }
            """
        )

        #expect(
            p.content
                == """
                enum E: Int, SwiftProtobuf.Enum, Swift.CaseIterable {
                  static let items = [
                    Foo(
                      a: 1
                    ),
                    Bar(
                      b: 2
                    )
                  ]
                  static let trailing = [
                    a,
                    b,
                  ]
                  static let custom = [Int | SwiftProtobuf.Enum | Swift.CaseIterable]
                }

                """
        )
    }

    @Test func blankLineSeparatedAndEmptyListElision() {
        var p = SourcePrinter()
        let section1 = p.capture { p in
            p.emit(
                """
                func first() {
                  return
                }
                """
            )
        }
        let emptySection = p.capture { _ in }
        let section2 = p.capture { p in
            p.emit("func second() {}")
        }
        let allEmpty = [emptySection, emptySection]

        p.emit(
            """
            extension Foo {
              \([section1, emptySection, section2], style: .blankLineSeparated)
            }
            extension Empty {
              \(allEmpty, style: .blankLineSeparated, prefix: "// has sections\n")
            }
            """
        )

        #expect(
            p.content
                == "extension Foo {\n"
                + "  func first() {\n"
                + "    return\n"
                + "  }\n"
                + "\n"
                + "  func second() {}\n"
                + "}\n"
                + "extension Empty {\n"
                + "}\n"
        )
    }

    @Test func listStyleSkipEmptyFalse() {
        var p = SourcePrinter()
        let style = ListStyle(separator: ",", skipEmpty: false)
        p.emit("[\(["a", "", "c"], style: style)]")
        #expect(p.content == "[a,,c]\n")
    }

    @Test func captureListNonEscapingInoutAndThrows() {
        var p = SourcePrinter()
        p.environment.visibility = "public"
        var visitedCount = 0

        let cases = p.captureList([1, 2, 3], style: .lines) { p, value in
            visitedCount += 1
            if value == 2 { return }
            p.emit { v in
                "// \(v.visibility)\ncase \(value): break"
            }
        }
        #expect(visitedCount == 3)

        p.emit(
            """
            switch x {
            \(cases)
            }
            """
        )
        #expect(
            p.content
                == """
                switch x {
                // public
                case 1: break
                // public
                case 3: break
                }

                """
        )

        #expect(throws: TestSampleError.intentional) {
            try p.captureList([1, 2], style: .lines) { _, value in
                if value == 2 {
                    throw TestSampleError.intentional
                }
            }
        }
    }

    @Test func captureListStripsOnlySingleTrailingNewline() {
        var p = SourcePrinter()
        let items = p.captureList(["first", "second"], style: .lines) { p, name in
            p.emit("let \(name) = 1")
            if name == "first" {
                // Intentional extra trailing newline inside an item must be preserved.
                p.emit()
            }
        }
        #expect(items.content == "let first = 1\n\nlet second = 1")

        p.emit(
            """
            func f() {
              \(items)
            }
            """
        )
        #expect(
            p.content
                == """
                func f() {
                  let first = 1

                  let second = 1
                }

                """
        )

        // Verify a trailing intentional newline on the final item is also preserved.
        let trailingBlank = p.captureList(["a", "b"], style: .lines) { p, name in
            p.emit("\(name)")
            if name == "b" {
                p.emit()
            }
        }
        #expect(trailingBlank.content == "a\nb\n")
    }

    @Test func eachListInterpolation() {
        var p = SourcePrinter()
        let values = [10, 20, 30]
        p.emit(
            """
            let mapped = [
              \(each: values, style: .multilineCommaTrailing, body: { p, value in
                if value == 20 { return }
                p.emit("item_\(value)")
              })
            ]
            let inline = (\(each: values, separator: " + ", body: { p, value in
              p.emit("\(value)")
            }))
            """
        )

        #expect(
            p.content
                == """
                let mapped = [
                  item_10,
                  item_30,
                ]
                let inline = (10 + 20 + 30)

                """
        )
    }

    // MARK: - Diagnostics: Ignored Comments & Codegen Trace

    @Test func ignoredComments() {
        var p = SourcePrinter()
        let runtimeComment = "//~ kept from user proto comment"
        let empty = ""

        p.emit(
            """
            //~ This full-line template comment is stripped completely.
            let a = 1  //~ trailing template comment stripped along with spaces
            // Regular Swift comment is preserved.
            \(runtimeComment)
            \(empty) //~ elided line with comment
            let b = 2 //~ comment hiding \(empty)
            """
        )

        #expect(
            p.content
                == """
                let a = 1
                // Regular Swift comment is preserved.
                //~ kept from user proto comment
                let b = 2

                """
        )

        // Disabled comment stripping preserves `//~` verbatim.
        var pDisabled = SourcePrinter(options: SourcePrinter.Options(ignoredCommentPrefix: nil))
        pDisabled.emit("//~ preserved")
        #expect(pDisabled.content == "//~ preserved\n")

        // Custom prefix.
        var pCustom = SourcePrinter(options: SourcePrinter.Options(ignoredCommentPrefix: "#~"))
        pCustom.emit(
            """
            #~ custom stripped
            let x = 1 #~ trailing custom
            //~ not stripped with custom prefix
            """
        )
        #expect(
            pCustom.content
                == """
                let x = 1
                //~ not stripped with custom prefix

                """
        )
    }

    @Test func codegenTraceOptionAndEnvFallback() {
        var pEnabled = SourcePrinter(options: SourcePrinter.Options(enableCodegenTrace: true))
        #expect(pEnabled.options.enableCodegenTrace == true)
        pEnabled.indented { p in
            p.emit("let x = 1", fileID: "TestMod/Gen.swift", line: 42)
        }
        #expect(
            pEnabled.content
                == """
                  // @TestMod/Gen.swift:42
                  let x = 1

                """
        )

        #if !os(Windows)
        // Save and restore PROTOC_CODEGEN_TRACE cleanly.
        let previousValue = getenv("PROTOC_CODEGEN_TRACE").map { String(cString: $0) }
        defer {
            if let previousValue {
                setenv("PROTOC_CODEGEN_TRACE", previousValue, 1)
            } else {
                unsetenv("PROTOC_CODEGEN_TRACE")
            }
        }

        setenv("PROTOC_CODEGEN_TRACE", "yes", 1)
        #expect(SourcePrinter.Options().enableCodegenTrace == true)
        var pFromEnv = SourcePrinter()
        #expect(pFromEnv.options.enableCodegenTrace == true)
        pFromEnv.emit("let fromEnv = 1", fileID: "Env/Gen.swift", line: 7)
        #expect(pFromEnv.content == "// @Env/Gen.swift:7\nlet fromEnv = 1\n")

        // Explicit `false` forces tracing off even when the environment variable is set.
        var pExplicitOff = SourcePrinter(options: SourcePrinter.Options(enableCodegenTrace: false))
        #expect(pExplicitOff.options.enableCodegenTrace == false)
        pExplicitOff.emit("let off = 1", fileID: "Env/Gen.swift", line: 8)
        #expect(pExplicitOff.content == "let off = 1\n")

        unsetenv("PROTOC_CODEGEN_TRACE")
        #expect(SourcePrinter.Options().enableCodegenTrace == false)
        var pUnset = SourcePrinter()
        #expect(pUnset.options.enableCodegenTrace == false)
        pUnset.emit("let unset = 1", fileID: "Env/Gen.swift", line: 9)
        #expect(pUnset.content == "let unset = 1\n")
        #endif
    }

    // MARK: - Source Annotations & UTF-8 Byte-Offset Accuracy

    @Test func annotationsWithPrefixSuffixLineStartAndMultiByteUTF8() throws {
        var p = SourcePrinter(annotationCollector: GeneratedCodeInfoAnnotationCollector())
        let msgAnn = SourceAnnotation(sourceFile: "emoji.proto", path: [4, 0])
        let fieldAnn = SourceAnnotation(sourceFile: "emoji.proto", path: [4, 0, 2, 0])
        let clearAnn = SourceAnnotation(sourceFile: "emoji.proto", path: [4, 0, 2, 0], semantic: .set)
        let emptyAnn = SourceAnnotation(sourceFile: "emoji.proto", path: [4, 0, 2, 1])
        let lineStartAnn = SourceAnnotation(sourceFile: "emoji.proto", path: [4, 0, 2, 2], semantic: .alias)

        p.indented { p in
            p.emit(
                """
                /// 日本語コメント 🚀 café
                public struct \("MyMessage", annotatedWith: msgAnn) {
                  var \("grüße_🎉", annotatedWith: fieldAnn): String
                  mutating func \("clearName", prefix: "/*set*/ ", suffix: "()", annotatedWith: clearAnn) {}
                  \("leadingSymbol", annotatedWith: lineStartAnn)
                  \("", annotatedWith: emptyAnn)
                }
                """
            )
        }

        let collector = try #require(p.annotationCollector as? GeneratedCodeInfoAnnotationCollector)
        let annotations = collector.generatedCodeInfo.annotation
        try #require(annotations.count == 4, "Empty annotated substitution must not emit an annotation")

        #expect(
            try sliceUTF8(p.content, begin: Int(annotations[0].begin), end: Int(annotations[0].end)) == "MyMessage"
        )
        #expect(annotations[0].sourceFile == "emoji.proto")
        #expect(annotations[0].path == [4, 0])
        #expect(!annotations[0].hasSemantic)

        #expect(
            try sliceUTF8(p.content, begin: Int(annotations[1].begin), end: Int(annotations[1].end)) == "grüße_🎉"
        )

        // Prefix and suffix must be excluded from the recorded span.
        #expect(
            try sliceUTF8(p.content, begin: Int(annotations[2].begin), end: Int(annotations[2].end)) == "clearName"
        )
        #expect(annotations[2].semantic == .set)

        // Line-start annotation must NOT include leading indentation spaces.
        #expect(
            try sliceUTF8(p.content, begin: Int(annotations[3].begin), end: Int(annotations[3].end)) == "leadingSymbol"
        )
        #expect(annotations[3].semantic == .alias)
    }

    @Test func annotationsShiftedAccuratelyAcrossNestedFragmentsAndLists() throws {
        var p = SourcePrinter(annotationCollector: GeneratedCodeInfoAnnotationCollector())
        let annA = SourceAnnotation(sourceFile: "nested.proto", path: [4, 0])
        let annB = SourceAnnotation(sourceFile: "nested.proto", path: [4, 1])
        let annC = SourceAnnotation(sourceFile: "nested.proto", path: [4, 2])
        let annMultiLine = SourceAnnotation(sourceFile: "nested.proto", path: [4, 3])
        let annMidLine = SourceAnnotation(sourceFile: "nested.proto", path: [4, 4])

        // Nested capture -> captureList -> outer capture -> top-level indented emit.
        let listFragment = p.captureList(["alpha", "beta"], style: .multilineComma) { p, name in
            let ann = (name == "alpha") ? annA : annB
            p.emit(
                """
                // 注释 \(name)
                case \(name, annotatedWith: ann)
                """
            )
        }

        let outerFragment = p.capture { p in
            p.emit(
                """
                enum Nested {
                  \(listFragment)

                  case \("gamma", annotatedWith: annC)
                }
                """
            )
        }

        let multiLineAnnotatedFrag = p.capture { p in
            p.emit("\("firstLine\nsecondLine", annotatedWith: annMultiLine)")
        }

        let midLineFrag = p.capture { p in
            p.emit(
                """
                Wrapper(
                  value: \("innerVal", annotatedWith: annMidLine)
                )
                """
            )
        }

        p.indented(2) { p in
            p.emit(
                """
                // Header 🌟
                struct Outer {
                  \(outerFragment)
                  \(multiLineAnnotatedFrag)
                  let wrapped = \(midLineFrag)
                }
                """
            )
        }

        let collector = try #require(p.annotationCollector as? GeneratedCodeInfoAnnotationCollector)
        let annotations = collector.generatedCodeInfo.annotation
        try #require(annotations.count == 5)

        #expect(try sliceUTF8(p.content, begin: Int(annotations[0].begin), end: Int(annotations[0].end)) == "alpha")
        #expect(try sliceUTF8(p.content, begin: Int(annotations[1].begin), end: Int(annotations[1].end)) == "beta")
        #expect(try sliceUTF8(p.content, begin: Int(annotations[2].begin), end: Int(annotations[2].end)) == "gamma")
        // Multi-line span re-indented by 6 spaces (2 levels = 4 + 2 template indent).
        #expect(
            try sliceUTF8(p.content, begin: Int(annotations[3].begin), end: Int(annotations[3].end))
                == "firstLine\n      secondLine"
        )
        #expect(try sliceUTF8(p.content, begin: Int(annotations[4].begin), end: Int(annotations[4].end)) == "innerVal")
    }

    @Test func annotationsWithProvidesLocationPathDescriptors() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)
        let testFile = try #require(descriptorSet.files.first { $0.name == "pluginlib_descriptor_test.proto" })
        let message = try #require(testFile.messages.first)
        let field = try #require(message.fields.first)

        let messageAnn = SourceAnnotation(for: message)
        let fieldAnn = field.sourceAnnotation(semantic: .set)

        #expect(messageAnn.sourceFile == testFile.name)
        #expect(!messageAnn.path.isEmpty)
        #expect(messageAnn.semantic == nil)

        #expect(fieldAnn.sourceFile == testFile.name)
        #expect(fieldAnn.path.count > messageAnn.path.count)
        #expect(fieldAnn.semantic == .set)

        var p = SourcePrinter(annotationCollector: GeneratedCodeInfoAnnotationCollector())
        p.emit(
            """
            struct \(message.name, annotatedWith: messageAnn) {
              var \(field.name, annotatedWith: fieldAnn): Int
            }
            """
        )

        let collector = try #require(p.annotationCollector as? GeneratedCodeInfoAnnotationCollector)
        try #require(collector.generatedCodeInfo.annotation.count == 2)
        let msgProtoAnn = collector.generatedCodeInfo.annotation[0]
        let fldProtoAnn = collector.generatedCodeInfo.annotation[1]
        #expect(try sliceUTF8(p.content, begin: Int(msgProtoAnn.begin), end: Int(msgProtoAnn.end)) == message.name)
        #expect(msgProtoAnn.path == messageAnn.path)
        #expect(try sliceUTF8(p.content, begin: Int(fldProtoAnn.begin), end: Int(fldProtoAnn.end)) == field.name)
        #expect(fldProtoAnn.path == fieldAnn.path)
        #expect(fldProtoAnn.semantic == .set)
    }

    @Test func nilAnnotationCollectorHasNoSideEffectsWithAnnotatedCaptures() {
        var p = SourcePrinter()
        #expect(p.annotationCollector == nil)
        let ann = SourceAnnotation(sourceFile: "test.proto", path: [4, 0])
        let frag = p.capture { p in
            p.emit("let \("foo", annotatedWith: ann) = 1")
        }
        p.emit("\(frag)")
        #expect(p.content == "let foo = 1\n")
        #expect(p.annotationCollector == nil)
    }

    @Test func annotationCollectorBulkAppendAndValueSemantics() throws {
        var collector = GeneratedCodeInfoAnnotationCollector()
        #expect(collector.generatedCodeInfo.annotation.isEmpty)

        let count = 2000
        for i in 0..<count {
            let begin = i * 4
            let ann = SourceAnnotation(sourceFile: "bulk.proto", path: [4, Int32(i)], semantic: .set)
            collector.addAnnotation(beginByteOffset: begin, endByteOffset: begin + 3, annotation: ann)
        }

        let copy = collector
        #expect(collector == copy)
        #expect(collector.hashValue == copy.hashValue)

        collector.addAnnotation(
            beginByteOffset: count * 4,
            endByteOffset: count * 4 + 3,
            annotation: SourceAnnotation(sourceFile: "bulk.proto", path: [4, Int32(count)])
        )
        #expect(collector != copy)
        #expect(copy.generatedCodeInfo.annotation.count == count)
        #expect(collector.generatedCodeInfo.annotation.count == count + 1)

        let first = try #require(copy.generatedCodeInfo.annotation.first)
        let last = try #require(copy.generatedCodeInfo.annotation.last)
        #expect(first.sourceFile == "bulk.proto")
        #expect(first.path == [4, 0])
        #expect(first.begin == 0)
        #expect(first.end == 3)
        #expect(first.semantic == .set)
        #expect(last.path == [4, Int32(count - 1)])
        #expect(last.begin == Int32((count - 1) * 4))
        #expect(last.end == Int32((count - 1) * 4 + 3))
    }

    // MARK: - Swift 6 Concurrency (Sendable) & ExistentialAny

    @Test func sendableConformancesAndConcurrentTemplateEmission() async {
        assertSendable(SourcePrinter.Options())
        assertSendable(ListStyle.commaSeparated)
        assertSendable(SourceAnnotation(sourceFile: "a.proto", path: [1]))
        assertSendable(GeneratedCodeInfoAnnotationCollector())
        assertSendable(SourceFragment())
        assertSendable(SourceEnvironment())
        assertSendable(SourceBlock { $0.emit("x") })
        assertSendable(ParameterProxy<NonSendableFieldContext>())
        assertSendable(EnvironmentProxy())
        assertSendable(ParameterRef(keyPath: \NonSendableFieldContext.swiftName))
        assertSendable(EnvironmentRef(keyPath: \SourceEnvironment.visibility))
        assertSendable(Self.reusableFieldTemplate)

        // Verify a static reusable SourceTemplate can be used concurrently across Tasks.
        let results = await withTaskGroup(of: String.self) { group in
            for i in 0..<4 {
                group.addTask {
                    let ctx = NonSendableFieldContext(
                        swiftName: "field\(i)",
                        swiftType: "Int",
                        storedProperty: "_storage._field\(i)",
                        fieldAnnotation: SourceAnnotation(sourceFile: "t.proto", path: [4, Int32(i)])
                    )
                    var printer = SourcePrinter()
                    printer.environment.visibility = "public"
                    printer.emit(Self.reusableFieldTemplate, with: ctx)
                    return printer.content
                }
            }
            var collected: [String] = []
            for await result in group {
                collected.append(result)
            }
            return collected.sorted()
        }

        #expect(results.count == 4)
        for i in 0..<4 {
            #expect(results[i].contains("public var field\(i): Int"))
        }
    }

    // MARK: - Realistic End-to-End Generator Composition

    @Test func realisticEnumAndExtensionGeneration() {
        var p = SourcePrinter()
        p.withEnvironment { env in
            env.visibility = "public"
            env.pb = "SwiftProtobuf."
        } body: { p in
            let isClosed = false
            let comments = "/// Represents a status.\n"
            let enumAnnotation: String? = "@frozen"
            let conformances = ["\(p.environment.pb)Enum", "Swift.CaseIterable"]
            let cases = p.captureList(["ok", "cancelled"], style: .lines) { p, name in
                p.emit("case \(name)")
            }
            let allCases = p.capture { p in
                p.emit { v in
                    """
                    \(v.visibility) static let allCases: [Status] = [
                      \([".ok", ".cancelled"], style: .multilineCommaTrailing)
                    ]
                    """
                }
            }
            let emptySection = p.capture { _ in }
            let sections = [allCases, emptySection]

            p.emit { v in
                """
                \(comments)
                \(enumAnnotation)
                \(v.visibility) nonisolated enum Status: \(conformances, style: .commaSeparated) {
                  \(if: !isClosed, "\(v.visibility) typealias RawValue = Int")
                  \(cases)

                  \(sections, style: .blankLineSeparated)
                }
                """
            }
        }

        #expect(
            p.content
                == """
                /// Represents a status.
                @frozen
                public nonisolated enum Status: SwiftProtobuf.Enum, Swift.CaseIterable {
                  public typealias RawValue = Int
                  case ok
                  case cancelled

                  public static let allCases: [Status] = [
                    .ok,
                    .cancelled,
                  ]
                }

                """
        )
    }

    // MARK: - Reliability Regression Tests

    @Test func elidedInterpolationOnlyLineResetsPendingSubstitutionState() throws {
        // S1: Rolling back an elided interpolation-only line that flushed speculative whitespace
        // must reset pendingSubstitutions so prefixes, suffixes, and annotations remain intact.
        var p = SourcePrinter(annotationCollector: RecordingAnnotationCollector())
        let empty = ""
        let ann = SourceAnnotation(sourceFile: "rollback.proto", path: [4, 0])

        // Case 1: Block with ONLY an elided double-space interpolation-only line emits nothing.
        p.emit(
            """
            start
            \(block: { p in
              p.emit("\(empty)  \(empty)")
              p.emit("\(empty)\t\(empty)")
            }, prefix: "// should not appear\n", suffix: "// suffix should not appear\n")
            end
            """
        )
        #expect(p.content == "start\nend\n")

        // Case 2: Block where an elided line precedes a real line preserves prefix, suffix, and annotation offsets.
        var p2 = SourcePrinter(annotationCollector: RecordingAnnotationCollector())
        p2.emit(
            """
            \(block: { p in
              p.emit(
                """
                \(empty)  \(empty)
                let \("keptSymbol", annotatedWith: ann) = 1
                """
              )
            }, prefix: "// Header\n", suffix: "// Footer\n")
            """
        )
        #expect(
            p2.content
                == """
                // Header
                let keptSymbol = 1
                // Footer

                """
        )
        let collector = try #require(p2.annotationCollector as? RecordingAnnotationCollector)
        try #require(collector.entries.count == 1)
        let entry = collector.entries[0]
        #expect(try sliceUTF8(p2.content, begin: entry.begin, end: entry.end) == "keptSymbol")
    }

    @Test func midLineLeadingWhitespaceDoesNotShiftMultiLineContinuations() {
        // S2: Inline leading whitespace on a mid-line template must not be added to baseIndentBytes
        // for continuation lines of multi-line substitutions.
        var p = SourcePrinter()
        let frag = p.capture { p in
            p.emit(
                """
                Foo(
                  a: 1
                )
                """
            )
        }

        p.indented { p in
            p.emit("let x", terminator: "")
            p.emit(" = \(frag)")
            p.emit("let y\(if: true, " = \(frag)")")
        }

        #expect(
            p.content
                == """
                  let x = Foo(
                    a: 1
                  )
                  let y = Foo(
                    a: 1
                  )

                """
        )
    }

    @Test func midLineEmptyInterpolationPreservesLineTerminator() {
        // S3: An empty interpolation-only continuation emitted mid-line (after terminator: "")
        // must still emit its lineTerminator rather than fusing subsequent lines together.
        var p = SourcePrinter()
        let empty = ""
        let nilComment: String? = nil

        p.emit("let x = 1", terminator: "")
        p.emit("\(nilComment)")
        p.emit("let y = 2")

        p.emit("struct Foo", terminator: "")
        p.emit(" \(empty)", terminator: " {\n")
        p.emit("}")

        #expect(
            p.content
                == """
                let x = 1
                let y = 2
                struct Foo {
                }

                """
        )
    }

    @Test func codegenTraceRespectsMidLineContinuationsPrefixesAndElidedBlocks() throws {
        // S4: Codegen tracing must not split mid-line continuations, must not invert prefix order,
        // must not defeat empty-block elision, and must not corrupt annotation offsets.
        var p = SourcePrinter(
            options: SourcePrinter.Options(enableCodegenTrace: true),
            annotationCollector: RecordingAnnotationCollector()
        )
        let empty = ""
        let ann = SourceAnnotation(sourceFile: "trace.proto", path: [4, 0])

        // Mid-line continuation stays on the same line (valid Swift).
        p.emit("let a", terminator: "", fileID: "T.swift", line: 1)
        p.emit(" = 1", fileID: "T.swift", line: 2)

        // Empty block with prefix/suffix still elides completely under codegen tracing.
        p.emit(
            """
            \(block: { p in
              p.emit("\(empty)", fileID: "T.swift", line: 3)
            }, prefix: "// empty header\n", suffix: "// empty footer\n")
            """,
            fileID: "T.swift",
            line: 4
        )

        // Non-empty block with prefix/suffix prints prefix before inner trace comment.
        p.emit(
            """
            \(block: { p in
              p.emit("let body = 1", fileID: "T.swift", line: 5)
            }, prefix: "// Header\n", suffix: "// Footer\n")
            """,
            fileID: "T.swift",
            line: 6
        )

        // Annotated line-start symbol excludes the codegen trace comment from its byte range.
        p.emit("\("tracedSymbol", annotatedWith: ann)", fileID: "T.swift", line: 7)

        #expect(
            p.content
                == """
                // @T.swift:1
                let a = 1
                // Header
                // @T.swift:5
                let body = 1
                // Footer
                // @T.swift:7
                tracedSymbol

                """
        )

        let collector = try #require(p.annotationCollector as? RecordingAnnotationCollector)
        try #require(collector.entries.count == 1)
        let entry = collector.entries[0]
        #expect(try sliceUTF8(p.content, begin: entry.begin, end: entry.end) == "tracedSymbol")
    }

    @Test func whitespaceOnlyTemplatesMidLineAndWithoutNewlineTerminator() {
        // S5: Whitespace-only templates emitted mid-line or with `terminator: ""` (such as
        // `\(if: hasVal, " ")`) must preserve their whitespace instead of being dropped as blank lines.
        var p = SourcePrinter()
        let val = "result"
        p.emit("return\(if: true, " ")\(val)")
        p.emit("\(if: true, "  ")let indented = 1")
        p.emit("let a", terminator: "")
        p.emit(" ", terminator: "")
        p.emit("= 1")

        #expect(
            p.content
                == """
                return result
                  let indented = 1
                let a = 1

                """
        )
    }

    @Test func midLineCommentOnlyLinePreservesLineTerminator() {
        // S6: A comment-only continuation emitted mid-line (after `terminator: ""`) must preserve
        // its `lineTerminator` so subsequent output is not fused onto the previous line.
        var p = SourcePrinter()
        p.emit("let x = 1", terminator: "")
        p.emit(" //~ note")
        p.emit("let y = 2")

        p.emit("struct Foo", terminator: "")
        p.emit(" //~ brace note", terminator: " {\n")
        p.emit("}")

        #expect(
            p.content
                == """
                let x = 1
                let y = 2
                struct Foo {
                }

                """
        )
    }

    @Test func trailingSpaceAfterEmptySubstitutionInInlineTemplate() {
        // S7: An empty substitution followed by a trailing space literal in a `terminator: ""` or
        // `\(if: ...)` template collapses double space to one space without deleting the remaining space.
        var p = SourcePrinter()
        let modifiers = ""
        let name = "Foo"
        p.emit("\(if: true, "public \(modifiers) ")struct \(name)")
        p.emit("public \(modifiers) ", terminator: "")
        p.emit("struct Bar")

        #expect(
            p.content
                == """
                public struct Foo
                public struct Bar

                """
        )
    }

    @Test func annotatedNestedEmitWithCodegenTraceRecordsExactSymbolSpan() throws {
        // S8: When codegen tracing is enabled and an annotated `SourceRepresentable` / `SourceBlock`
        // calls `printer.emit(...)`, the recorded annotation span must exclude both the trace comment
        // and leading indentation.
        var p = SourcePrinter(
            options: SourcePrinter.Options(enableCodegenTrace: true),
            annotationCollector: RecordingAnnotationCollector()
        )
        let ann1 = SourceAnnotation(sourceFile: "nested_trace.proto", path: [4, 0])
        let ann2 = SourceAnnotation(sourceFile: "nested_trace.proto", path: [4, 1])

        p.indented { p in
            p.emit("\(CustomKeyword(text: "public"), annotatedWith: ann1) struct S {}")
            p.emit(
                "\(CustomKeyword(text: "private"), prefix: "// Header\n", annotatedWith: ann2) struct T {}"
            )
        }

        let collector = try #require(p.annotationCollector as? RecordingAnnotationCollector)
        try #require(collector.entries.count == 2)
        #expect(try sliceUTF8(p.content, begin: collector.entries[0].begin, end: collector.entries[0].end) == "public")
        #expect(try sliceUTF8(p.content, begin: collector.entries[1].begin, end: collector.entries[1].end) == "private")
    }

    @Test func codegenTraceInCapturedFragmentsAndListsRespectsLineStart() throws {
        // Traces captured inside `capture`, `captureList`, and `\(each: ...)` must only be emitted
        // when spliced at a genuine line start, never mid-line or after inline separators, while
        // preserving exact annotation spans and indentation in block positions.
        var p = SourcePrinter(
            options: SourcePrinter.Options(enableCodegenTrace: true),
            annotationCollector: RecordingAnnotationCollector()
        )
        let annA = SourceAnnotation(sourceFile: "list_trace.proto", path: [4, 0])
        let annB = SourceAnnotation(sourceFile: "list_trace.proto", path: [4, 1])

        let inlineExpr = p.capture { p in
            p.emit("value", terminator: "", fileID: "T.swift", line: 10)
        }
        #expect(inlineExpr.content == "value")

        let inlineList = p.captureList(["x", "y"], style: .commaSeparated) { p, item in
            p.emit("\(item)", fileID: "T.swift", line: 11)
        }
        #expect(inlineList.content == "x, y")

        let blockList = p.captureList([("alpha", annA), ("beta", annB)], style: .multilineCommaTrailing) { p, pair in
            p.emit("\(pair.0, annotatedWith: pair.1)", fileID: "T.swift", line: 12)
        }

        let nestedInner = p.capture { p in
            p.emit("let nested = 1", fileID: "T.swift", line: 13)
        }
        let nestedOuter = p.capture { p in
            p.emit("  \(nestedInner)", fileID: "T.swift", line: 14)
        }

        p.emit("return \(inlineExpr)", fileID: "T.swift", line: 1)
        p.emit("let s = \"\(inlineExpr)\"", fileID: "T.swift", line: 2)
        p.emit("call(\(inlineList))", fileID: "T.swift", line: 3)
        p.emit(
            "let sum = (\(each: [1, 2], separator: " + ", body: { p, v in p.emit("\(v)", fileID: "T.swift", line: 15) }))",
            fileID: "T.swift",
            line: 4
        )
        p.emit(
            """
            let items = [
              \(blockList)
            ]
            """,
            fileID: "T.swift",
            line: 5
        )
        p.indented { p in
            p.emit("\(nestedOuter)", fileID: "T.swift", line: 6)
        }

        #expect(
            p.content
                == """
                // @T.swift:1
                return value
                // @T.swift:2
                let s = "value"
                // @T.swift:3
                call(x, y)
                // @T.swift:4
                let sum = (1 + 2)
                // @T.swift:5
                let items = [
                  // @T.swift:12
                  alpha,
                  // @T.swift:12
                  beta,
                ]
                  // @T.swift:6
                  // @T.swift:14
                    // @T.swift:13
                    let nested = 1

                """
        )

        let collector = try #require(p.annotationCollector as? RecordingAnnotationCollector)
        try #require(collector.entries.count == 2)
        #expect(try sliceUTF8(p.content, begin: collector.entries[0].begin, end: collector.entries[0].end) == "alpha")
        #expect(try sliceUTF8(p.content, begin: collector.entries[1].begin, end: collector.entries[1].end) == "beta")
    }
}
