// Sources/SwiftProtobufPluginLibrary/SourceEnvironment.swift - Typed template parameters
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Strictly typed ambient environment storage (`SourceEnvironment` and `SourceVariableKey`) and `@dynamicMemberLookup`
/// key-path proxies (`ParameterProxy`, `EnvironmentProxy`, `ParameterRef`, `EnvironmentRef`) for `SourceTemplate`.
///
// -----------------------------------------------------------------------------

/// A key identifying a strongly typed ambient variable in a `SourceEnvironment`.
public protocol SourceVariableKey {
    /// The value type stored for this key.
    associatedtype Value: SourceRepresentable & Sendable

    /// The value returned when this key has not been explicitly set in an environment.
    static var defaultValue: Value { get }
}

/// A collection of strongly typed ambient variables inherited across `SourcePrinter` scopes, modeled after SwiftUI's
/// `EnvironmentValues`.
public struct SourceEnvironment: Sendable {
    private var storage: [ObjectIdentifier: any SourceRepresentable & Sendable] = [:]

    /// Creates an empty environment where every key resolves to its `defaultValue`.
    public init() {}

    /// Reads or writes the value associated with `key`.
    public subscript<K: SourceVariableKey>(key: K.Type) -> K.Value {
        get {
            if let boxed = storage[ObjectIdentifier(key)], let typed = boxed as? K.Value {
                return typed
            }
            return K.defaultValue
        }
        set {
            let boxed: any SourceRepresentable & Sendable = newValue
            storage[ObjectIdentifier(key)] = boxed
        }
    }
}

/// A compile-time-checked reference to a property on a template's `Context`.
public struct ParameterRef<Context, Value>: Sendable {
    /// The key path into `Context` that produces the referenced value.
    public let keyPath: any KeyPath<Context, Value> & Sendable

    /// Creates a parameter reference from a `Sendable` key path.
    public init(keyPath: any KeyPath<Context, Value> & Sendable) {
        self.keyPath = keyPath
    }
}

/// A compile-time-checked reference to an ambient property on `SourceEnvironment`.
///
/// Kept nominally distinct from `ParameterRef<Context, Value>` so template interpolation overloads remain unambiguous
/// even when `Context == SourceEnvironment`.
public struct EnvironmentRef<Value>: Sendable {
    /// The key path into `SourceEnvironment` that produces the referenced value.
    public let keyPath: any KeyPath<SourceEnvironment, Value> & Sendable

    /// Creates an environment reference from a `Sendable` key path.
    public init(keyPath: any KeyPath<SourceEnvironment, Value> & Sendable) {
        self.keyPath = keyPath
    }
}

/// A stateless `@dynamicMemberLookup` proxy that turns `v.foo` into a compile-time-checked
/// `ParameterRef<Context, Value>`.
@dynamicMemberLookup
public struct ParameterProxy<Context>: Sendable {
    /// Creates a parameter proxy.
    public init() {}

    /// Resolves a property on `Context` as a `ParameterRef`.
    public subscript<Value>(
        dynamicMember keyPath: any KeyPath<Context, Value> & Sendable
    ) -> ParameterRef<Context, Value> {
        ParameterRef(keyPath: keyPath)
    }

    /// Escape hatch to read ambient `SourceEnvironment` properties alongside a custom local `Context` (for example,
    /// `\(v.env.visibility)`).
    public var env: EnvironmentProxy {
        EnvironmentProxy()
    }
}

/// A stateless `@dynamicMemberLookup` proxy that turns `env.foo` into a compile-time-checked `EnvironmentRef<Value>`.
@dynamicMemberLookup
public struct EnvironmentProxy: Sendable {
    /// Creates an environment proxy.
    public init() {}

    /// Resolves a property on `SourceEnvironment` as an `EnvironmentRef`.
    public subscript<Value>(
        dynamicMember keyPath: any KeyPath<SourceEnvironment, Value> & Sendable
    ) -> EnvironmentRef<Value> {
        EnvironmentRef(keyPath: keyPath)
    }
}
