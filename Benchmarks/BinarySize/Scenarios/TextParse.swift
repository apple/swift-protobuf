import SizeBenchmarkProtos

/// Parses a message from the text format.
///
/// The input is the first command line argument, if there is one, so that the optimizer cannot constant-fold the
/// parsing away.
@main
struct TextParse {
    static let defaultInput = "id: 42 name: \"hello\" nested { id: 7 } values: [1, 2] text_choice: \"x\""

    static func main() {
        let message: SizeBenchmark_SmallMessage
        do {
            let input = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultInput
            message = try SizeBenchmark_SmallMessage(textFormatString: input)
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
