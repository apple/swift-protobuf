import SizeBenchmarkExtensions
import SizeBenchmarkProtos

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Serializes a message with extensions to the binary format.
///
/// Field values are derived from the command line arguments so that the optimizer cannot constant-fold the
/// serialization away.
//
// Verify that binary size calculation is dead-stripped from serialization-only binaries.
// HAS-SYMBOL-NOT: {{.*serializedBytesSize.*}}
// HAS-SYMBOL-NOT: {{.*serializedByteSize.*}}
@main
struct BinarySerializeExt {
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

        do {
            let bytes: [UInt8] = try message.serializedBytes()
            print(bytes.count)
        } catch {
            print("error: \(error)")
        }
    }
}
