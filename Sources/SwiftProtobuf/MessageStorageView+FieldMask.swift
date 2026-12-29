// Sources/SwiftProtobuf/MessageStorageView+FieldMask.swift - FieldMask support for MessageStorageView
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Extend `MessageStorageView` and `MutableMessageStorageView` with methods to support `FieldMask` operations.
///
// -----------------------------------------------------------------------------

#if FieldMaskUtilities

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A schema-indexed prefix trie of field-mask paths used by `MutableMessageStorageView.merge` and
/// `MutableMessageStorageView.trim`.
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
    /// Iteratively merges fields specified by a validated `FieldMaskTrie` from `source` into `dest`, using an explicit
    /// heap stack so arbitrarily deep message chains never overflow the native call stack.
    internal static func merge(
        into destRoot: MessageStorage,
        from sourceRoot: MessageStorage,
        trie: FieldMaskTrie,
        mergeOptions: Google_Protobuf_FieldMask.MergeOptions
    ) {
        struct Frame {
            let dest: MessageStorage
            let source: MessageStorage?
            let nodeIndex: Int
            var nextChildIndex: Int
        }

        var stack: [Frame] = [Frame(dest: destRoot, source: sourceRoot, nodeIndex: 0, nextChildIndex: 0)]
        var pendingMerges: [PendingFieldMaskMerge] = []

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

            if trie.nodes[child.nodeIndex].isLeaf {
                dest.withUniqueMutableStorageView { destView in
                    if let src {
                        src.withStorageView { srcView in
                            destView.mergeLeafField(
                                field,
                                from: srcView,
                                mergeOptions: mergeOptions,
                                pendingMerges: &pendingMerges
                            )
                        }
                    } else {
                        destView.mergeLeafField(
                            field,
                            from: nil,
                            mergeOptions: mergeOptions,
                            pendingMerges: &pendingMerges
                        )
                    }
                }
                if !pendingMerges.isEmpty {
                    drainPendingMerges(&pendingMerges)
                }
            } else {
                // Non-leaf path: already validated as a singular message or group field.
                guard trie.nodes[child.nodeIndex].hasResolvedLeaf else { continue }
                var nextFrame: Frame?
                dest.withUniqueMutableStorageView { destView in
                    if let src {
                        src.withStorageView { srcView in
                            if srcView.isPresent(field) {
                                if let srcSub = srcView.heapStorage(
                                    forAssumedPresentSingularMessageField: field
                                )?.takeUnretainedValue(),
                                    let destSub = destView.uniqueHeapStorage(
                                        forSingularMessageField: field
                                    )?.takeUnretainedValue()
                                {
                                    nextFrame = Frame(
                                        dest: destSub,
                                        source: srcSub,
                                        nodeIndex: child.nodeIndex,
                                        nextChildIndex: 0
                                    )
                                } else {
                                    destView.mergeNonLeafInlineSubmessage(
                                        field,
                                        from: srcView,
                                        trie: trie,
                                        childNodeIndex: child.nodeIndex,
                                        mergeOptions: mergeOptions
                                    )
                                }
                            } else if destView.isPresent(field) {
                                if let destSub = destView.uniqueHeapStorage(
                                    forSingularMessageField: field
                                )?.takeUnretainedValue() {
                                    nextFrame = Frame(
                                        dest: destSub,
                                        source: nil,
                                        nodeIndex: child.nodeIndex,
                                        nextChildIndex: 0
                                    )
                                } else {
                                    destView.mergeNonLeafInlineSubmessage(
                                        field,
                                        from: nil,
                                        trie: trie,
                                        childNodeIndex: child.nodeIndex,
                                        mergeOptions: mergeOptions
                                    )
                                }
                            }
                        }
                    } else if destView.isPresent(field) {
                        if let destSub = destView.uniqueHeapStorage(
                            forSingularMessageField: field
                        )?.takeUnretainedValue() {
                            nextFrame = Frame(
                                dest: destSub,
                                source: nil,
                                nodeIndex: child.nodeIndex,
                                nextChildIndex: 0
                            )
                        } else {
                            destView.mergeNonLeafInlineSubmessage(
                                field,
                                from: nil,
                                trie: trie,
                                childNodeIndex: child.nodeIndex,
                                mergeOptions: mergeOptions
                            )
                        }
                    }
                }
                if let nextFrame {
                    stack.append(nextFrame)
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

        func ensureUniquePath(through targetDepth: Int) {
            guard uniqueDepth < targetDepth else { return }
            for d in (uniqueDepth + 1)...targetDepth {
                // Release each frame's reference first so this stack does not add a retain count
                // that would trigger an unnecessary CoW copy on uniquely owned messages.
                stack[d].storage = nil
                if d == 0 {
                    stack[0].storage = ensureUniqueRoot()
                } else {
                    let parentField = stack[d].fieldInParent!
                    var child: MessageStorage!
                    stack[d - 1].storage!.withUniqueMutableStorageView { parentView in
                        child = parentView.uniqueHeapStorage(forSingularMessageField: parentField)!
                            .takeUnretainedValue()
                    }
                    stack[d].storage = child
                }
            }
            uniqueDepth = targetDepth
        }

        while !stack.isEmpty {
            let frameIndex = stack.count - 1
            guard let field = stack[frameIndex].fieldIterator.next() else {
                stack.removeLast()
                if uniqueDepth >= stack.count {
                    uniqueDepth = stack.count - 1
                }
                continue
            }

            var isFieldPresent = false
            stack[frameIndex].storage!.withStorageView { view in
                isFieldPresent = view.isPresent(field)
            }
            guard isFieldPresent else { continue }

            let nodeIndex = stack[frameIndex].nodeIndex
            if let childNodeIndex = trie.nodes[nodeIndex].children.childNodeIndex(for: field.fieldNumber) {
                if trie.nodes[childNodeIndex].isLeaf {
                    // Entire field is covered by the mask; keep it untouched.
                    continue
                }
                // Non-leaf node: already validated as a singular message or group field.
                // Descend read-only first; only unique along the active path if a descendant
                // actually clears a field.
                var subHeapStorage: MessageStorage?
                stack[frameIndex].storage!.withStorageView { view in
                    subHeapStorage = view.heapStorage(forAssumedPresentSingularMessageField: field)?
                        .takeUnretainedValue()
                }
                if let subStorage = subHeapStorage {
                    stack.append(
                        Frame(
                            storage: subStorage,
                            fieldInParent: field,
                            nodeIndex: childNodeIndex,
                            fieldIterator: subStorage.schema.makeFieldIterator()
                        )
                    )
                } else {
                    // Inline leaf submessage (cannot contain submessage fields): check read-only
                    // first, then unique the active path and trim inline if needed.
                    var subNeedsTrim = false
                    stack[frameIndex].storage!.withStorageView { view in
                        subNeedsTrim = view.submessageNeedsTrim(
                            field,
                            keeping: trie,
                            childNodeIndex: childNodeIndex
                        )
                    }
                    if subNeedsTrim {
                        ensureUniquePath(through: frameIndex)
                        stack[frameIndex].storage!.withUniqueMutableStorageView { parentView in
                            if parentView.trimSubmessage(field, keeping: trie, childNodeIndex: childNodeIndex) {
                                changed = true
                            }
                        }
                    }
                }
            } else {
                ensureUniquePath(through: frameIndex)
                stack[frameIndex].storage!.withUniqueMutableStorageView { view in
                    if view.clearFieldForMask(field) {
                        changed = true
                    }
                }
            }
        }
        return changed
    }

    /// Iteratively merges all present fields, extensions, and unknown fields for each pending message or `RareStorage`
    /// pair on `stack`, matching C++ `Message::MergeFrom` semantics in O(1) native stack depth (including deeply nested
    /// heap-backed and extensible inline-backed extension/MessageSet graphs).
    internal static func drainPendingMerges(
        _ stack: inout [PendingFieldMaskMerge]
    ) {
        while let item = stack.popLast() {
            switch item {
            case .message(let dest, let source):
                dest.withUniqueMutableStorageView { destView in
                    source.withStorageView { srcView in
                        destView.mergeAllPresentFieldsStep(from: srcView, pendingMerges: &stack)
                    }
                }
            case .rare(let dest, let source):
                dest.mergeAllPresentExtensions(from: source, pendingMerges: &stack)
            }
        }
    }
}

/// Worklist entry for iterative `FieldMask` whole-message and extension merges.
internal enum PendingFieldMaskMerge {
    case message(dest: MessageStorage, source: MessageStorage)
    case rare(dest: RareStorage, source: RareStorage)
}

extension MessageStorageView {
    /// Read-only check returning `true` if trimming this message to `trie` at `nodeIndex` would clear at least one
    /// present field.
    ///
    /// Used before entering `MutableMessageStorageView` (at both the root and each non-leaf submessage) so untouched
    /// messages and submessages are never copy-on-write duplicated.
    internal func needsTrim(keeping trie: FieldMaskTrie, nodeIndex: Int = 0) -> Bool {
        var iterator = withSchema { $0.makeFieldIterator() }
        while let field = iterator.next() {
            guard isPresent(field) else { continue }
            if let childNodeIndex = trie.nodes[nodeIndex].children.childNodeIndex(for: field.fieldNumber) {
                if trie.nodes[childNodeIndex].isLeaf {
                    continue
                }
                if submessageNeedsTrim(field, keeping: trie, childNodeIndex: childNodeIndex) {
                    return true
                }
            } else {
                return true
            }
        }
        return false
    }

    internal func submessageNeedsTrim(
        _ field: MessageSchema.Field,
        keeping trie: FieldMaskTrie,
        childNodeIndex: Int
    ) -> Bool {
        singularSubmessageStorageView(forAssumedPresentField: field)
            .needsTrim(keeping: trie, nodeIndex: childNodeIndex)
    }
}

extension MutableMessageStorageView {
    private struct TrieMergeContext {
        var source: MessageStorageView?
        var trie: UnsafePointer<FieldMaskTrie>
        var nodeIndex: Int
        var mergeOptions: Google_Protobuf_FieldMask.MergeOptions
    }

    /// Merges fields specified by a validated `FieldMaskTrie` from another message storage view into this one.
    ///
    /// Used for inline-backed root or leaf messages (which have no submessage fields) and custom `Message` storage.
    internal func merge(
        from source: MessageStorageView?,
        trie: FieldMaskTrie,
        nodeIndex: Int = 0,
        mergeOptions: Google_Protobuf_FieldMask.MergeOptions
    ) {
        var pendingMerges: [PendingFieldMaskMerge] = []
        var childIndex = 0
        while let child = trie.nodes[nodeIndex].children.child(at: childIndex) {
            childIndex &+= 1
            let field = child.field

            if trie.nodes[child.nodeIndex].isLeaf {
                mergeLeafField(
                    field,
                    from: source,
                    mergeOptions: mergeOptions,
                    pendingMerges: &pendingMerges
                )
                if !pendingMerges.isEmpty {
                    MessageStorage.drainPendingMerges(&pendingMerges)
                }
            } else {
                // Non-leaf path: already validated as a singular message or group field.
                guard trie.nodes[child.nodeIndex].hasResolvedLeaf else { continue }
                let sourceIsPresent = source?.isPresent(field) ?? false
                if sourceIsPresent {
                    mergeNonLeafInlineSubmessage(
                        field,
                        from: source,
                        trie: trie,
                        childNodeIndex: child.nodeIndex,
                        mergeOptions: mergeOptions
                    )
                } else if isPresent(field) {
                    mergeNonLeafInlineSubmessage(
                        field,
                        from: nil,
                        trie: trie,
                        childNodeIndex: child.nodeIndex,
                        mergeOptions: mergeOptions
                    )
                }
            }
        }
    }

    internal func mergeLeafField(
        _ field: MessageSchema.Field,
        from source: MessageStorageView?,
        mergeOptions: Google_Protobuf_FieldMask.MergeOptions,
        pendingMerges: inout [PendingFieldMaskMerge]
    ) {
        let sourceIsPresent = source?.isPresent(field) ?? false
        switch field.fieldMode.cardinality {
        case .map, .array:
            if sourceIsPresent {
                mergeRepeatedOrMapField(
                    field,
                    from: source!,
                    replace: mergeOptions.replaceRepeatedFields || !isPresent(field),
                    pendingMerges: &pendingMerges
                )
            } else if mergeOptions.replaceRepeatedFields {
                clearFieldForMask(field)
            }

        case .scalar:
            switch field.rawFieldType {
            case .group, .message:
                if mergeOptions.replaceMessageFields {
                    if sourceIsPresent {
                        copySingularMessageField(field, from: source!)
                    } else {
                        clearFieldForMask(field)
                    }
                } else if sourceIsPresent {
                    if isPresent(field) {
                        mergePresentSingularMessageField(
                            field,
                            from: source!,
                            pendingMerges: &pendingMerges
                        )
                    } else {
                        copySingularMessageField(field, from: source!)
                    }
                }

            default:
                if sourceIsPresent {
                    copyScalarField(field, from: source!)
                } else {
                    clearFieldForMask(field)
                }
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    internal func mergeNonLeafInlineSubmessage(
        _ field: MessageSchema.Field,
        from source: MessageStorageView?,
        trie: FieldMaskTrie,
        childNodeIndex: Int,
        mergeOptions: Google_Protobuf_FieldMask.MergeOptions
    ) {
        if let source {
            withUnsafePointer(to: trie) { triePtr in
                let srcSub = source.singularSubmessageStorageView(forAssumedPresentField: field)
                var innerCtx = TrieMergeContext(
                    source: srcSub,
                    trie: triePtr,
                    nodeIndex: childNodeIndex,
                    mergeOptions: mergeOptions
                )
                withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                    visitMutableSingularMessageField(
                        field,
                        context: UnsafeMutableRawPointer(innerPtr),
                        visitor: { destSub, rawInner in
                            let inner = rawInner.assumingMemoryBound(to: TrieMergeContext.self)
                            destSub.pointee.merge(
                                from: inner.pointee.source,
                                trie: inner.pointee.trie.pointee,
                                nodeIndex: inner.pointee.nodeIndex,
                                mergeOptions: inner.pointee.mergeOptions
                            )
                            return true
                        }
                    )
                }
            }
        } else {
            withUnsafePointer(to: trie) { triePtr in
                var innerCtx = TrieMergeContext(
                    source: nil,
                    trie: triePtr,
                    nodeIndex: childNodeIndex,
                    mergeOptions: mergeOptions
                )
                withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                    visitMutableSingularMessageField(
                        field,
                        context: UnsafeMutableRawPointer(innerPtr),
                        visitor: { destSub, rawInner in
                            let inner = rawInner.assumingMemoryBound(to: TrieMergeContext.self)
                            destSub.pointee.merge(
                                from: nil,
                                trie: inner.pointee.trie.pointee,
                                nodeIndex: inner.pointee.nodeIndex,
                                mergeOptions: inner.pointee.mergeOptions
                            )
                            return true
                        }
                    )
                }
            }
        }
    }

    /// Removes any field not represented in `trie` starting at `nodeIndex`, checking each non-leaf submessage read-only
    /// before mutating it so untouched submessages are never CoW-copied.
    internal func trim(keeping trie: FieldMaskTrie, nodeIndex: Int = 0) -> Bool {
        var changed = false
        var iterator = withSchema { $0.makeFieldIterator() }
        while let field = iterator.next() {
            guard isPresent(field) else { continue }
            if let childNodeIndex = trie.nodes[nodeIndex].children.childNodeIndex(for: field.fieldNumber) {
                if trie.nodes[childNodeIndex].isLeaf {
                    continue
                }
                guard readOnly.submessageNeedsTrim(field, keeping: trie, childNodeIndex: childNodeIndex) else {
                    continue
                }
                if trimSubmessage(field, keeping: trie, childNodeIndex: childNodeIndex) {
                    changed = true
                }
            } else {
                if clearFieldForMask(field) {
                    changed = true
                }
            }
        }
        return changed
    }

    internal func trimSubmessage(
        _ field: MessageSchema.Field,
        keeping trie: FieldMaskTrie,
        childNodeIndex: Int
    ) -> Bool {
        var subChanged = false
        withUnsafePointer(to: trie) { triePtr in
            var ctx = (trie: triePtr, nodeIndex: childNodeIndex, changed: false)
            withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                visitMutableSingularMessageField(
                    field,
                    context: UnsafeMutableRawPointer(ctxPtr),
                    visitor: { subView, rawCtx in
                        let c = rawCtx.assumingMemoryBound(
                            to: (trie: UnsafePointer<FieldMaskTrie>, nodeIndex: Int, changed: Bool).self
                        )
                        c.pointee.changed = subView.pointee.trim(
                            keeping: c.pointee.trie.pointee,
                            nodeIndex: c.pointee.nodeIndex
                        )
                        return true
                    }
                )
            }
            subChanged = ctx.changed
        }
        return subChanged
    }

    /// Merges all present fields, extensions, and unknown fields from `source` into `self`, matching C++
    /// `Message::MergeFrom` semantics, using an iterative worklist for nested submessages and extensions.
    internal func mergeAllPresentFields(from source: MessageStorageView) {
        var pendingMerges: [PendingFieldMaskMerge] = []
        mergeAllPresentFieldsStep(from: source, pendingMerges: &pendingMerges)
        if !pendingMerges.isEmpty {
            MessageStorage.drainPendingMerges(&pendingMerges)
        }
    }

    internal func mergeAllPresentFieldsStep(
        from source: MessageStorageView,
        pendingMerges: inout [PendingFieldMaskMerge]
    ) {
        var iterator = withSchema { $0.makeFieldIterator() }
        while let field = iterator.next() {
            guard source.isPresent(field) else { continue }

            switch field.fieldMode.cardinality {
            case .map, .array:
                mergeRepeatedOrMapField(
                    field,
                    from: source,
                    replace: !isPresent(field),
                    pendingMerges: &pendingMerges
                )

            case .scalar:
                switch field.rawFieldType {
                case .group, .message:
                    if isPresent(field) {
                        mergePresentSingularMessageField(
                            field,
                            from: source,
                            pendingMerges: &pendingMerges
                        )
                    } else {
                        copySingularMessageField(field, from: source)
                    }

                default:
                    copyScalarField(field, from: source)
                }

            default:
                preconditionFailure("Unreachable")
            }
        }

        if let sourceRare = source.rareStorage,
            sourceRare.hasExtensions || !sourceRare.unknownFields.data.isEmpty
        {
            let destRare = uniqueRareStorage()
            if !sourceRare.unknownFields.data.isEmpty {
                destRare.unknownFields.append(protobufData: sourceRare.unknownFields.data)
            }
            if sourceRare.hasExtensions {
                pendingMerges.append(.rare(dest: destRare, source: sourceRare))
            }
        }
    }

    private func mergePresentSingularMessageField(
        _ field: MessageSchema.Field,
        from source: MessageStorageView,
        pendingMerges: inout [PendingFieldMaskMerge]
    ) {
        if let srcSub = source.heapStorage(forAssumedPresentSingularMessageField: field)?.takeUnretainedValue(),
            let destSub = uniqueHeapStorage(forSingularMessageField: field)?.takeUnretainedValue()
        {
            pendingMerges.append(.message(dest: destSub, source: srcSub))
            return
        }
        let srcCopy = source.singularSubmessageStorageView(forAssumedPresentField: field)
        withUnsafeMutablePointer(to: &pendingMerges) { pendingPtr in
            var ctx = (source: srcCopy, pendingPtr: pendingPtr)
            withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                visitMutableSingularMessageField(
                    field,
                    context: UnsafeMutableRawPointer(ctxPtr),
                    visitor: { destSub, rawCtx in
                        let c = rawCtx.assumingMemoryBound(
                            to: (
                                source: MessageStorageView,
                                pendingPtr: UnsafeMutablePointer<[PendingFieldMaskMerge]>
                            ).self
                        )
                        destSub.pointee.mergeAllPresentFieldsStep(
                            from: c.pointee.source,
                            pendingMerges: &c.pointee.pendingPtr.pointee
                        )
                        return true
                    }
                )
            }
        }
    }

    /// Merges a present repeated or map field from `source` into this storage.
    private func mergeRepeatedOrMapField(
        _ field: MessageSchema.Field,
        from source: MessageStorageView,
        replace: Bool,
        pendingMerges: inout [PendingFieldMaskMerge]
    ) {
        switch field.fieldMode.cardinality {
        case .map:
            if replace {
                deinitializeField(field)
                let mapSchema = messageSchema(for: field)
                mapSchema.invokeWitness(
                    .mapCopyInitialize(
                        source: source.rawPointer(for: field),
                        destination: rawPointer(for: field)
                    )
                )
                setPresence(of: field)
            } else {
                // Insert the map entries from the source into the destination (overwriting any that
                // have matching keys).
                source.forEachMapEntry(in: field, useDeterministicOrdering: false) { entryView in
                    insertMapEntry(in: field, from: entryView)
                    return .continue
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
                        clearFieldForMask(field)
                    }
                    return
                }
                if replace {
                    deinitializeField(field)
                    let resolvedEnumSchema = enumSchema(for: field)
                    resolvedEnumSchema.invokeWitness(
                        .arrayCopyInitialize(
                            source: source.rawPointer(for: field),
                            destination: rawPointer(for: field)
                        )
                    )
                    setPresence(of: field)
                } else {
                    source.forEachRawValue(inAssumedPresentRepeatedEnumField: field) { rawValue in
                        appendEnumValue(withRawValue: rawValue, toRepeatedEnumField: field)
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
                let count = source.elementCount(forAssumedPresentRepeatedMessageField: field)
                if count == 0 {
                    if replace {
                        clearFieldForMask(field)
                    }
                    return
                }
                if replace {
                    deinitializeField(field)
                    let submessageSchema = messageSchema(for: field)
                    submessageSchema.invokeWitness(
                        .arrayCopyInitialize(
                            source: source.rawPointer(for: field),
                            destination: rawPointer(for: field)
                        )
                    )
                    setPresence(of: field)
                } else {
                    for i in 0..<count {
                        if let srcElem = source.heapStorage(
                            forAssumedPresentRepeatedMessageElementAt: i,
                            in: field
                        )?.takeUnretainedValue(),
                            let destElem = appendUniqueHeapStorage(
                                toRepeatedMessageField: field
                            )?.takeUnretainedValue()
                        {
                            pendingMerges.append(.message(dest: destElem, source: srcElem))
                            continue
                        }
                        withUnsafeMutablePointer(to: &pendingMerges) { pendingPtr in
                            var outerCtx = (destView: self, field: field, pendingPtr: pendingPtr)
                            withUnsafeMutablePointer(to: &outerCtx) { outerPtr in
                                source.visitAssumedPresentRepeatedMessageElement(
                                    at: i,
                                    in: field,
                                    context: UnsafeMutableRawPointer(outerPtr),
                                    visitor: { srcElem, rawOuter in
                                        let outer = rawOuter.assumingMemoryBound(
                                            to: (
                                                destView: MutableMessageStorageView,
                                                field: MessageSchema.Field,
                                                pendingPtr: UnsafeMutablePointer<[PendingFieldMaskMerge]>
                                            ).self
                                        )
                                        var innerCtx = (
                                            source: srcElem.pointee,
                                            pendingPtr: outer.pointee.pendingPtr
                                        )
                                        withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                                            outer.pointee.destView.visitNewlyAppendedRepeatedMessageElement(
                                                in: outer.pointee.field,
                                                context: UnsafeMutableRawPointer(innerPtr),
                                                visitor: { destElem, rawInner in
                                                    let inner = rawInner.assumingMemoryBound(
                                                        to: (
                                                            source: MessageStorageView,
                                                            pendingPtr: UnsafeMutablePointer<[PendingFieldMaskMerge]>
                                                        ).self
                                                    )
                                                    destElem.pointee.mergeAllPresentFieldsStep(
                                                        from: inner.pointee.source,
                                                        pendingMerges: &inner.pointee.pendingPtr.pointee
                                                    )
                                                    return true
                                                }
                                            )
                                        }
                                    }
                                )
                            }
                        }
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
    private func copyScalarField(_ field: MessageSchema.Field, from source: MessageStorageView) {
        switch field.rawFieldType {
        case .bool:
            updateValue(of: field, to: source.value(of: field) as Bool)

        case .bytes:
            updateValue(of: field, to: source.value(of: field) as Data)

        case .enum:
            updateValue(of: field, to: source.value(of: field) as Int32)

        case .int32, .sfixed32, .sint32:
            updateValue(of: field, to: source.value(of: field) as Int32)

        case .int64, .sfixed64, .sint64:
            updateValue(of: field, to: source.value(of: field) as Int64)

        case .double:
            updateValue(of: field, to: source.value(of: field) as Double)

        case .float:
            updateValue(of: field, to: source.value(of: field) as Float)

        case .string:
            updateValue(of: field, to: source.value(of: field) as String)

        case .uint32, .fixed32:
            updateValue(of: field, to: source.value(of: field) as UInt32)

        case .uint64, .fixed64:
            updateValue(of: field, to: source.value(of: field) as UInt64)

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Replaces a singular message or group field in this storage with a CoW copy of the present field in `source`,
    /// properly deinitializing any previously set field or oneof member.
    private func copySingularMessageField(_ field: MessageSchema.Field, from source: MessageStorageView) {
        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit:
            if isPresent(field) {
                deinitializeFieldForced(field)
            }
        case .oneOfMember(let oneofOffset):
            clearPopulatedOneofMember(at: oneofOffset)
        }
        let obj = source.rawPointer(for: field).load(as: Unmanaged<AnyObject>.self)
        _ = obj.retain()
        rawPointer(for: field).storeBytes(of: obj, as: Unmanaged<AnyObject>.self)
        setPresence(of: field)
    }

    /// Merges the values of a repeated field from the source into the destination.
    private func mergeRepeatedField<T>(
        _ field: MessageSchema.Field,
        from source: MessageStorageView,
        replace: Bool,
        type: [T].Type
    ) {
        let sourcePointer = source.rawPointer(for: field).bindMemory(to: [T].self, capacity: 1)
        if sourcePointer.pointee.isEmpty {
            if replace {
                clearFieldForMask(field)
            }
            return
        }
        let destinationPointer = rawPointer(for: field).bindMemory(to: [T].self, capacity: 1)
        if replace {
            // Deinitialize the field (a no-op if it's not already present) and then copy-initialize
            // the new value.
            deinitializeField(field)
            destinationPointer.initialize(to: sourcePointer.pointee)
            setPresence(of: field)
        } else {
            // Append the new elements to the existing array.
            destinationPointer.pointee.append(contentsOf: sourcePointer.pointee)
        }
    }

    /// Updates the presence of the given field to indicate that it is set.
    private func setPresence(of field: MessageSchema.Field) {
        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit(let byteOffset, let mask):
            _ = updatePresence(hasBit: (byteOffset, mask), willBeSet: true)
        case .oneOfMember(let oneofOffset):
            _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
        }
    }

    /// Clears the value of a field and returns a value indicating whether that changed the message.
    @discardableResult
    internal func clearFieldForMask(_ field: MessageSchema.Field) -> Bool {
        guard isPresent(field) else { return false }

        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit(let byteOffset, let mask):
            deinitializeFieldForced(field)
            _ = updatePresence(hasBit: (byteOffset, mask), willBeSet: false)
            if !slotsArePreinitialized || field.storageBucket == .stable {
                let byteCount: Int
                switch field.fieldMode.cardinality {
                case .scalar:
                    byteCount = field.scalarStride
                case .array, .map:
                    byteCount = MemoryLayout<UnsafeRawPointer>.stride
                default:
                    preconditionFailure("Unreachable")
                }
                zeroOut(pointer: rawPointer(for: field), count: byteCount)
            }

        case .oneOfMember(let oneofOffset):
            clearPopulatedOneofMember(at: oneofOffset)
        }
        return true
    }
}

extension RareStorage {
    /// Merges all extension values from `source` into this storage, matching C++ `ExtensionSet::MergeFrom` semantics.
    ///
    /// Nested heap-backed message extensions and any nested `RareStorage` on inline-backed message extensions (such as
    /// `MessageSet` or extensible inline messages) are pushed onto `pendingMerges` so arbitrarily deep extension graphs
    /// merge iteratively in O(1) native stack depth.
    internal func mergeAllPresentExtensions(
        from source: RareStorage,
        pendingMerges: inout [PendingFieldMaskMerge]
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
                            let subSchema = ext.messageSchema
                            destValue.withUnsafeMutableStoragePointer { destPtr in
                                if subSchema.isHeapBacked {
                                    srcValue.withUnsafeStoragePointer { srcPtr in
                                        for i in 0..<count {
                                            var srcStorage: Unmanaged<MessageStorage>?
                                            withUnsafeMutablePointer(to: &srcStorage) {
                                                subSchema.invokeWitness(
                                                    .arrayElementGetHeapStorage(
                                                        pointer: srcPtr,
                                                        index: i,
                                                        result: $0
                                                    )
                                                )
                                            }
                                            if let srcStorage {
                                                var destStorage: Unmanaged<MessageStorage>?
                                                withUnsafeMutablePointer(to: &destStorage) {
                                                    subSchema.invokeWitness(
                                                        .arrayAppendUniqueHeapStorage(
                                                            pointer: destPtr,
                                                            result: $0
                                                        )
                                                    )
                                                }
                                                if let destStorage {
                                                    pendingMerges.append(
                                                        .message(
                                                            dest: destStorage.takeUnretainedValue(),
                                                            source: srcStorage.takeUnretainedValue()
                                                        )
                                                    )
                                                    continue
                                                }
                                            }
                                            withUnsafeMutablePointer(to: &pendingMerges) { pendingPtr in
                                                var outerCtx = (
                                                    destPtr: destPtr,
                                                    schema: subSchema,
                                                    pendingPtr: pendingPtr
                                                )
                                                withUnsafeMutablePointer(to: &outerCtx) { outerPtr in
                                                    srcValue.visitRepeatedMessageElementStorageView(
                                                        at: i,
                                                        context: UnsafeMutableRawPointer(outerPtr),
                                                        visitor: { srcElem, rawOuter in
                                                            let outer = rawOuter.assumingMemoryBound(
                                                                to: (
                                                                    destPtr: UnsafeMutableRawPointer,
                                                                    schema: MessageSchema,
                                                                    pendingPtr: UnsafeMutablePointer<
                                                                        [PendingFieldMaskMerge]
                                                                    >
                                                                ).self
                                                            )
                                                            var innerCtx = (
                                                                source: srcElem.pointee,
                                                                pendingPtr: outer.pointee.pendingPtr
                                                            )
                                                            withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                                                                outer.pointee.schema.invokeWitness(
                                                                    .arrayAppendAndVisit(
                                                                        pointer: outer.pointee.destPtr,
                                                                        context: UnsafeMutableRawPointer(innerPtr),
                                                                        visitor: { destElem, rawInner in
                                                                            let inner = rawInner.assumingMemoryBound(
                                                                                to: (
                                                                                    source: MessageStorageView,
                                                                                    pendingPtr: UnsafeMutablePointer<
                                                                                        [PendingFieldMaskMerge]
                                                                                    >
                                                                                ).self
                                                                            )
                                                                            destElem.pointee.mergeAllPresentFieldsStep(
                                                                                from: inner.pointee.source,
                                                                                pendingMerges:
                                                                                    &inner.pointee.pendingPtr.pointee
                                                                            )
                                                                            return true
                                                                        }
                                                                    )
                                                                )
                                                            }
                                                        }
                                                    )
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    withUnsafeMutablePointer(to: &pendingMerges) { pendingPtr in
                                        var outerCtx = (
                                            destPtr: destPtr,
                                            schema: subSchema,
                                            pendingPtr: pendingPtr
                                        )
                                        withUnsafeMutablePointer(to: &outerCtx) { outerPtr in
                                            for i in 0..<count {
                                                srcValue.visitRepeatedMessageElementStorageView(
                                                    at: i,
                                                    context: UnsafeMutableRawPointer(outerPtr),
                                                    visitor: { srcElem, rawOuter in
                                                        let outer = rawOuter.assumingMemoryBound(
                                                            to: (
                                                                destPtr: UnsafeMutableRawPointer,
                                                                schema: MessageSchema,
                                                                pendingPtr: UnsafeMutablePointer<
                                                                    [PendingFieldMaskMerge]
                                                                >
                                                            ).self
                                                        )
                                                        var innerCtx = (
                                                            source: srcElem.pointee,
                                                            pendingPtr: outer.pointee.pendingPtr
                                                        )
                                                        withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                                                            outer.pointee.schema.invokeWitness(
                                                                .arrayAppendAndVisit(
                                                                    pointer: outer.pointee.destPtr,
                                                                    context: UnsafeMutableRawPointer(innerPtr),
                                                                    visitor: { destElem, rawInner in
                                                                        let inner = rawInner.assumingMemoryBound(
                                                                            to: (
                                                                                source: MessageStorageView,
                                                                                pendingPtr: UnsafeMutablePointer<
                                                                                    [PendingFieldMaskMerge]
                                                                                >
                                                                            ).self
                                                                        )
                                                                        destElem.pointee.mergeAllPresentFieldsStep(
                                                                            from: inner.pointee.source,
                                                                            pendingMerges:
                                                                                &inner.pointee.pendingPtr.pointee
                                                                        )
                                                                        return true
                                                                    }
                                                                )
                                                            )
                                                        }
                                                    }
                                                )
                                            }
                                        }
                                    }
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
                            let subSchema = ext.messageSchema
                            if subSchema.isHeapBacked {
                                let destSub: MessageStorage = destValue.withUnsafeMutableStoragePointer { destPtr in
                                    let slot = destPtr.bindMemory(to: MessageStorage.self, capacity: 1)
                                    MessageStorage.ensureUnique(&slot.pointee)
                                    return slot.pointee
                                }
                                let srcSub: MessageStorage = srcValue.withUnsafeStoragePointer { srcPtr in
                                    srcPtr.load(as: Unmanaged<MessageStorage>.self).takeUnretainedValue()
                                }
                                pendingMerges.append(.message(dest: destSub, source: srcSub))
                            } else {
                                withUnsafeMutablePointer(to: &pendingMerges) { pendingPtr in
                                    destValue.withUnsafeMutableStoragePointer { destPtr in
                                        srcValue.withSingularMessageStorageView { srcSub in
                                            var innerCtx = (source: srcSub, pendingPtr: pendingPtr)
                                            withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                                                subSchema.invokeWitness(
                                                    .directMessageWithMutableStorageView(
                                                        pointer: destPtr,
                                                        context: UnsafeMutableRawPointer(innerPtr),
                                                        visitor: { destSub, rawInner in
                                                            let inner = rawInner.assumingMemoryBound(
                                                                to: (
                                                                    source: MessageStorageView,
                                                                    pendingPtr: UnsafeMutablePointer<
                                                                        [PendingFieldMaskMerge]
                                                                    >
                                                                ).self
                                                            )
                                                            destSub.pointee.mergeAllPresentFieldsStep(
                                                                from: inner.pointee.source,
                                                                pendingMerges: &inner.pointee.pendingPtr.pointee
                                                            )
                                                            return true
                                                        }
                                                    )
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            return true
                        } ?? false
                    if !merged {
                        let destValue = ExtensionValueStorage(initializingSchema: ext) { destPtr in
                            srcValue.withUnsafeStoragePointer { srcPtr in
                                ext.messageSchema.invokeWitness(
                                    .directMessageCopyInitialize(source: srcPtr, destination: destPtr)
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
