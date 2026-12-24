// Sources/SwiftProtobuf/MapEntryWitnesses.swift - Concrete map entry runtime witnesses
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Operations performed by the runtime on map entries without knowing their concrete key and value types at compile
/// time.
///
// -----------------------------------------------------------------------------

/// The set of operations that the runtime requests generated code to perform on map entries without knowing their
/// concrete key and value types at compile time.
///
/// Since functions cannot be specialized directly in Swift, this enum acts as a generic namespace for runtime support
/// functions that operate on concrete dictionary types.
@_spi(ForGeneratedCodeOnly)
public enum MapEntryWitnesses<K: ProtobufMapKey, V: ProtobufMapParticipant> {
    public static func perform(_ operation: MessageWitnessOperation) {
        typealias DictType = [K.Base: V.Base]
        typealias StandardIteratorType = DictType.Iterator
        typealias DeterministicIteratorType = Array<DictType.Element>.Iterator

        switch operation {
        case .mapInitialize(let pointer):
            pointer.bindMemory(to: DictType.self, capacity: 1).initialize(to: [:])

        case .mapDeinitialize(let pointer):
            pointer.bindMemory(to: DictType.self, capacity: 1).deinitialize(count: 1)

        case .mapCopyInitialize(let source, let destination):
            destination.bindMemory(to: DictType.self, capacity: 1).initialize(
                to: source.bindMemory(to: DictType.self, capacity: 1).pointee
            )

        case .mapGetIteratorSize(let isDeterministicOrder, let size, let alignment):
            size.pointee =
                isDeterministicOrder
                ? MemoryLayout<DeterministicIteratorType>.size
                : MemoryLayout<StandardIteratorType>.size
            alignment.pointee =
                isDeterministicOrder
                ? MemoryLayout<DeterministicIteratorType>.alignment
                : MemoryLayout<StandardIteratorType>.alignment

        case .mapInitializeIterator(let pointer, let iterator, let useDeterministicOrdering, let descending):
            initializeIterator(
                pointer: pointer,
                iterator: iterator,
                useDeterministicOrdering: useDeterministicOrdering,
                descending: descending
            )

        case .mapDeinitializeIterator(let iterator, let useDeterministicOrdering):
            if useDeterministicOrdering {
                iterator.bindMemory(to: DeterministicIteratorType.self, capacity: 1).deinitialize(count: 1)
            } else {
                iterator.bindMemory(to: StandardIteratorType.self, capacity: 1).deinitialize(count: 1)
            }

        case .mapNextElement(let iterator, let params, let success):
            nextElement(iterator: iterator, params: params, success: success)

        case .mapInsertElement(let pointer, let params):
            insertElement(pointer: pointer, params: params)

        case .mapContainsKey(let pointer, let params):
            containsKey(pointer: pointer, params: params)

        case .mapCheckEquality(let lhs, let rhs, let result):
            result.pointee =
                lhs.bindMemory(to: DictType.self, capacity: 1).pointee
                == rhs.bindMemory(to: DictType.self, capacity: 1).pointee

        case .mapHash(let pointer, let hasher):
            pointer.bindMemory(to: DictType.self, capacity: 1).pointee.hash(into: &hasher.pointee)

        default:
            preconditionFailure("Unreachable")
        }
    }

    @inline(never)
    private static func initializeIterator(
        pointer: UnsafeRawPointer,
        iterator: UnsafeMutableRawPointer,
        useDeterministicOrdering: Bool,
        descending: Bool
    ) {
        typealias DictType = [K.Base: V.Base]
        typealias StandardIteratorType = DictType.Iterator
        typealias DeterministicIteratorType = Array<DictType.Element>.Iterator
        let dictionaryPointer = pointer.bindMemory(to: DictType.self, capacity: 1)
        if useDeterministicOrdering {
            let sortedElements = dictionaryPointer.pointee.sorted {
                descending
                    ? K.keyLessThan(lhs: $1.0, rhs: $0.0)
                    : K.keyLessThan(lhs: $0.0, rhs: $1.0)
            }
            iterator.initializeMemory(as: DeterministicIteratorType.self, to: sortedElements.makeIterator())
        } else {
            iterator.initializeMemory(as: StandardIteratorType.self, to: dictionaryPointer.pointee.makeIterator())
        }
    }

    @inline(never)
    private static func nextElement(
        iterator: UnsafeMutableRawPointer,
        params: UnsafePointer<MapNextElementParams>,
        success: UnsafeMutablePointer<Bool>
    ) {
        typealias DictType = [K.Base: V.Base]
        typealias StandardIteratorType = DictType.Iterator
        typealias DeterministicIteratorType = Array<DictType.Element>.Iterator
        let p = params.pointee
        let layout = p.layout
        if p.useDeterministicOrdering {
            if let (key, value) = iterator.bindMemory(to: DeterministicIteratorType.self, capacity: 1).pointee.next() {
                K.updateValue(at: layout.keyOffset, in: &p.workingSpace.pointee, to: key, hasBit: layout.keyHasBit)
                V.updateValue(
                    at: layout.valueOffset,
                    in: &p.workingSpace.pointee,
                    to: value,
                    hasBit: layout.valueHasBit
                )
                success.pointee = true
                return
            }
            success.pointee = false
            return
        }

        if let (key, value) = iterator.bindMemory(to: StandardIteratorType.self, capacity: 1).pointee.next() {
            K.updateValue(at: layout.keyOffset, in: &p.workingSpace.pointee, to: key, hasBit: layout.keyHasBit)
            V.updateValue(
                at: layout.valueOffset,
                in: &p.workingSpace.pointee,
                to: value,
                hasBit: layout.valueHasBit
            )
            success.pointee = true
            return
        }
        success.pointee = false
    }

    @inline(never)
    private static func insertElement(
        pointer: UnsafeMutableRawPointer,
        params: UnsafePointer<MapInsertElementParams>
    ) {
        typealias DictType = [K.Base: V.Base]
        let p = params.pointee
        let layout = p.layout
        let readOnly = p.workingSpace.pointee
        let dictionaryPointer = pointer.bindMemory(to: DictType.self, capacity: 1)
        let key = K.value(at: layout.keyOffset, in: readOnly, hasBit: layout.keyHasBit)
        let value = V.value(at: layout.valueOffset, in: readOnly, hasBit: layout.valueHasBit)
        if let wasDuplicate = p.wasDuplicate {
            wasDuplicate.pointee = dictionaryPointer.pointee.updateValue(value, forKey: key) != nil
        } else {
            dictionaryPointer.pointee[key] = value
        }
    }

    @inline(never)
    private static func containsKey(
        pointer: UnsafeRawPointer,
        params: UnsafePointer<MapContainsKeyParams>
    ) {
        typealias DictType = [K.Base: V.Base]
        let p = params.pointee
        let layout = p.layout
        let readOnly = p.workingSpace.pointee
        let dictionaryPointer = pointer.bindMemory(to: DictType.self, capacity: 1)
        let key = K.value(at: layout.keyOffset, in: readOnly, hasBit: layout.keyHasBit)
        p.result.pointee = dictionaryPointer.pointee[key] != nil
    }
}

extension GeneratedMessage {
    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_mapWitness(
        for keyKind: ProtobufMapKeyKind
    ) -> MessageSchema.InvokeWitnessFunction {
        switch keyKind {
        case .bool:
            return MapEntryWitnesses<ProtobufMapBoolField, ProtobufMapMessageField<Self>>.perform
        case .int32:
            return MapEntryWitnesses<ProtobufMapInt32Field, ProtobufMapMessageField<Self>>.perform
        case .int64:
            return MapEntryWitnesses<ProtobufMapInt64Field, ProtobufMapMessageField<Self>>.perform
        case .uint32:
            return MapEntryWitnesses<ProtobufMapUInt32Field, ProtobufMapMessageField<Self>>.perform
        case .uint64:
            return MapEntryWitnesses<ProtobufMapUInt64Field, ProtobufMapMessageField<Self>>.perform
        case .string:
            return MapEntryWitnesses<ProtobufMapStringField, ProtobufMapMessageField<Self>>.perform
        }
    }
}

extension Enum {
    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_mapWitness(
        for keyKind: ProtobufMapKeyKind
    ) -> MessageSchema.InvokeWitnessFunction {
        switch keyKind {
        case .bool:
            return MapEntryWitnesses<ProtobufMapBoolField, ProtobufMapEnumField<Self>>.perform
        case .int32:
            return MapEntryWitnesses<ProtobufMapInt32Field, ProtobufMapEnumField<Self>>.perform
        case .int64:
            return MapEntryWitnesses<ProtobufMapInt64Field, ProtobufMapEnumField<Self>>.perform
        case .uint32:
            return MapEntryWitnesses<ProtobufMapUInt32Field, ProtobufMapEnumField<Self>>.perform
        case .uint64:
            return MapEntryWitnesses<ProtobufMapUInt64Field, ProtobufMapEnumField<Self>>.perform
        case .string:
            return MapEntryWitnesses<ProtobufMapStringField, ProtobufMapEnumField<Self>>.perform
        }
    }
}
