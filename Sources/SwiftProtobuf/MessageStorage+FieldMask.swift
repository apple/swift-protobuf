// Sources/SwiftProtobuf/MessageStorage+FieldMask.swift - FieldMask support for MessageStorage
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Extend `MessageStorage` with methods to support `FieldMask` operations.
///
// -----------------------------------------------------------------------------

#if FieldMaskUtilities

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A schema-indexed prefix trie of field-mask paths used by `MessageStorage.merge` and `MessageStorage.trim`.
///
/// Building the trie once per operation groups paths that share a prefix so each submessage is traversed at most once,
/// collapses duplicates and descendants covered by an ancestor leaf (matching C++ `FieldMaskTree`), avoids per-node
/// heap allocations on linear chains, and validates every segment iteratively before any destination storage is
/// mutated.
internal struct FieldMaskTrie {
    internal struct Child {
        internal let field: MessageSchema.Field
        internal let nodeIndex: Int
    }

    internal enum Children {
        case empty
        case single(Child)
        case multiple([Child], [UInt32: Int]?)

        internal func child(at index: Int) -> Child? {
            switch self {
            case .empty:
                return nil
            case .single(let child):
                return index == 0 ? child : nil
            case .multiple(let children, _):
                return index < children.count ? children[index] : nil
            }
        }

        internal func childNodeIndex(for fieldNumber: UInt32) -> Int? {
            switch self {
            case .empty:
                return nil
            case .single(let child):
                return child.field.fieldNumber == fieldNumber ? child.nodeIndex : nil
            case .multiple(let children, let indexByFieldNumber):
                if let indexByFieldNumber {
                    guard let pos = indexByFieldNumber[fieldNumber] else { return nil }
                    return children[pos].nodeIndex
                }
                for child in children {
                    if child.field.fieldNumber == fieldNumber {
                        return child.nodeIndex
                    }
                }
                return nil
            }
        }
    }

    internal struct Node {
        // Place `children` before the three `Bool` flags so the struct packs into
        // 32 bytes (28-byte size) instead of 40 bytes on 64-bit platforms.
        internal var children: Children = .empty
        internal var isLeaf: Bool = false
        internal var hasInvalidSubpath: Bool = false
        internal var hasResolvedLeaf: Bool = false
    }

    internal var nodes: [Node] = [Node()]

    internal var hasResolvedLeaf: Bool {
        nodes[0].hasResolvedLeaf
    }

    /// Builds a validated trie for `merge(from:fieldMask:mergeOption:)`.
    ///
    /// Unknown field names and empty components are ignored (matching C++ `FieldMaskTree`); non-singular-message
    /// sub-paths throw `FieldMaskError.invalidPath` unless subsumed by an ancestor leaf.
    internal init(mergePaths paths: [String], rootSchema: MessageSchema) throws {
        let rootTable = rootSchema.reflectionTable
        for path in paths where !path.isEmpty {
            try insertForMerge(path, rootSchema: rootSchema, rootTable: rootTable)
        }
        try validateAndFinalize()
    }

    /// Builds a strictly validated trie for `trim(keeping:)`, returning `nil` if `paths` is empty or any path fails
    /// `MessageSchema.isPathValid(_:)` validation.
    internal init?(trimPaths paths: [String], rootSchema: MessageSchema) {
        guard !paths.isEmpty else { return nil }
        let rootTable = rootSchema.reflectionTable
        for path in paths {
            guard insertStrict(path, rootSchema: rootSchema, rootTable: rootTable) else {
                return nil
            }
        }
    }

    private mutating func insertForMerge(
        _ path: String,
        rootSchema: MessageSchema,
        rootTable: ReflectionTable
    ) throws {
        var pathCopy = path
        try pathCopy.withUTF8 { utf8 in
            var cursor = 0
            let count = utf8.count
            var current = 0
            var schema = rootSchema
            var table = rootTable

            while true {
                var end = cursor
                while end < count && utf8[end] != UInt8(ascii: ".") {
                    end &+= 1
                }
                guard cursor < end else {
                    // Empty component (leading, trailing, or consecutive dot): unknown field name.
                    return
                }

                let component = UTF8Name(UnsafeBufferPointer(rebasing: utf8[cursor..<end]))
                guard let fieldNumber = table.fieldNumber(forProtoName: component) else {
                    // Unknown field name: skip without allocating nodes for trailing segments.
                    return
                }

                guard let field = schema[fieldNumber: fieldNumber] else {
                    throw FieldMaskError.invalidPath
                }

                let childNodeIndex = childNode(for: field, in: current)

                if end < count {
                    if nodes[childNodeIndex].isLeaf {
                        // An ancestor leaf already covers this descendant path.
                        return
                    }
                    guard
                        field.fieldMode.cardinality == .scalar
                            && (field.rawFieldType == .message || field.rawFieldType == .group)
                    else {
                        // Defer throwing until finalization in case a later path in the mask names this
                        // ancestor field directly and subsumes this invalid sub-path.
                        nodes[childNodeIndex].hasInvalidSubpath = true
                        return
                    }
                    current = childNodeIndex
                    let nextSchema = schema.messageSchema(for: field)
                    if nextSchema !== schema {
                        schema = nextSchema
                        table = nextSchema.reflectionTable
                    }
                    cursor = end &+ 1
                } else {
                    // Mark this node as a leaf and prune any previously inserted descendant paths.
                    nodes[childNodeIndex].isLeaf = true
                    nodes[childNodeIndex].hasInvalidSubpath = false
                    nodes[childNodeIndex].children = .empty
                    return
                }
            }
        }
    }

    private mutating func insertStrict(
        _ path: String,
        rootSchema: MessageSchema,
        rootTable: ReflectionTable
    ) -> Bool {
        var pathCopy = path
        return pathCopy.withUTF8 { utf8 in
            var cursor = 0
            let count = utf8.count
            var current = 0
            var schema = rootSchema
            var table = rootTable
            var alreadyCovered = false

            while true {
                var end = cursor
                while end < count && utf8[end] != UInt8(ascii: ".") {
                    end &+= 1
                }
                guard cursor < end else {
                    return false
                }

                let component = UTF8Name(UnsafeBufferPointer(rebasing: utf8[cursor..<end]))
                guard
                    let fieldNumber = table.fieldNumber(forProtoName: component),
                    let field = schema[fieldNumber: fieldNumber]
                else {
                    return false
                }

                var childNodeIndex = 0
                if !alreadyCovered {
                    childNodeIndex = childNode(for: field, in: current)
                }

                if end < count {
                    guard
                        field.fieldMode.cardinality == .scalar
                            && (field.rawFieldType == .message || field.rawFieldType == .group)
                    else {
                        return false
                    }
                    if !alreadyCovered {
                        if nodes[childNodeIndex].isLeaf {
                            // An ancestor leaf already covers this path; continue walking only
                            // to validate the remaining segments without allocating trie nodes.
                            alreadyCovered = true
                        } else {
                            current = childNodeIndex
                        }
                    }
                    let nextSchema = schema.messageSchema(for: field)
                    if nextSchema !== schema {
                        schema = nextSchema
                        table = nextSchema.reflectionTable
                    }
                    cursor = end &+ 1
                } else {
                    if !alreadyCovered {
                        nodes[childNodeIndex].isLeaf = true
                        nodes[childNodeIndex].children = .empty
                    }
                    return true
                }
            }
        }
    }

    private mutating func childNode(for field: MessageSchema.Field, in parentIndex: Int) -> Int {
        let fieldNumber = field.fieldNumber
        if let existingNodeIndex = nodes[parentIndex].children.childNodeIndex(for: fieldNumber) {
            return existingNodeIndex
        }
        let nextIndex = nodes.count
        nodes.append(Node())
        let newChild = Child(field: field, nodeIndex: nextIndex)
        var children = Children.empty
        swap(&children, &nodes[parentIndex].children)
        switch consume children {
        case .empty:
            nodes[parentIndex].children = .single(newChild)
        case .single(let first):
            nodes[parentIndex].children = .multiple([first, newChild], nil)
        case .multiple(var list, var indexByFieldNumber):
            let childPos = list.count
            list.append(newChild)
            if indexByFieldNumber != nil {
                indexByFieldNumber![fieldNumber] = childPos
            } else if list.count > 8 {
                var index = [UInt32: Int](minimumCapacity: list.count)
                for (i, child) in list.enumerated() {
                    index[child.field.fieldNumber] = i
                }
                indexByFieldNumber = index
            }
            nodes[parentIndex].children = .multiple(list, indexByFieldNumber)
        }
        return nextIndex
    }

    /// Validates that no reachable non-leaf node carries an invalid sub-path and propagates `hasResolvedLeaf` bottom-up
    /// so unknown-only sub-paths never allocate empty submessages or trigger unnecessary CoW copies.
    private mutating func validateAndFinalize() throws {
        var stack: [Int] = [0]
        var visitedOrder: [Int] = []
        while let nodeIndex = stack.popLast() {
            visitedOrder.append(nodeIndex)
            if nodes[nodeIndex].isLeaf {
                continue
            }
            if nodes[nodeIndex].hasInvalidSubpath {
                throw FieldMaskError.invalidPath
            }
            switch nodes[nodeIndex].children {
            case .empty:
                break
            case .single(let child):
                stack.append(child.nodeIndex)
            case .multiple(let children, _):
                for child in children {
                    stack.append(child.nodeIndex)
                }
            }
        }

        for nodeIndex in visitedOrder.reversed() {
            if nodes[nodeIndex].isLeaf {
                nodes[nodeIndex].hasResolvedLeaf = true
                continue
            }
            var resolved = false
            switch nodes[nodeIndex].children {
            case .empty:
                break
            case .single(let child):
                resolved = nodes[child.nodeIndex].hasResolvedLeaf
            case .multiple(let children, _):
                for child in children {
                    if nodes[child.nodeIndex].hasResolvedLeaf {
                        resolved = true
                        break
                    }
                }
            }
            nodes[nodeIndex].hasResolvedLeaf = resolved
        }
    }
}

extension MessageStorage {
    /// Merges fields specified by a validated `FieldMaskTrie` from another message storage into this one.
    ///
    /// - Parameters:
    ///   - source: The message storage to merge from.
    ///   - trie: The validated prefix trie specifying which fields to merge.
    ///   - mergeOptions: Options for merging the fields.
    internal func merge(
        from source: MessageStorage,
        trie: FieldMaskTrie,
        mergeOptions: Google_Protobuf_FieldMask.MergeOptions
    ) {
        struct Frame {
            let dest: MessageStorage
            let source: MessageStorage?
            let nodeIndex: Int
            var nextChildIndex: Int
        }

        var stack: [Frame] = [Frame(dest: self, source: source, nodeIndex: 0, nextChildIndex: 0)]
        var pendingSubmessages: [(dest: MessageStorage, source: MessageStorage)] = []

        while !stack.isEmpty {
            let frameIndex = stack.count - 1
            let nodeIndex = stack[frameIndex].nodeIndex
            let childIndex = stack[frameIndex].nextChildIndex

            guard let child = trie.nodes[nodeIndex].children.child(at: childIndex) else {
                stack.removeLast()
                continue
            }
            stack[frameIndex].nextChildIndex = childIndex + 1

            let field = child.field

            let dest = stack[frameIndex].dest
            let src = stack[frameIndex].source
            let sourceIsPresent = src?.isPresent(field) ?? false

            if trie.nodes[child.nodeIndex].isLeaf {
                switch field.fieldMode.cardinality {
                case .map, .array:
                    if sourceIsPresent {
                        dest.mergeRepeatedOrMapField(
                            field,
                            from: src!,
                            replace: mergeOptions.replaceRepeatedFields || !dest.isPresent(field),
                            pendingSubmessages: &pendingSubmessages
                        )
                        if !pendingSubmessages.isEmpty {
                            Self.drainPendingSubmessageMerges(&pendingSubmessages)
                        }
                    } else if mergeOptions.replaceRepeatedFields {
                        dest.clearValue(of: field)
                    }

                case .scalar:
                    switch field.rawFieldType {
                    case .group, .message:
                        if mergeOptions.replaceMessageFields {
                            if sourceIsPresent {
                                dest.copySingularMessageField(field, from: src!)
                            } else {
                                dest.clearValue(of: field)
                            }
                        } else if sourceIsPresent {
                            if dest.isPresent(field) {
                                let srcSub = src!.messageStorage(forAssumedPresentSingularMessageField: field)
                                let destSub = dest.uniqueMessageStorage(forSingularMessageField: field)
                                pendingSubmessages.append((dest: destSub, source: srcSub))
                                Self.drainPendingSubmessageMerges(&pendingSubmessages)
                            } else {
                                dest.copySingularMessageField(field, from: src!)
                            }
                        }

                    default:
                        if sourceIsPresent {
                            dest.copyScalarField(field, from: src!)
                        } else {
                            dest.clearValue(of: field)
                        }
                    }

                default:
                    preconditionFailure("Unreachable")
                }
            } else {
                // Non-leaf path: already validated as a singular message or group field.
                guard trie.nodes[child.nodeIndex].hasResolvedLeaf else { continue }
                if sourceIsPresent {
                    let srcSub = src!.messageStorage(forAssumedPresentSingularMessageField: field)
                    let destSub = dest.uniqueMessageStorage(forSingularMessageField: field)
                    stack.append(Frame(dest: destSub, source: srcSub, nodeIndex: child.nodeIndex, nextChildIndex: 0))
                } else if dest.isPresent(field) {
                    let destSub = dest.uniqueMessageStorage(forSingularMessageField: field)
                    stack.append(Frame(dest: destSub, source: nil, nodeIndex: child.nodeIndex, nextChildIndex: 0))
                }
            }
        }
    }

    /// Iteratively removes any field not represented in `trie`, lazily uniquing storage only along paths where a field
    /// is actually cleared.
    internal static func trim(
        root: () -> MessageStorage,
        ensureUniqueRoot: () -> MessageStorage,
        keeping trie: FieldMaskTrie
    ) -> Bool {
        struct Frame {
            var storage: MessageStorage?
            let fieldInParent: MessageSchema.Field?
            let nodeIndex: Int
            var fieldIterator: MessageSchema.FieldIterator
        }

        var stack: [Frame] = []
        do {
            let rootStorage = root()
            stack.append(
                Frame(
                    storage: rootStorage,
                    fieldInParent: nil,
                    nodeIndex: 0,
                    fieldIterator: rootStorage.schema.makeFieldIterator()
                )
            )
        }
        var uniqueDepth = -1
        var changed = false

        while !stack.isEmpty {
            let frameIndex = stack.count - 1
            guard let field = stack[frameIndex].fieldIterator.next() else {
                stack.removeLast()
                if uniqueDepth >= stack.count {
                    uniqueDepth = stack.count - 1
                }
                continue
            }

            guard stack[frameIndex].storage!.isPresent(field) else {
                continue
            }

            let nodeIndex = stack[frameIndex].nodeIndex
            if let childNodeIndex = trie.nodes[nodeIndex].children.childNodeIndex(for: field.fieldNumber) {
                if trie.nodes[childNodeIndex].isLeaf {
                    // Entire field is covered by the mask; keep it untouched.
                    continue
                }
                // Non-leaf node: already validated as a singular message or group field.
                // Descend read-only first; only unique along the active path if a descendant
                // actually clears a field.
                let subStorage = stack[frameIndex].storage!.messageStorage(
                    forAssumedPresentSingularMessageField: field
                )
                stack.append(
                    Frame(
                        storage: subStorage,
                        fieldInParent: field,
                        nodeIndex: childNodeIndex,
                        fieldIterator: subStorage.schema.makeFieldIterator()
                    )
                )
            } else {
                // Ensure unique ownership along any un-uniqued suffix of the active stack.
                // Release each frame's reference first so this stack does not add a retain count
                // that would trigger an unnecessary CoW copy on uniquely owned messages.
                if uniqueDepth < frameIndex {
                    for d in (uniqueDepth + 1)...frameIndex {
                        stack[d].storage = nil
                        if d == 0 {
                            stack[0].storage = ensureUniqueRoot()
                        } else {
                            let parentField = stack[d].fieldInParent!
                            stack[d].storage = stack[d - 1].storage!.uniqueMessageStorage(
                                forSingularMessageField: parentField
                            )
                        }
                    }
                    uniqueDepth = frameIndex
                }
                if stack[frameIndex].storage!.clearValue(of: field) {
                    changed = true
                }
            }
        }
        return changed
    }

    /// Iteratively merges all present fields, extensions, and unknown fields for each `(dest, source)` message pair on
    /// `stack`, matching C++ `Message::MergeFrom` semantics.
    private static func drainPendingSubmessageMerges(
        _ stack: inout [(dest: MessageStorage, source: MessageStorage)]
    ) {
        while let (dest, source) = stack.popLast() {
            let schema = dest.schema
            for field in schema.fields {
                guard source.isPresent(field) else { continue }

                switch field.fieldMode.cardinality {
                case .map, .array:
                    dest.mergeRepeatedOrMapField(
                        field,
                        from: source,
                        replace: !dest.isPresent(field),
                        pendingSubmessages: &stack
                    )

                case .scalar:
                    switch field.rawFieldType {
                    case .group, .message:
                        if dest.isPresent(field) {
                            let srcSub = source.messageStorage(forAssumedPresentSingularMessageField: field)
                            let destSub = dest.uniqueMessageStorage(forSingularMessageField: field)
                            stack.append((dest: destSub, source: srcSub))
                        } else {
                            dest.copySingularMessageField(field, from: source)
                        }

                    default:
                        dest.copyScalarField(field, from: source)
                    }

                default:
                    preconditionFailure("Unreachable")
                }
            }

            if let sourceRare = source.rareStorage {
                if sourceRare.hasExtensions {
                    dest.uniqueRareStorage().mergeAllPresentExtensions(
                        from: sourceRare,
                        pendingSubmessages: &stack
                    )
                }
                if !sourceRare.unknownFields.data.isEmpty {
                    dest.uniqueRareStorage().unknownFields.append(protobufData: sourceRare.unknownFields.data)
                }
            }
        }
    }

    /// Merges a present repeated or map field from `source` into this storage.
    private func mergeRepeatedOrMapField(
        _ field: MessageSchema.Field,
        from source: MessageStorage,
        replace: Bool,
        pendingSubmessages: inout [(dest: MessageStorage, source: MessageStorage)]
    ) {
        switch field.fieldMode.cardinality {
        case .map:
            if replace {
                self.deinitializeField(field)
                let mapSchema = self.messageSchema(for: field)
                let offset = self.withUnsafeMutablePointerToHeader { $0.pointee.schema.byteOffset(of: field) }
                source.withUnsafeMutablePointerToElements { srcElements in
                    self.withUnsafeMutablePointerToElements { dstElements in
                        mapSchema.invokeWitness(
                            .mapCopyInitialize(
                                source: UnsafeMutableRawPointer(srcElements) + offset,
                                destination: UnsafeMutableRawPointer(dstElements) + offset
                            )
                        )
                    }
                }
                self.setPresence(of: field)
            } else {
                // Insert the map entries from the source into the destination (overwriting any that
                // have matching keys).
                if let workingSpace = MapEntryWorkingSpace.makeStorage(for: field.submessageIndex, in: self.schema) {
                    source.forEachMapEntry(
                        in: field,
                        useDeterministicOrdering: false,
                        workingSpace: workingSpace
                    ) { entry in
                        self.insertMapEntry(in: field, from: entry)
                        return .continue
                    }
                }
            }

        case .array:
            switch field.rawFieldType {
            case .bool:
                mergeRepeatedField(field, from: source, replace: replace, type: [Bool].self)

            case .bytes:
                mergeRepeatedField(field, from: source, replace: replace, type: [Data].self)

            case .double:
                mergeRepeatedField(field, from: source, replace: replace, type: [Double].self)

            case .enum:
                if source.elementCount(forAssumedPresentRepeatedEnumField: field) == 0 {
                    if replace {
                        self.clearValue(of: field)
                    }
                    return
                }
                if replace {
                    self.deinitializeField(field)
                    let resolvedEnumSchema = self.enumSchema(for: field)
                    let offset = self.withUnsafeMutablePointerToHeader { $0.pointee.schema.byteOffset(of: field) }
                    source.withUnsafeMutablePointerToElements { srcElements in
                        self.withUnsafeMutablePointerToElements { dstElements in
                            resolvedEnumSchema.invokeWitness(
                                .arrayCopyInitialize(
                                    source: UnsafeMutableRawPointer(srcElements) + offset,
                                    destination: UnsafeMutableRawPointer(dstElements) + offset
                                )
                            )
                        }
                    }
                    self.setPresence(of: field)
                } else {
                    source.forEachRawValue(inAssumedPresentRepeatedEnumField: field) { rawValue in
                        self.appendEnumValue(withRawValue: rawValue, toRepeatedEnumField: field)
                        return .continue
                    }
                }

            case .fixed32, .uint32:
                mergeRepeatedField(field, from: source, replace: replace, type: [UInt32].self)

            case .fixed64, .uint64:
                mergeRepeatedField(field, from: source, replace: replace, type: [UInt64].self)

            case .float:
                mergeRepeatedField(field, from: source, replace: replace, type: [Float].self)

            case .group, .message:
                if source.elementCount(forAssumedPresentRepeatedMessageField: field) == 0 {
                    if replace {
                        self.clearValue(of: field)
                    }
                    return
                }
                if replace {
                    self.deinitializeField(field)
                    let submessageSchema = self.messageSchema(for: field)
                    let offset = self.withUnsafeMutablePointerToHeader { $0.pointee.schema.byteOffset(of: field) }
                    source.withUnsafeMutablePointerToElements { srcElements in
                        self.withUnsafeMutablePointerToElements { dstElements in
                            submessageSchema.invokeWitness(
                                .arrayCopyInitialize(
                                    source: UnsafeMutableRawPointer(srcElements) + offset,
                                    destination: UnsafeMutableRawPointer(dstElements) + offset
                                )
                            )
                        }
                    }
                    self.setPresence(of: field)
                } else {
                    // For each message in the source array, append a new empty message in the
                    // destination and queue its fields to be copied into the new storage.
                    source.forEachMessage(inAssumedPresentRepeatedMessageField: field) { sourceStorage in
                        let destinationStorage =
                            self.messageStorage(forNewlyAppendedElementOfRepeatedMessageField: field)
                        pendingSubmessages.append((dest: destinationStorage, source: sourceStorage))
                        return .continue
                    }
                }

            case .int32, .sfixed32, .sint32:
                mergeRepeatedField(field, from: source, replace: replace, type: [Int32].self)

            case .int64, .sfixed64, .sint64:
                mergeRepeatedField(field, from: source, replace: replace, type: [Int64].self)

            case .string:
                mergeRepeatedField(field, from: source, replace: replace, type: [String].self)

            default:
                preconditionFailure("Unreachable")
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Copies a present non-message scalar field from `source` into this storage.
    private func copyScalarField(_ field: MessageSchema.Field, from source: MessageStorage) {
        switch field.rawFieldType {
        case .bool:
            self.updateValue(of: field, to: source.value(of: field) as Bool)

        case .bytes:
            self.updateValue(of: field, to: source.value(of: field) as Data)

        case .enum:
            self.updateValue(of: field, to: source.value(of: field) as Int32)

        case .int32, .sfixed32, .sint32:
            self.updateValue(of: field, to: source.value(of: field) as Int32)

        case .int64, .sfixed64, .sint64:
            self.updateValue(of: field, to: source.value(of: field) as Int64)

        case .double:
            self.updateValue(of: field, to: source.value(of: field) as Double)

        case .float:
            self.updateValue(of: field, to: source.value(of: field) as Float)

        case .string:
            self.updateValue(of: field, to: source.value(of: field) as String)

        case .uint32, .fixed32:
            self.updateValue(of: field, to: source.value(of: field) as UInt32)

        case .uint64, .fixed64:
            self.updateValue(of: field, to: source.value(of: field) as UInt64)

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Replaces a singular message or group field in this storage with a CoW copy of the present field in `source`,
    /// properly deinitializing any previously set field or oneof member.
    private func copySingularMessageField(_ field: MessageSchema.Field, from source: MessageStorage) {
        switch field.presence {
        case .hasBit:
            if isPresent(field) {
                deinitializeFieldForced(field)
            }
        case .oneOfMember(let oneofOffset):
            clearPopulatedOneofMember(at: oneofOffset)
        }
        let submessageSchema = source.messageSchema(for: field)
        let offset = self.withUnsafeMutablePointerToHeader { $0.pointee.schema.byteOffset(of: field) }
        source.withUnsafeMutablePointerToElements { srcElements in
            self.withUnsafeMutablePointerToElements { dstElements in
                submessageSchema.invokeWitness(
                    .messageCopyInitialize(
                        source: UnsafeMutableRawPointer(srcElements) + offset,
                        destination: UnsafeMutableRawPointer(dstElements) + offset
                    )
                )
            }
        }
        self.setPresence(of: field)
    }

    /// Merges the values of a repeated field from the source into the destination.
    ///
    /// - Parameters:
    ///   - field: The field to merge.
    ///   - source: The source message storage.
    ///   - replace: If true, the elements in the destination should be replaced; otherwise, they should be appended to
    ///     the existing values.
    ///   - type: The array type of the repeated field.
    private func mergeRepeatedField<T>(
        _ field: MessageSchema.Field,
        from source: MessageStorage,
        replace: Bool,
        type: [T].Type
    ) {
        let offset = self.withUnsafeMutablePointerToHeader { $0.pointee.schema.byteOffset(of: field) }
        source.withUnsafeMutablePointerToElements { srcElements in
            let sourcePointer = (UnsafeMutableRawPointer(srcElements) + offset).bindMemory(to: [T].self, capacity: 1)
            if sourcePointer.pointee.isEmpty {
                if replace {
                    self.clearValue(of: field)
                }
                return
            }
            self.withUnsafeMutablePointerToElements { dstElements in
                let destinationPointer = (UnsafeMutableRawPointer(dstElements) + offset).bindMemory(
                    to: [T].self,
                    capacity: 1
                )
                if replace {
                    // Deinitialize the field (a no-op if it's not already present) and then copy-initialize
                    // the new value.
                    self.deinitializeField(field)
                    destinationPointer.initialize(to: sourcePointer.pointee)
                    self.setPresence(of: field)
                } else {
                    // Append the new elements to the existing array.
                    destinationPointer.pointee.append(contentsOf: sourcePointer.pointee)
                }
            }
        }
    }

    /// Updates the presence of the given field to indicate that it is set.
    private func setPresence(of field: MessageSchema.Field) {
        switch field.presence {
        case .hasBit(let byteOffset, let mask):
            _ = updatePresence(hasBit: (byteOffset, mask), willBeSet: true)
        case .oneOfMember(let oneofOffset):
            _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
        }
    }

    /// Clears the value of a field and returns a value indicating whether that changed the message.
    @discardableResult
    private func clearValue(of field: MessageSchema.Field) -> Bool {
        guard isPresent(field) else { return false }

        switch field.presence {
        case .hasBit(let byteOffset, let mask):
            deinitializeFieldForced(field)
            _ = updatePresence(hasBit: (byteOffset, mask), willBeSet: false)
            let byteCount: Int
            switch field.fieldMode.cardinality {
            case .scalar:
                byteCount = field.scalarStride
            case .array, .map:
                byteCount = MemoryLayout<UnsafeRawPointer>.stride
            default:
                preconditionFailure("Unreachable")
            }
            zeroOut(at: schema.byteOffset(of: field), count: byteCount)

        case .oneOfMember(let oneofOffset):
            clearPopulatedOneofMember(at: oneofOffset)
        }
        return true
    }
}

extension RareStorage {
    /// Merges all extension values from `source` into this storage, matching C++ `ExtensionSet::MergeFrom` semantics.
    internal func mergeAllPresentExtensions(
        from source: RareStorage,
        pendingSubmessages: inout [(dest: MessageStorage, source: MessageStorage)]
    ) {
        // `self` is mutated while `source`'s values are borrowed, so they must not be the same storage.
        assert(source !== self, "Cannot merge extension storage into itself")
        source.forEachStoredValue { fieldNumber, srcValue in
            let ext = srcValue.schema
            let field = ext.field

            switch field.fieldMode.cardinality {
            case .map:
                preconditionFailure("Unreachable")

            case .array:
                switch field.rawFieldType {
                case .bool:
                    appendExtensionArray(ext, from: srcValue, type: [Bool].self)
                case .bytes:
                    appendExtensionArray(ext, from: srcValue, type: [Data].self)
                case .double:
                    appendExtensionArray(ext, from: srcValue, type: [Double].self)
                case .enum:
                    let count = srcValue.elementCountOfRepeatedEnumField
                    guard count > 0 else { return }
                    let appended: Bool =
                        withMutableStoredValue(forFieldNumber: fieldNumber) { destValue in
                            guard Self.schemasAreCompatible(destValue.schema, ext) else {
                                return false
                            }
                            destValue.withUnsafeMutableStoragePointer { destPtr in
                                for i in 0..<count {
                                    ext.enumSchema.invokeWitness(
                                        .arrayAppendRawValue(
                                            pointer: destPtr,
                                            rawValue: srcValue.rawValue(atRepeatedEnumFieldIndex: i)
                                        )
                                    )
                                }
                            }
                            return true
                        } ?? false
                    if !appended {
                        let destValue = ExtensionValueStorage(initializingSchema: ext) { destPtr in
                            srcValue.withUnsafeStoragePointer { srcPtr in
                                ext.enumSchema.invokeWitness(
                                    .arrayCopyInitialize(source: srcPtr, destination: destPtr)
                                )
                            }
                        }
                        setStoredValue(destValue)
                    }
                case .group, .message:
                    let count = srcValue.elementCountOfRepeatedMessageField
                    guard count > 0 else { return }
                    let appended: Bool =
                        withMutableStoredValue(forFieldNumber: fieldNumber) { destValue in
                            guard Self.schemasAreCompatible(destValue.schema, ext) else {
                                return false
                            }
                            destValue.withUnsafeMutableStoragePointer { destPtr in
                                for i in 0..<count {
                                    var submessageStorage: Unmanaged<MessageStorage>? = nil
                                    withUnsafeMutablePointer(to: &submessageStorage) { submessageStoragePointer in
                                        ext.messageSchema.invokeWitness(
                                            .arrayAppendNew(
                                                pointer: destPtr,
                                                result: submessageStoragePointer
                                            )
                                        )
                                    }
                                    let destStorage = submessageStorage!.takeUnretainedValue()
                                    let srcStorage = srcValue.messageStorage(atRepeatedMessageFieldIndex: i)
                                    pendingSubmessages.append((dest: destStorage, source: srcStorage))
                                }
                            }
                            return true
                        } ?? false
                    if !appended {
                        let destValue = ExtensionValueStorage(initializingSchema: ext) { destPtr in
                            srcValue.withUnsafeStoragePointer { srcPtr in
                                ext.messageSchema.invokeWitness(
                                    .arrayCopyInitialize(source: srcPtr, destination: destPtr)
                                )
                            }
                        }
                        setStoredValue(destValue)
                    }
                case .fixed32, .uint32:
                    appendExtensionArray(ext, from: srcValue, type: [UInt32].self)
                case .fixed64, .uint64:
                    appendExtensionArray(ext, from: srcValue, type: [UInt64].self)
                case .float:
                    appendExtensionArray(ext, from: srcValue, type: [Float].self)
                case .int32, .sfixed32, .sint32:
                    appendExtensionArray(ext, from: srcValue, type: [Int32].self)
                case .int64, .sfixed64, .sint64:
                    appendExtensionArray(ext, from: srcValue, type: [Int64].self)
                case .string:
                    appendExtensionArray(ext, from: srcValue, type: [String].self)
                default:
                    preconditionFailure("Unreachable")
                }

            case .scalar:
                switch field.rawFieldType {
                case .bytes:
                    updateValue(of: ext, to: srcValue.value(as: Data.self))

                case .group, .message:
                    let merged: Bool =
                        withMutableStoredValue(forFieldNumber: fieldNumber) { destValue in
                            guard Self.schemasAreCompatible(destValue.schema, ext) else {
                                return false
                            }
                            var destStorageRef: Unmanaged<MessageStorage>? = nil
                            destValue.withUnsafeMutableStoragePointer { destPtr in
                                withUnsafeMutablePointer(to: &destStorageRef) { destStoragePointer in
                                    ext.messageSchema.invokeWitness(
                                        .messageGetUniqueStorage(
                                            pointer: destPtr,
                                            result: destStoragePointer
                                        )
                                    )
                                }
                            }
                            let destStorage = destStorageRef!.takeUnretainedValue()
                            let srcStorage = srcValue.messageStorageOfSingularMessageField
                            pendingSubmessages.append((dest: destStorage, source: srcStorage))
                            return true
                        } ?? false
                    if !merged {
                        let destValue = ExtensionValueStorage(initializingSchema: ext) { destPtr in
                            srcValue.withUnsafeStoragePointer { srcPtr in
                                ext.messageSchema.invokeWitness(
                                    .messageCopyInitialize(source: srcPtr, destination: destPtr)
                                )
                            }
                        }
                        setStoredValue(destValue)
                    }

                case .string:
                    updateValue(of: ext, to: srcValue.value(as: String.self))

                default:
                    // POD scalar or enum raw value stored inline in `ExtensionValueStorage`.
                    // `setStoredValue` deinitializes any existing value.
                    setStoredValue(ExtensionValueStorage(bitwiseCopyingTrivialValueOf: srcValue))
                }

            default:
                preconditionFailure("Unreachable")
            }
        }
    }

    /// Returns true if two extension schemas describe the same in-memory storage layout and witness types, so merging
    /// values in place cannot confuse types or message schemas.
    private static func schemasAreCompatible(_ lhs: ExtensionSchema, _ rhs: ExtensionSchema) -> Bool {
        if lhs === rhs {
            return true
        }
        let lhsField = lhs.field
        let rhsField = rhs.field
        guard
            lhsField.fieldMode.cardinality == rhsField.fieldMode.cardinality,
            lhsField.rawFieldType == rhsField.rawFieldType
        else {
            return false
        }
        switch lhsField.rawFieldType {
        case .group, .message:
            return lhs.messageSchema === rhs.messageSchema
        case .enum:
            return lhs.enumSchema === rhs.enumSchema
        default:
            return true
        }
    }

    private func appendExtensionArray<T>(
        _ ext: ExtensionSchema,
        from srcValue: borrowing ExtensionValueStorage,
        type: [T].Type
    ) {
        let srcArray = srcValue.value(as: [T].self)
        guard !srcArray.isEmpty else { return }
        let appended: Bool =
            withMutableStoredValue(forFieldNumber: ext.cachedFieldNumber) { existing in
                guard Self.schemasAreCompatible(existing.schema, ext) else {
                    return false
                }
                existing.withUnsafeMutablePointerToValue(as: [T].self) { $0.pointee.append(contentsOf: srcArray) }
                return true
            } ?? false
        if !appended {
            setStoredValue(ExtensionValueStorage(schema: ext, value: srcArray))
        }
    }
}

#endif
