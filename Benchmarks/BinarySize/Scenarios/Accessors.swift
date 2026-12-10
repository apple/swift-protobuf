import SizeBenchmarkProtos

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Creates a message and reads and writes its fields, without serializing it.
///
/// Field values are derived from the command line arguments so that the optimizer cannot constant-fold the field
/// accesses away.
@main
struct Accessors {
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

        var copy = message
        copy.clearNote()
        copy.clearNested()
        copy.values.append(seed &* 3)
        copy.nestedChoice.id = seed

        print(
            message.id,
            message.timestamp,
            message.enabled,
            message.score,
            message.name.count,
            message.payload.count,
            message.kind.rawValue,
            message.nested.id,
            message.nested.label,
            message.values.count,
            message.counts[name] ?? 0,
            message.hasNote,
            message.textChoice,
            copy.hasNote,
            copy.hasNested,
            copy.values.count,
            copy.nestedChoice.id
        )
    }
}
