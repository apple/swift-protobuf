// Sources/SwiftProtobuf/RareStorage+Witnesses.swift - Message/enum witness helpers for extensions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Helper methods for calling message and enum witness functions on extension fields via scoped `MessageStorageView` /
/// `MutableMessageStorageView` visitors.
///
// -----------------------------------------------------------------------------

// MARK: - Message witness helpers

extension RareStorage {
    /// Invokes `body` with a read-only `MessageStorageView` of an assumed-present singular message extension field.
    func withAssumedPresentSingularMessageStorageView<Result>(
        _ ext: ExtensionSchema,
        _ body: (MessageStorageView) throws -> Result
    ) rethrows -> Result {
        let result: Result? = try withStoredValue(for: ext) { value in
            try value.withSingularMessageStorageView(body)
        }
        guard let result else {
            preconditionFailure("Singular message extension field must be present")
        }
        return result
    }

    /// Ensures the singular message extension `ext` is present and uniquely owned, and invokes `visitor` with its
    /// `MutableMessageStorageView`.
    ///
    /// If the extension was absent and `visitor` returns `false`, the extension is not inserted.
    @inline(never)
    func visitMutableSingularMessageField(
        _ ext: ExtensionSchema,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        let found: Void? = withMutableStoredValue(for: ext) { value in
            value.withUnsafeMutableStoragePointer { ptr in
                ext.messageSchema.invokeWitness(
                    .directMessageWithMutableStorageView(pointer: ptr, context: context, visitor: visitor)
                )
            }
        }
        if found == nil {
            enum VisitorAborted: Error { case aborted }
            if let value = try? ExtensionValueStorage(
                initializingSchema: ext,
                with: { ptr in
                    var req = MutableVisitRequest(context: context, visitor: visitor)
                    withUnsafeMutablePointer(to: &req) { reqPtr in
                        ext.messageSchema.invokeWitness(
                            .directMessageInitializeAndVisit(pointer: ptr, request: reqPtr)
                        )
                    }
                    if !req.succeeded {
                        throw VisitorAborted.aborted
                    }
                }
            ) {
                setStoredValue(value)
            }
        }
    }

    /// Invokes `visitor` with a read-only `MessageStorageView` for each element in an assumed-present repeated message
    /// extension field.
    func forEachRepeatedMessageElement(
        in ext: ExtensionSchema,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.StorageViewVisitor
    ) {
        let found: Void? = withStoredValue(for: ext) { value in
            let count = value.elementCountOfRepeatedMessageField
            for i in 0..<count {
                value.visitRepeatedMessageElementStorageView(at: i, context: context, visitor: visitor)
            }
        }
        precondition(found != nil, "Repeated message extension field must be present")
    }

    /// Appends a new element to a repeated message extension (initializing the array if absent) and invokes `visitor`
    /// with its `MutableMessageStorageView`.
    ///
    /// If no compatible entry is present and `visitor` returns `false`, the entry is not inserted or overwritten.
    func visitNewlyAppendedRepeatedMessageElement(
        in ext: ExtensionSchema,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        let found: Void? = withMutableStoredValue(for: ext) { value in
            value.withUnsafeMutableStoragePointer { ptr in
                ext.messageSchema.invokeWitness(
                    .arrayAppendAndVisit(pointer: ptr, context: context, visitor: visitor)
                )
            }
        }
        if found == nil {
            var wrapCtx = (context: context, visitor: visitor, succeeded: false)
            let value = withUnsafeMutablePointer(to: &wrapCtx) { wrapPtr in
                ExtensionValueStorage(initializingSchema: ext) { ptr in
                    ext.messageSchema.invokeWitness(.arrayInitialize(pointer: ptr))
                    ext.messageSchema.invokeWitness(
                        .arrayAppendAndVisit(
                            pointer: ptr,
                            context: UnsafeMutableRawPointer(wrapPtr),
                            visitor: { view, rawCtx in
                                let c = rawCtx.assumingMemoryBound(
                                    to: (
                                        context: UnsafeMutableRawPointer,
                                        visitor: MessageWitnessOperation.MutableStorageViewVisitor,
                                        succeeded: Bool
                                    ).self
                                )
                                let ok = c.pointee.visitor(view, c.pointee.context)
                                c.pointee.succeeded = ok
                                return ok
                            }
                        )
                    )
                }
            }
            if wrapCtx.succeeded {
                setStoredValue(value)
            }
        }
    }
}

// MARK: - Enum witness helpers

extension RareStorage {
    /// Performs the given action for each raw value in the repeated enum field.
    func forEachRawValue(
        inAssumedPresentRepeatedEnumField ext: ExtensionSchema,
        perform: (Int32) throws -> IterationBehavior
    ) rethrows {
        let found: Void? = try withStoredValue(for: ext) { value in
            let count = value.elementCountOfRepeatedEnumField
            for i in 0..<count {
                let behavior = try perform(value.rawValue(atRepeatedEnumFieldIndex: i))
                guard behavior == .continue else { break }
            }
        }
        precondition(found != nil, "Repeated enum extension field must be present")
    }

    /// Appends a new element with the given raw value to the repeated enum field.
    func appendEnumValue(withRawValue rawValue: Int32, toRepeatedEnumField ext: ExtensionSchema) {
        withMutableStoredValue(
            for: ext,
            insertingIfAbsent: {
                ExtensionValueStorage(initializingSchema: ext) { ptr in
                    ext.enumSchema.invokeWitness(.arrayInitialize(pointer: ptr))
                }
            },
            body: { value in
                value.withUnsafeMutableStoragePointer { ptr in
                    ext.enumSchema.invokeWitness(
                        .arrayAppendRawValue(
                            pointer: ptr,
                            rawValue: rawValue
                        )
                    )
                }
            }
        )
    }
}

// MARK: - Value-level witness helpers

extension ExtensionValueStorage {
    /// Invokes `body` with a read-only `MessageStorageView` of the singular submessage without witness dispatch.
    borrowing func withSingularMessageStorageView<Result>(
        _ body: (MessageStorageView) throws -> Result
    ) rethrows -> Result {
        let submessageSchema = schema.messageSchema
        return try withUnsafeStoragePointer { ptr in
            if submessageSchema.isHeapBacked {
                let storage = ptr.load(as: Unmanaged<MessageStorage>.self)
                return try storage._withUnsafeGuaranteedRef { try body($0.makeStorageView()) }
            }
            return try body(
                MessageStorageView(unmanagedSchema: .passUnretained(submessageSchema), base: ptr)
            )
        }
    }

    /// Returns whether the singular submessage held by this extension value is recursively initialized.
    var isSingularMessageFieldInitialized: Bool {
        withSingularMessageStorageView { $0.isMessageInitializedRecursive }
    }

    /// Returns whether the repeated submessage element at `index` is recursively initialized.
    borrowing func isRepeatedMessageElementInitialized(at index: Int) -> Bool {
        var result = false
        withUnsafeMutablePointer(to: &result) { ptr in
            visitRepeatedMessageElementStorageView(
                at: index,
                context: UnsafeMutableRawPointer(ptr),
                visitor: { (view, rawCtx) in
                    rawCtx.assumingMemoryBound(to: Bool.self).pointee = view.pointee.isMessageInitializedRecursive
                }
            )
        }
        return result
    }

    /// Compares two singular message extension values for equality.
    static func areSingularMessagesEqual(
        _ lhs: borrowing ExtensionValueStorage,
        _ rhs: borrowing ExtensionValueStorage
    ) -> Bool {
        let submessageSchema = lhs.schema.messageSchema
        return lhs.withUnsafeStoragePointer { lhsPtr in
            rhs.withUnsafeStoragePointer { rhsPtr in
                submessageSchema.areEqual(lhsPtr, rhsPtr)
            }
        }
    }

    /// Compares two repeated message extension elements at `index` for equality.
    static func areRepeatedMessageElementsEqual(
        _ lhs: borrowing ExtensionValueStorage,
        _ rhs: borrowing ExtensionValueStorage,
        at index: Int
    ) -> Bool {
        let submessageSchema = lhs.schema.messageSchema
        return lhs.withUnsafeStoragePointer { lhsPtr in
            rhs.withUnsafeStoragePointer { rhsPtr in
                var ctx = (rhsPtr: rhsPtr, index: index, schema: submessageSchema, isEqual: false)
                withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                    var outerReq = ArrayElementVisitRequest(
                        index: index,
                        context: UnsafeMutableRawPointer(ctxPtr),
                        visitor: { (lhsView, rawOuter) in
                            let outer = rawOuter.assumingMemoryBound(
                                to: (
                                    rhsPtr: UnsafeRawPointer,
                                    index: Int,
                                    schema: MessageSchema,
                                    isEqual: Bool
                                ).self
                            )
                            var innerCtx = (lhsView: lhsView.pointee, isEqual: false)
                            withUnsafeMutablePointer(to: &innerCtx) { innerPtr in
                                var innerReq = ArrayElementVisitRequest(
                                    index: outer.pointee.index,
                                    context: UnsafeMutableRawPointer(innerPtr),
                                    visitor: { (rhsView, rawInner) in
                                        let inner = rawInner.assumingMemoryBound(
                                            to: (lhsView: MessageStorageView, isEqual: Bool).self
                                        )
                                        inner.pointee.isEqual = inner.pointee.lhsView.isEqual(
                                            to: rhsView.pointee
                                        )
                                    }
                                )
                                withUnsafePointer(to: &innerReq) { innerReqPtr in
                                    outer.pointee.schema.invokeWitness(
                                        .arrayElementWithStorageView(
                                            pointer: outer.pointee.rhsPtr,
                                            request: innerReqPtr
                                        )
                                    )
                                }
                            }
                            outer.pointee.isEqual = innerCtx.isEqual
                        }
                    )
                    withUnsafePointer(to: &outerReq) { outerReqPtr in
                        submessageSchema.invokeWitness(
                            .arrayElementWithStorageView(pointer: lhsPtr, request: outerReqPtr)
                        )
                    }
                }
                return ctx.isEqual
            }
        }
    }

    /// Hashes the singular submessage held by this extension value into `hasher`.
    borrowing func hashSingularMessage(into hasher: inout Hasher) {
        withSingularMessageStorageView { $0.hash(into: &hasher) }
    }

    /// Hashes the repeated submessage element at `index` into `hasher`.
    borrowing func hashRepeatedMessageElement(at index: Int, into hasher: inout Hasher) {
        withUnsafeMutablePointer(to: &hasher) { hasherPtr in
            visitRepeatedMessageElementStorageView(
                at: index,
                context: UnsafeMutableRawPointer(hasherPtr),
                visitor: { (view, rawCtx) in
                    view.pointee.hash(into: &rawCtx.assumingMemoryBound(to: Hasher.self).pointee)
                }
            )
        }
    }

    /// The number of elements in the array held by this value.
    var elementCountOfRepeatedMessageField: Int {
        let ext = schema
        var count: Int = 0
        withUnsafeStoragePointer { ptr in
            withUnsafeMutablePointer(to: &count) {
                ext.messageSchema.invokeWitness(.arrayGetCount(pointer: ptr, result: $0))
            }
        }
        return count
    }

    /// Invokes a visitor with a read-only `MessageStorageView` for element `index`.
    borrowing func visitRepeatedMessageElementStorageView(
        at index: Int,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.StorageViewVisitor
    ) {
        let ext = schema
        withUnsafeStoragePointer { ptr in
            var req = ArrayElementVisitRequest(index: index, context: context, visitor: visitor)
            withUnsafePointer(to: &req) { reqPtr in
                ext.messageSchema.invokeWitness(
                    .arrayElementWithStorageView(pointer: ptr, request: reqPtr)
                )
            }
        }
    }

    /// The number of elements in the array held by this value.
    var elementCountOfRepeatedEnumField: Int {
        let ext = schema
        var count: Int = 0
        withUnsafeStoragePointer { ptr in
            withUnsafeMutablePointer(to: &count) {
                ext.enumSchema.invokeWitness(.arrayGetCount(pointer: ptr, result: $0))
            }
        }
        return count
    }

    /// Returns the raw value of the element at the given index in the array held by this value.
    borrowing func rawValue(atRepeatedEnumFieldIndex index: Int) -> Int32 {
        let ext = schema
        var rawValue: Int32 = 0
        withUnsafeStoragePointer { ptr in
            withUnsafeMutablePointer(to: &rawValue) {
                ext.enumSchema.invokeWitness(
                    .arrayGetElementRawValue(pointer: ptr, index: index, result: $0)
                )
            }
        }
        return rawValue
    }
}
