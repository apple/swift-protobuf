import SizeBenchmarkExtensions
import SizeBenchmarkProtos

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Like `All`, but with extensions.
@main
struct AllExt {
    /// The serialized form of
    /// `id: 42 name: "hello" nested { id: 7 } values: [1, 2] text_choice: "x" [size_benchmark.ext_count]: 5`.
    static let defaultInput: [UInt8] = [
        0x08, 0x2A, 0x2A, 0x05, 0x68, 0x65, 0x6C, 0x6C, 0x6F, 0x42, 0x02, 0x08, 0x07, 0x4A, 0x02, 0x01, 0x02, 0x62,
        0x01, 0x78, 0xA0, 0x06, 0x05,
    ]
    static let defaultText =
        "id: 42 name: \"hello\" nested { id: 7 } values: [1, 2] text_choice: \"x\" [size_benchmark.ext_count]: 5"
    static let defaultJSON =
        #"{"id": 42, "name": "hello", "nested": {"id": 7}, "values": [1, 2], "textChoice": "x", "[size_benchmark.ext_count]": 5}"#

    static func main() {
        let arguments = CommandLine.arguments
        let seed = Int32(truncatingIfNeeded: arguments.count)
        let name = arguments[0]

        var message = SizeBenchmark_SmallMessage()
        message.id = seed
        message.timestamp = Int64(seed) * 1000
        message.enabled = seed % 2 == 1
        message.score = Double(seed) / 3
        message.name = name
        message.payload = Data(name.utf8)
        message.kind = seed > 1 ? .second : .first
        message.nested.id = seed &+ 1
        message.nested.label = "nested"
        message.values = [seed, seed &* 2]
        message.counts[name] = seed
        message.note = "note"
        message.textChoice = name
        message.SizeBenchmark_extCount = seed
        message.SizeBenchmark_extLabel = name
        message.SizeBenchmark_extNested.id = seed &+ 2
        message.SizeBenchmark_extValues = [seed, seed &+ 1]
        let extensions = SizeBenchmark_SizeBenchmarkExtensions_Extensions
        let custom = arguments.count > 1
        do {
            let fromBinary = try SizeBenchmark_SmallMessage(
                serializedBytes: custom ? Array(arguments[1].utf8) : defaultInput,
                extensions: extensions
            )
            let fromText = try SizeBenchmark_SmallMessage(
                textFormatString: custom ? arguments[1] : defaultText,
                extensions: extensions
            )
            let fromJSON = try SizeBenchmark_SmallMessage(
                jsonString: custom ? arguments[1] : defaultJSON,
                extensions: extensions
            )
            if !custom {
                precondition(fromBinary == fromText && fromText == fromJSON, "parsing failed")
            }

            let bytes: [UInt8] = try message.serializedBytes()
            let text = message.textFormatString()
            let json = try message.jsonString()
            print(fromBinary.id, fromText.id, fromJSON.id, bytes.count, text.utf8.count, json.utf8.count)
        } catch {
            print("error: \(error)")
        }
    }
}
