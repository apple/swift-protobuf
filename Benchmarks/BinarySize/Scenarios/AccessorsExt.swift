import SizeBenchmarkExtensions
import SizeBenchmarkProtos

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Like `Accessors`, but also reads and writes extension fields.
@main
struct AccessorsExt {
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

        var copy = message
        copy.clearSizeBenchmark_extLabel()
        copy.SizeBenchmark_extValues.append(seed &* 3)

        print(
            message.id,
            message.name.count,
            message.nested.id,
            message.SizeBenchmark_extCount,
            message.SizeBenchmark_extLabel.count,
            message.SizeBenchmark_extNested.id,
            message.SizeBenchmark_extValues.count,
            copy.hasSizeBenchmark_extLabel,
            copy.SizeBenchmark_extValues.count
        )
    }
}
