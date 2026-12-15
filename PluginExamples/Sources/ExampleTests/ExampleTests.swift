import CustomProtoPath
import Import
import Nested
import PathToUnderscores
import Simple
import SpacesInPath
import UsesWKTs
import XCTest

#if compiler(>=6.2.3)
import Nonexhaustive
#endif

final class ExampleTests: XCTestCase {
    func testSimple() {
        let simple = Simple.with { $0.name = "Simple" }
        XCTAssertEqual(simple.name, "Simple")
    }

    func testNested() {
        let nested = Nested.with { $0.name = "Nested" }
        XCTAssertEqual(nested.name, "Nested")
    }

    func testImport() {
        let foo = Import.Foo.with { $0.bar = .with { $0.name = "Bar" } }
        XCTAssertEqual(foo.bar.name, "Bar")
    }

    func testCustomProtoPath() {
        let main = CustomProtoPath.Main.with {
            $0.bar = .with { $0.name = "Bar" }
            $0.foo = .with { $0.bar = .with { $0.name = "BarInFoo" } }
        }
        XCTAssertEqual(main.bar.name, "Bar")
        XCTAssertEqual(main.foo.bar.name, "BarInFoo")
    }

    func testUsesWKTs() {
        let usesWKTs = UsesWKTs.with {
            $0.name = "UsesWKTs"
            $0.aTimestamp.seconds = 2
        }
        XCTAssertEqual(usesWKTs.name, "UsesWKTs")
        XCTAssertEqual(usesWKTs.aTimestamp.seconds, 2)
    }

    // The two protos in this target share the file name Duplicate.proto in different
    // subdirectories. The build only succeeds because the plugin generates them with
    // PathToUnderscores naming, so they land in distinctly named files instead of
    // colliding. This is the case reported in issue 1761.
    func testPathToUnderscores() {
        let foo = FooDuplicate.with { $0.name = "Foo" }
        let bar = BarDuplicate.with { $0.name = "Bar" }
        XCTAssertEqual(foo.name, "Foo")
        XCTAssertEqual(bar.name, "Bar")
    }

    // The protos in this target live in a directory whose name contains a space, so the build
    // only succeeds if the plugin passes real filesystem paths (not percent-encoded ones) to protoc.
    func testSpacesInPath() {
        let message = SpacesInPath.with { $0.name = "SpacesInPath" }
        XCTAssertEqual(message.name, "SpacesInPath")
    }

    #if compiler(>=6.2.3)
    func testNonexhaustive() {
        let testEnum = TestEnum.valueA
        switch testEnum {
        case .valueA: break
        case .valueB: break
        case .unknown: break
        case .UNRECOGNIZED: break
        @unknown default: break
        }

        let testMessage = TestMessage.with { $0.payload = .text("test") }
        switch testMessage.payload! {
        case .text: break
        case .data: break
        @unknown default: break
        }
    }
    #endif
}
