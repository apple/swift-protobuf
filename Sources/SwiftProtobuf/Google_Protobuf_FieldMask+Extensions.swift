// Sources/SwiftProtobuf/Google_Protobuf_FieldMask+Extensions.swift - Fieldmask extensions
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Extend the generated FieldMask message with customized JSON coding and
/// convenience methods.
///
// -----------------------------------------------------------------------------

#if FieldMaskUtilities
extension Google_Protobuf_FieldMask {
    /// Creates a new ``Google_Protobuf_FieldMask`` from the given array of paths.
    ///
    /// The paths should match the names used in the .proto file, which may be
    /// different than the corresponding Swift property names.
    ///
    /// - Parameter protoPaths: The paths from which to create the field mask,
    ///   defined using the .proto names for the fields.
    public init(protoPaths: [String]) {
        self.init()
        paths = protoPaths
    }

    /// Creates a new ``Google_Protobuf_FieldMask`` from the given paths.
    ///
    /// The paths should match the names used in the .proto file, which may be
    /// different than the corresponding Swift property names.
    ///
    /// - Parameter protoPaths: The paths from which to create the field mask,
    ///   defined using the .proto names for the fields.
    public init(protoPaths: String...) {
        self.init(protoPaths: protoPaths)
    }

    /// Creates a new ``Google_Protobuf_FieldMask`` from the given paths.
    ///
    /// The paths should match the JSON names of the fields, which may be
    /// different than the corresponding Swift property names.
    ///
    /// - Parameter jsonPaths: The paths from which to create the field mask,
    ///   defined using the JSON names for the fields.
    public init?(jsonPaths: String...) {
        var protoPaths = [String]()
        protoPaths.reserveCapacity(jsonPaths.count)
        for jsonPath in jsonPaths {
            guard let protoPath = protoName(forJSONFieldMaskPath: jsonPath) else {
                return nil
            }
            protoPaths.append(protoPath)
        }
        self.init(protoPaths: protoPaths)
    }

    // It would be nice if to have an initializer that accepted Swift property
    // names, but translating between swift and protobuf/json property
    // names is not entirely deterministic.
}

extension Google_Protobuf_FieldMask {
    /// Initiates a field mask with all fields of the message type.
    ///
    /// - Parameter messageType: Message type to get all paths from.
    public init<M: GeneratedMessage>(
        allFieldsOf messageType: M.Type
    ) {
        self.init()
        let schema = M.messageSchema
        var paths: [String] = []
        paths.reserveCapacity(schema.fieldCount)
        schema.withReflectionTable { reflectionTable in
            for field in schema.fields {
                if let name = reflectionTable.protoName(forFieldNumber: field.fieldNumber) {
                    paths.append(String(decoding: name.buffer, as: UTF8.self))
                }
            }
        }
        self.paths = paths
    }

    /// Initiates a field mask from some particular field numbers of a message
    ///
    /// - Parameters:
    ///   - messageType: Message type to get all paths from.
    ///   - fieldNumbers: Field numbers of paths to be included.
    /// - Returns: Field mask that include paths of corresponding field numbers.
    /// - Throws: ``FieldMaskError/invalidFieldNumber`` if the field number
    ///  is not on the message
    public init<M: GeneratedMessage>(
        fieldNumbers: [Int],
        of messageType: M.Type
    ) throws {
        self.init()
        guard !fieldNumbers.isEmpty else { return }
        let schema = M.messageSchema
        var paths: [String] = []
        paths.reserveCapacity(fieldNumbers.count)
        try schema.withReflectionTable { reflectionTable in
            for number in fieldNumbers {
                guard
                    let fieldNumber = UInt32(exactly: number),
                    let name = reflectionTable.protoName(forFieldNumber: fieldNumber)
                else {
                    throw FieldMaskError.invalidFieldNumber
                }
                paths.append(String(decoding: name.buffer, as: UTF8.self))
            }
        }
        self.paths = paths
    }
}

/// Returns true iff `path` is strictly under `prefix` on a standalone `"."`
/// `Character` boundary (matching `FieldMaskPathTrie.covers`), without
/// allocating a temporary `"\(prefix)."` string.
private func isPath(_ path: String, strictlyUnder prefix: String) -> Bool {
    // Fast path for native contiguous UTF-8 strings: compare raw bytes directly
    // and return immediately whenever the compared prefix is pure ASCII (which
    // rules out canonical equivalence and `Prepend` scalars like U+0600 before `.`).
    let fastResult: Bool? =
        path.utf8.withContiguousStorageIfAvailable { pathBytes -> Bool? in
            prefix.utf8.withContiguousStorageIfAvailable { prefixBytes -> Bool? in
                let pathCount = pathBytes.count
                let prefixCount = prefixBytes.count
                let limit = pathCount < prefixCount ? pathCount : prefixCount
                var i = 0
                var nonASCII: UInt = 0
                if limit > 0 {
                    let pathRaw = UnsafeRawPointer(pathBytes.baseAddress!)
                    let prefixRaw = UnsafeRawPointer(prefixBytes.baseAddress!)
                    let wordSize = MemoryLayout<UInt>.size
                    let highBitMask: UInt = (~UInt(0) / 255) &* 0x80
                    while limit &- i >= wordSize {
                        let pw = pathRaw.loadUnaligned(fromByteOffset: i, as: UInt.self)
                        let prew = prefixRaw.loadUnaligned(fromByteOffset: i, as: UInt.self)
                        nonASCII |= (pw | prew) & highBitMask
                        if pw != prew {
                            return nonASCII != 0 ? nil : false
                        }
                        i &+= wordSize
                    }
                    while i < limit {
                        let pb = pathBytes[i]
                        let preb = prefixBytes[i]
                        nonASCII |= UInt(pb | preb) & 0x80
                        if pb != preb {
                            return nonASCII != 0 ? nil : false
                        }
                        i &+= 1
                    }
                }
                if nonASCII != 0 {
                    return nil
                }
                guard pathCount > prefixCount else {
                    return false
                }
                guard pathBytes[prefixCount] == UInt8(ascii: ".") else {
                    return false
                }
                let nextIdx = prefixCount &+ 1
                if nextIdx == pathCount || pathBytes[nextIdx] < 0x80 {
                    return true
                }
                return nil
            } ?? nil
        } ?? nil
    if let fastResult {
        return fastResult
    }
    // General Unicode fallback (non-contiguous storage, non-ASCII prefix such as
    // NFC/NFD or `Prepend` scalars, or non-ASCII scalar immediately after `.`),
    // still without allocating `"\(prefix)."`.
    var pathIdx = path.startIndex
    var preIdx = prefix.startIndex
    while preIdx < prefix.endIndex {
        guard pathIdx < path.endIndex, path[pathIdx] == prefix[preIdx] else {
            return false
        }
        path.formIndex(after: &pathIdx)
        prefix.formIndex(after: &preIdx)
    }
    return pathIdx < path.endIndex && path[pathIdx] == "."
}

/// Compact flat-array prefix trie over dot-separated `FieldMask` path components, providing linear-time sub-path
/// coverage checks and canonical deduplication without recursion or per-segment `String` allocations.
private struct FieldMaskPathTrie {
    private enum DotSplit {
        case found(Int)
        case noDot
        case fallback
    }

    private enum Children {
        case empty
        case single(Substring, Int)
        case multiple([Substring: Int])

        fileprivate subscript(_ key: Substring) -> Int? {
            switch self {
            case .empty:
                return nil
            case .single(let existingKey, let index):
                return existingKey == key ? index : nil
            case .multiple(let dict):
                return dict[key]
            }
        }
    }

    private struct Node {
        fileprivate var terminalPath: String? = nil
        fileprivate var children: Children = .empty
    }

    private var nodes: [Node] = [Node()]

    init(_ paths: [String]) {
        for path in paths {
            insert(path)
        }
    }

    /// Splits `remaining` at the first standalone `"."` `Character` boundary,
    /// using a fast UTF-8 scan for ASCII segments and falling back to grapheme
    /// search only when a non-ASCII byte is adjacent to `"."`.
    private static func nextComponent(
        in remaining: Substring
    ) -> (component: Substring, nextStart: String.Index?) {
        let utf8 = remaining.utf8
        let split: DotSplit =
            utf8.withContiguousStorageIfAvailable { bytes in
                let count = bytes.count
                var i = 0
                while i < count {
                    if bytes[i] == UInt8(ascii: ".") {
                        let prevIsASCII = i == 0 || bytes[i &- 1] < 0x80
                        let nextIsASCII = i &+ 1 == count || bytes[i &+ 1] < 0x80
                        if prevIsASCII && nextIsASCII {
                            return .found(i)
                        }
                        return .fallback
                    }
                    i &+= 1
                }
                return .noDot
            } ?? .fallback
        switch split {
        case .found(let offset):
            let dotIdx = utf8.index(utf8.startIndex, offsetBy: offset)
            return (remaining[..<dotIdx], utf8.index(after: dotIdx))
        case .noDot:
            return (remaining, nil)
        case .fallback:
            if let dot = remaining.firstIndex(of: ".") {
                return (remaining[..<dot], remaining.index(after: dot))
            }
            return (remaining, nil)
        }
    }

    private mutating func insert(_ path: String) {
        var nodeIndex = 0
        var remaining = path[...]
        while true {
            if nodes[nodeIndex].terminalPath != nil {
                // Already covered by an ancestor path.
                return
            }
            let (component, nextStart) = Self.nextComponent(in: remaining)
            if let nextIndex = nodes[nodeIndex].children[component] {
                nodeIndex = nextIndex
            } else {
                let newIndex = nodes.count
                nodes.append(Node())
                var children = Children.empty
                swap(&children, &nodes[nodeIndex].children)
                switch consume children {
                case .empty:
                    nodes[nodeIndex].children = .single(component, newIndex)
                case .single(let existingKey, let existingIndex):
                    nodes[nodeIndex].children = .multiple([existingKey: existingIndex, component: newIndex])
                case .multiple(var dict):
                    dict[component] = newIndex
                    nodes[nodeIndex].children = .multiple(dict)
                }
                nodeIndex = newIndex
            }
            if let nextStart {
                remaining = remaining[nextStart...]
            } else {
                break
            }
        }
        nodes[nodeIndex].terminalPath = path
        nodes[nodeIndex].children = .empty
    }

    /// Returns true if `path` or one of its parent paths ("foo" for "foo.bar")
    /// is in this trie, matching the coverage rule of `contains(_:)`.
    fileprivate func covers(_ path: String) -> Bool {
        var nodeIndex = 0
        var remaining = path[...]
        while true {
            if nodes[nodeIndex].terminalPath != nil {
                return true
            }
            let (component, nextStart) = Self.nextComponent(in: remaining)
            guard let nextIndex = nodes[nodeIndex].children[component] else {
                return false
            }
            nodeIndex = nextIndex
            if let nextStart {
                remaining = remaining[nextStart...]
            } else {
                return nodes[nodeIndex].terminalPath != nil
            }
        }
    }

    /// Returns the sorted canonical set of terminal paths in this trie.
    fileprivate func canonicalPaths() -> [String] {
        var output: [String] = []
        var stack = [0]
        while let nodeIndex = stack.popLast() {
            if let path = nodes[nodeIndex].terminalPath {
                output.append(path)
            } else {
                switch nodes[nodeIndex].children {
                case .empty:
                    break
                case .single(_, let childIndex):
                    stack.append(childIndex)
                case .multiple(let dict):
                    stack.append(contentsOf: dict.values)
                }
            }
        }
        output.sort()
        return output
    }
}

extension Google_Protobuf_FieldMask {

    /// Adds a path to FieldMask after checking whether the given path is valid.
    /// This method check-fails if the path is not a valid path for Message type.
    ///
    /// - Parameters:
    ///   - path: Path to be added to FieldMask.
    ///   - messageType: Message type to check validity.
    public mutating func addPath<M: GeneratedMessage>(
        _ path: String,
        of messageType: M.Type
    ) throws {
        guard M.messageSchema.isPathValid(path) else {
            throw FieldMaskError.invalidPath
        }
        paths.append(path)
    }

    /// Converts a FieldMask to the canonical form. It will:
    ///   1. Remove paths that are covered by another path. For example,
    ///      "foo.bar" is covered by "foo" and will be removed if "foo"
    ///      is also in the FieldMask.
    ///   2. Sort all paths in alphabetical order.
    public var canonical: Google_Protobuf_FieldMask {
        guard paths.count > 1 else {
            return Google_Protobuf_FieldMask(protoPaths: paths)
        }
        return Google_Protobuf_FieldMask(protoPaths: FieldMaskPathTrie(paths).canonicalPaths())
    }

    /// Creates an union of two FieldMasks.
    ///
    /// - Parameter mask: FieldMask to union with.
    /// - Returns: FieldMask with union of two path sets.
    public func union(
        _ mask: Google_Protobuf_FieldMask
    ) -> Google_Protobuf_FieldMask {
        var buffer = Set<String>()
        var paths: [String] = []
        paths.reserveCapacity(self.paths.count)
        for path in self.paths where buffer.insert(path).inserted {
            paths.append(path)
        }
        for path in mask.paths where buffer.insert(path).inserted {
            paths.append(path)
        }
        return Google_Protobuf_FieldMask(protoPaths: paths)
    }

    /// Creates an intersection of two FieldMasks.
    ///
    /// A path is in the intersection if both masks contain it (see
    /// ``contains(_:)``), so "foo.bar" intersected with "foo" is "foo.bar".
    /// The result is in canonical form (see ``canonical``).
    ///
    /// - Parameter mask: FieldMask to intersect with.
    /// - Returns: FieldMask with intersection of two path sets.
    public func intersect(
        _ mask: Google_Protobuf_FieldMask
    ) -> Google_Protobuf_FieldMask {
        guard !self.paths.isEmpty && !mask.paths.isEmpty else {
            return Google_Protobuf_FieldMask()
        }
        var matched: [String] = []
        var seen = Set<String>()
        do {
            let otherTrie = FieldMaskPathTrie(mask.paths)
            for path in self.paths where otherTrie.covers(path) && seen.insert(path).inserted {
                matched.append(path)
            }
        }
        do {
            let selfTrie = FieldMaskPathTrie(self.paths)
            for path in mask.paths where selfTrie.covers(path) && seen.insert(path).inserted {
                matched.append(path)
            }
        }
        guard matched.count > 1 else {
            return Google_Protobuf_FieldMask(protoPaths: matched)
        }
        return Google_Protobuf_FieldMask(protoPaths: FieldMaskPathTrie(matched).canonicalPaths())
    }

    /// Creates a FieldMasks with paths of the original FieldMask
    /// that does not included in mask.
    ///
    /// A path is removed if `mask` contains it (see ``contains(_:)``), so
    /// "foo.bar" minus "foo" is empty. A path that `mask` only covers part of
    /// is kept as is ("foo" minus "foo.bar" is "foo"), since splitting it into
    /// the remaining fields needs the message type.
    ///
    /// - Parameter mask: FieldMask with paths should be substracted.
    /// - Returns: FieldMask with all paths does not included in mask.
    public func subtract(
        _ mask: Google_Protobuf_FieldMask
    ) -> Google_Protobuf_FieldMask {
        guard !self.paths.isEmpty else {
            return Google_Protobuf_FieldMask()
        }
        var paths: [String] = []
        var buffer = Set<String>()
        if mask.paths.isEmpty {
            paths.reserveCapacity(self.paths.count)
            for path in self.paths where buffer.insert(path).inserted {
                paths.append(path)
            }
        } else {
            let otherTrie = FieldMaskPathTrie(mask.paths)
            for path in self.paths where buffer.insert(path).inserted && !otherTrie.covers(path) {
                paths.append(path)
            }
        }
        return Google_Protobuf_FieldMask(protoPaths: paths)
    }

    /// Returns true if path is covered by the given FieldMask. Note that path
    /// "foo.bar" covers all paths like "foo.bar.baz", "foo.bar.quz.x", etc.
    /// Also note that parent paths are not covered by explicit child path, i.e.
    /// "foo.bar" does NOT cover "foo", even if "bar" is the only child.
    ///
    /// - Parameter path: Path to be checked.
    /// - Returns: Boolean determines is path covered.
    public func contains(_ path: String) -> Bool {
        for fieldMaskPath in paths {
            if fieldMaskPath == path || isPath(path, strictlyUnder: fieldMaskPath) {
                return true
            }
        }
        return false
    }
}

extension Google_Protobuf_FieldMask {

    /// Checks whether the given FieldMask is valid for type M.
    ///
    /// - Parameter messageType: Message type to paths check with.
    /// - Returns: Boolean determines FieldMask is valid.
    public func isValid<M: GeneratedMessage>(
        for messageType: M.Type
    ) -> Bool {
        guard !paths.isEmpty else { return true }
        let schema = M.messageSchema
        let rootTable = schema.reflectionTable
        return paths.allSatisfy { path in
            schema.isPathValid(path, rootReflectionTable: rootTable)
        }
    }
}

/// Describes errors could happen during FieldMask utilities.
public enum FieldMaskError: Error {

    /// Describes a path is invalid for a Message type.
    case invalidPath

    /// Describes a fieldNumber is invalid for a Message type.
    case invalidFieldNumber
}
#endif
