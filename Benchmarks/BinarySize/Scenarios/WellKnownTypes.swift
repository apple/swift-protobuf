import SizeBenchmarkProtos
import SwiftProtobuf

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Uses `Any` and some of the well-known types with special JSON representations (`Timestamp`, `Duration`, and
/// `Struct`).
@main
struct WellKnownTypes {
    static func main() {
        let arguments = CommandLine.arguments
        let seed = Int32(truncatingIfNeeded: arguments.count)
        let name = arguments[0]

        var message = SizeBenchmark_SmallMessage()
        message.id = seed
        message.name = name

        do {
            let any = try Google_Protobuf_Any(packing: message)
            let unpacked = try SizeBenchmark_SmallMessage(unpackingAny: any)
            let anyJSON = try any.jsonString()
            let anyFromJSON = try Google_Protobuf_Any(jsonString: anyJSON)

            let timestamp = Google_Protobuf_Timestamp(seconds: Int64(seed) * 1000, nanos: seed)
            let duration = Google_Protobuf_Duration(seconds: Int64(seed), nanos: seed)
            var value = Google_Protobuf_Value()
            value.stringValue = name
            let structValue = Google_Protobuf_Struct(fields: ["name": value])

            let timestampJSON = try timestamp.jsonString()
            let durationJSON = try duration.jsonString()
            let structJSON = try structValue.jsonString()
            let timestampFromJSON = try Google_Protobuf_Timestamp(jsonString: timestampJSON)
            let durationFromJSON = try Google_Protobuf_Duration(jsonString: durationJSON)
            let structFromJSON = try Google_Protobuf_Struct(jsonString: structJSON)

            precondition(unpacked == message && anyFromJSON.isA(SizeBenchmark_SmallMessage.self), "Any failed")
            precondition(
                timestampFromJSON == timestamp && durationFromJSON == duration && structFromJSON == structValue,
                "JSON round trip failed"
            )
            print(anyJSON.utf8.count, timestampJSON, durationJSON, structJSON.utf8.count)
        } catch {
            print("error: \(error)")
        }
    }
}
