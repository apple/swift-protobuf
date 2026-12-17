// Sources/SwiftProtobufPluginLibrary/SourceAnnotation.swift - Source annotations
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Types for associating UTF-8 byte ranges in generated source code with their originating `.proto` descriptor paths
/// (`Google_Protobuf_GeneratedCodeInfo`).
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf

/// Metadata associating an emitted span of generated source code with an element in an originating `.proto` file.
public struct SourceAnnotation: Sendable, Hashable {
    /// The filesystem path to the originating `.proto` file (for example, `FileDescriptor.name`).
    public var sourceFile: String

    /// The path to the element in the originating `.proto` file, matching
    /// `Google_Protobuf_SourceCodeInfo.Location.path`.
    public var path: [Int32]

    /// Optional semantic describing how the generated symbol relates to the `.proto` element.
    public var semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic?

    /// Creates a source annotation with explicit `.proto` file, path, and optional semantic.
    public init(
        sourceFile: String,
        path: [Int32],
        semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic? = nil
    ) {
        self.sourceFile = sourceFile
        self.path = path
        self.semantic = semantic
    }

    /// Creates a source annotation from any descriptor conforming to `ProvidesLocationPath`.
    public init<T: ProvidesLocationPath>(
        for descriptor: T,
        semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic? = nil
    ) {
        var indexPath = IndexPath()
        descriptor.getLocationPath(path: &indexPath)
        self.sourceFile = descriptor.file?.name ?? ""
        self.path = indexPath.map { Int32($0) }
        self.semantic = semantic
    }
}

extension ProvidesLocationPath {
    /// Returns a `SourceAnnotation` pointing to this descriptor's location in its `.proto` file.
    public func sourceAnnotation(
        semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic? = nil
    ) -> SourceAnnotation {
        SourceAnnotation(for: self, semantic: semantic)
    }
}

/// Receives UTF-8 byte-offset source annotations recorded by a `SourcePrinter`.
public protocol SourceAnnotationCollector {
    /// Records an annotation spanning `[beginByteOffset, endByteOffset)` in the printer's UTF-8 output.
    mutating func addAnnotation(
        beginByteOffset: Int,
        endByteOffset: Int,
        annotation: SourceAnnotation
    )
}

/// A `SourceAnnotationCollector` that accumulates annotations into a `Google_Protobuf_GeneratedCodeInfo`.
public struct GeneratedCodeInfoAnnotationCollector: SourceAnnotationCollector, Sendable, Hashable {
    private var annotations: [Google_Protobuf_GeneratedCodeInfo.Annotation] = []

    /// The collected `GeneratedCodeInfo` message.
    public var generatedCodeInfo: Google_Protobuf_GeneratedCodeInfo {
        var info = Google_Protobuf_GeneratedCodeInfo()
        info.annotation = annotations
        return info
    }

    /// Creates an empty collector.
    public init() {}

    public mutating func addAnnotation(
        beginByteOffset: Int,
        endByteOffset: Int,
        annotation: SourceAnnotation
    ) {
        guard
            beginByteOffset >= 0,
            endByteOffset >= beginByteOffset,
            let begin = Int32(exactly: beginByteOffset),
            let end = Int32(exactly: endByteOffset)
        else {
            return
        }
        var protoAnnotation = Google_Protobuf_GeneratedCodeInfo.Annotation()
        protoAnnotation.sourceFile = annotation.sourceFile
        protoAnnotation.path = annotation.path
        protoAnnotation.begin = begin
        protoAnnotation.end = end
        if let semantic = annotation.semantic {
            protoAnnotation.semantic = semantic
        }
        annotations.append(protoAnnotation)
    }
}
