// Sources/SwiftProtobuf/Message+FieldMask.swift - Message field mask extensions
//
// Copyright (c) 2014 - 2023 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Extend the Message types with FieldMask utilities.
///
// -----------------------------------------------------------------------------

// TODO: Re-implement these using a reflection API.

extension Google_Protobuf_FieldMask {

    /// Defines available options for merging two messages.
    public struct MergeOptions {
        /// The default merging behavior will append entries from the source repeated field to the destination repeated
        /// field. If you only want to keep the entries from the source repeated field, set this flag to true.
        public var replaceRepeatedFields: Bool

        /// When merging message fields, the default behavior is to merge the content of two message fields together. If
        /// you instead want to use the field from the source message to replace the corresponding field in the
        /// destination message, set this flag to true. When this flag is set, specified submessage fields that are
        /// missing in source will be cleared in destination.
        public var replaceMessageFields: Bool

        public init() {
            self.replaceRepeatedFields = false
            self.replaceMessageFields = false
        }
    }
}

#if FieldMaskUtilities

extension GeneratedMessage {
    /// Checks whether the given path is valid for this message type.
    public static func isPathValid(_ path: String) -> Bool {
        messageSchema.isPathValid(path)
    }
}

extension Message {
    /// Merges fields specified in a FieldMask into another message.
    ///
    /// - Parameters:
    ///   - source: Message that should be merged to the original one.
    ///   - fieldMask: FieldMask specifies which fields should be merged.
    ///   - mergeOption: Options that customize how the fields are merged.
    public mutating func merge(
        from source: Self,
        fieldMask: Google_Protobuf_FieldMask,
        mergeOption: Google_Protobuf_FieldMask.MergeOptions = .init()
    ) throws {
        guard !fieldMask.paths.isEmpty else { return }
        let trie = try withStorageView { try FieldMaskTrie(mergePaths: fieldMask.paths, rootSchema: $0.schema) }
        guard trie.hasResolvedLeaf else { return }
        if let destRaw = _protobuf_ensureUniqueHeapStorage(accessToken: MessageStorageToken()),
            let srcRaw = source._protobuf_heapStorage(accessToken: MessageStorageToken())
        {
            defer {
                _fixLifetime(self)
                _fixLifetime(source)
            }
            assert(destRaw._withUnsafeGuaranteedRef { $0 is MessageStorage })
            assert(srcRaw._withUnsafeGuaranteedRef { $0 is MessageStorage })
            unsafeBitCast(destRaw, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef { destStorage in
                unsafeBitCast(srcRaw, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef { srcStorage in
                    MessageStorage.merge(
                        into: destStorage,
                        from: srcStorage,
                        trie: trie,
                        mergeOptions: mergeOption
                    )
                }
            }
            return
        }
        withMutableStorageView { destView in
            source.withStorageView { srcView in
                destView.merge(from: srcView, trie: trie, mergeOptions: mergeOption)
            }
        }
    }

    /// Removes from 'message' any field that is not represented in the given FieldMask. If the FieldMask is empty, does
    /// nothing.
    ///
    /// - Parameter fieldMask: FieldMask specifies which fields should be kept.
    /// - Returns: Boolean determines if the message is modified
    @discardableResult
    public mutating func trim(keeping fieldMask: Google_Protobuf_FieldMask) -> Bool {
        guard let trie = withStorageView({ FieldMaskTrie(trimPaths: fieldMask.paths, rootSchema: $0.schema) }) else {
            return false
        }
        if _protobuf_heapStorage(accessToken: MessageStorageToken()) != nil {
            return MessageStorage.trim(
                root: {
                    unsafeDowncast(
                        self._protobuf_heapStorage(accessToken: MessageStorageToken())!.takeUnretainedValue(),
                        to: MessageStorage.self
                    )
                },
                ensureUniqueRoot: {
                    unsafeDowncast(
                        self._protobuf_ensureUniqueHeapStorage(accessToken: MessageStorageToken())!
                            .takeUnretainedValue(),
                        to: MessageStorage.self
                    )
                },
                keeping: trie
            )
        }
        guard withStorageView({ $0.needsTrim(keeping: trie) }) else {
            return false
        }
        return withMutableStorageView { $0.trim(keeping: trie) }
    }
}

#endif
