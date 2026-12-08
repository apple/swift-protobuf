/// A baseline executable that does not use SwiftProtobuf at all.
///
/// Its size is the fixed cost of a Swift executable with this toolchain and these build settings, which helps separate
/// toolchain changes from library changes when comparing results.
@main
struct Empty {
    static func main() {
        print(CommandLine.arguments.count)
    }
}
