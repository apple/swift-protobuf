import SizeBenchmarkProtos

/// Parses a message from the binary format.
///
/// The input is the first command line argument, if there is one, so that the optimizer cannot constant-fold the
/// parsing away.
@main
struct BinaryParse {
    /// The serialized form of `id: 42 name: "hello" nested { id: 7 } values: [1, 2] text_choice: "x"`.
    static let defaultInput: [UInt8] = [
        0x08, 0x2A, 0x2A, 0x05, 0x68, 0x65, 0x6C, 0x6C, 0x6F, 0x42, 0x02, 0x08, 0x07, 0x4A, 0x02, 0x01, 0x02, 0x62,
        0x01, 0x78,
    ]

    static func main() {
        let message: SizeBenchmark_SmallMessage
        do {
            let input = CommandLine.arguments.count > 1 ? Array(CommandLine.arguments[1].utf8) : defaultInput
            message = try SizeBenchmark_SmallMessage(serializedBytes: input)
        } catch {
            print("error: \(error)")
            return
        }
        // With no arguments, this parses the default input; make sure that worked.
        if CommandLine.arguments.count == 1 {
            precondition(message.id == 42 && message.name == "hello" && message.nested.id == 7, "parsing failed")
        }
        print(message.id, message.name.count, message.nested.id, message.values.count, message.hasNote)
    }
}
