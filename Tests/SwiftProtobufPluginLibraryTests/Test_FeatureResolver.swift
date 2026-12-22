// Tests/SwiftProtobufPluginLibraryTests/Test_Descriptor.swift - Test Descriptor.swift
//
// Copyright (c) 2014 - 2024 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import SwiftProtobuf
import SwiftProtobufPluginLibrary
import XCTest

final class Test_FeatureResolver: XCTestCase {

    private func simpleResolver(extensions: [ExtensionSchema] = []) -> FeatureResolver {
        let defaults = try! Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_PROTO2
                maximum_edition: EDITION_2023
                defaults { edition: EDITION_2023 }
                """
        )
        return try! FeatureResolver(
            edition: .edition2023,
            featureSetDefaults: defaults,
            featureExtensions: extensions
        )
    }

    func testInit_EditionBelowMin() {
        let defaults = Google_Protobuf_FeatureSetDefaults.with {
            $0.minimumEdition = .proto3
            $0.maximumEdition = .edition2023
        }
        XCTAssertThrowsError(try FeatureResolver(edition: .proto2, featureSetDefaults: defaults)) { e in
            XCTAssertEqual(
                e as! FeatureResolver.Error,
                FeatureResolver.Error.unsupported(
                    edition: .proto2,
                    supported: Google_Protobuf_Edition.proto3...Google_Protobuf_Edition.edition2023
                )
            )
        }
    }

    func testInit_EditionAboveMax() {
        let defaults = Google_Protobuf_FeatureSetDefaults.with {
            $0.minimumEdition = .proto2
            $0.maximumEdition = .proto3
        }
        XCTAssertThrowsError(try FeatureResolver(edition: .edition2023, featureSetDefaults: defaults)) { e in
            XCTAssertEqual(
                e as! FeatureResolver.Error,
                FeatureResolver.Error.unsupported(
                    edition: .edition2023,
                    supported: Google_Protobuf_Edition.proto2...Google_Protobuf_Edition.proto3
                )
            )
        }
    }

    func testInit_EditionUnstable() throws {
        let defaults = Google_Protobuf_FeatureSetDefaults.with {
            $0.minimumEdition = .proto2
            $0.maximumEdition = .proto3
            $0.defaults = [
                .with { $0.edition = .proto2 },
                .with { $0.edition = .proto3 },
            ]
        }

        let resolver1: FeatureResolver = try FeatureResolver(
            edition: .unstable,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver1.edition, .unstable)
    }

    func testInit_EditionDefaultNotFound() {
        let defaults = try! Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_PROTO2
                maximum_edition: EDITION_2023
                defaults { edition: EDITION_2023 }
                """
        )
        XCTAssertThrowsError(try FeatureResolver(edition: .proto2, featureSetDefaults: defaults)) { e in
            XCTAssertEqual(
                e as! FeatureResolver.Error,
                FeatureResolver.Error.noDefault(edition: .proto2)
            )
        }
    }

    func testInit_EditionExactMatches() throws {
        let defaults = try! Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_99997_TEST_ONLY
                maximum_edition: EDITION_99999_TEST_ONLY
                defaults {
                    edition: EDITION_99997_TEST_ONLY
                    overridable_features { field_presence: EXPLICIT}
                }
                defaults {
                    edition: EDITION_99998_TEST_ONLY
                    overridable_features { field_presence: IMPLICIT}
                }
                defaults {
                    edition: EDITION_99999_TEST_ONLY
                    overridable_features { field_presence: LEGACY_REQUIRED}
                }
                """
        )

        // Ensure the right things were matched and we got the right feature sets.

        // If lookup fails, throw out of the test method.

        // edition99997TestOnly
        let resolver1: FeatureResolver = try FeatureResolver(
            edition: .edition99997TestOnly,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver1.edition, .edition99997TestOnly)
        XCTAssertEqual(resolver1.defaultFeatureSet.fieldPresence, .explicit)

        // edition99998TestOnly
        let resolver2 = try FeatureResolver(
            edition: .edition99998TestOnly,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver2.edition, .edition99998TestOnly)
        XCTAssertEqual(resolver2.defaultFeatureSet.fieldPresence, .implicit)

        // edition99999TestOnly
        let resolver3 = try FeatureResolver(
            edition: .edition99999TestOnly,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver3.edition, .edition99999TestOnly)
        XCTAssertEqual(resolver3.defaultFeatureSet.fieldPresence, .legacyRequired)
    }

    func testInit_EditionMatchesLower() throws {
        let defaults = try! Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_99997_TEST_ONLY
                maximum_edition: EDITION_99999_TEST_ONLY
                defaults {
                    edition: EDITION_99997_TEST_ONLY
                    overridable_features { field_presence: EXPLICIT}
                }
                defaults {
                    edition: EDITION_99999_TEST_ONLY
                    overridable_features { field_presence: LEGACY_REQUIRED}
                }
                """
        )

        // Ensure the right things were matched and we got the right feature sets.

        // If lookup fails, throw out of the test method.

        // edition99997TestOnly
        let resolver1: FeatureResolver = try FeatureResolver(
            edition: .edition99997TestOnly,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver1.edition, .edition99997TestOnly)
        XCTAssertEqual(resolver1.defaultFeatureSet.fieldPresence, .explicit)

        // edition99998TestOnly
        // The edition will says 99998 since that's what we requested, but the
        // defaults will have what was in 99997
        let resolver2 = try FeatureResolver(
            edition: .edition99998TestOnly,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver2.edition, .edition99998TestOnly)
        XCTAssertEqual(resolver2.defaultFeatureSet.fieldPresence, .explicit)

        // edition99999TestOnly
        let resolver3 = try FeatureResolver(
            edition: .edition99999TestOnly,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver3.edition, .edition99999TestOnly)
        XCTAssertEqual(resolver3.defaultFeatureSet.fieldPresence, .legacyRequired)
    }

    // TODO: Re-enable this test once we've added an ability for an extension to check the schema
    // of its extended message.
    func DISABLED_testInit_BadExtension() throws {
        let defaults = try! Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_PROTO2
                maximum_edition: EDITION_2023
                defaults { edition: EDITION_PROTO2 }
                """
        )

        XCTAssertThrowsError(
            try FeatureResolver(
                edition: .proto2,
                featureSetDefaults: defaults,
                featureExtensions: [
                    SwiftFeatureTest_Extensions_test,
                    SDTExtensions_ext_str,
                ]
            )
        ) { e in
            XCTAssertEqual(
                e as! FeatureResolver.Error,
                FeatureResolver.Error.invalidExtension(type: "swift_descriptor_test.import.ExtendableOne")
            )
        }
    }

    func testInit_mergingFixedOverridable() throws {
        let defaults = try! Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_99997_TEST_ONLY
                maximum_edition: EDITION_99999_TEST_ONLY
                defaults {
                    edition: EDITION_99997_TEST_ONLY
                    overridable_features { field_presence: EXPLICIT }
                    fixed_features { enum_type: CLOSED }
                }
                """
        )

        // Test that fixed and overridable merge

        // If lookup fails, throw out of the test method.

        let resolver1: FeatureResolver = try FeatureResolver(
            edition: .edition99997TestOnly,
            featureSetDefaults: defaults
        )
        XCTAssertEqual(resolver1.edition, .edition99997TestOnly)
        XCTAssertEqual(resolver1.defaultFeatureSet.fieldPresence, .explicit)
        XCTAssertEqual(resolver1.defaultFeatureSet.enumType, .closed)
    }

    func testResolve_Basics() {
        let resolver = simpleResolver()

        let features1 = Google_Protobuf_FeatureSet.with {
            $0.fieldPresence = .explicit
            $0.messageEncoding = .lengthPrefixed
        }
        let features2 = Google_Protobuf_FeatureSet.with {
            $0.enumType = .open
        }
        let features3 = Google_Protobuf_FeatureSet.with {
            $0.fieldPresence = .legacyRequired
            $0.jsonFormat = .legacyBestEffort
        }

        // No overlap
        let merged12 = resolver.resolve(features: features1, resolvedParent: features2)
        XCTAssertEqual(merged12.fieldPresence, .explicit)
        XCTAssertEqual(merged12.enumType, .open)
        XCTAssertEqual(merged12.messageEncoding, .lengthPrefixed)

        // Overlap, features overrides parent features
        let merged13 = resolver.resolve(features: features1, resolvedParent: features3)
        XCTAssertEqual(merged13.fieldPresence, .explicit)
        XCTAssertEqual(merged13.jsonFormat, .legacyBestEffort)
        XCTAssertEqual(merged13.messageEncoding, .lengthPrefixed)
    }

    func testResolve_CustomFeature() {
        let resolver = simpleResolver(extensions: [SwiftFeatureTest_Extensions_test])

        let features1 = Google_Protobuf_FeatureSet.with {
            $0.SwiftFeatureTest_test.feature1 = .value2
            $0.SwiftFeatureTest_test.feature2 = .value2
        }
        let features2 = Google_Protobuf_FeatureSet.with {
            $0.SwiftFeatureTest_test.feature3 = .value3
        }
        let features3 = Google_Protobuf_FeatureSet.with {
            $0.SwiftFeatureTest_test.feature1 = .value4
            $0.SwiftFeatureTest_test.feature3 = .value4
        }

        // No overlap
        let merged12 = resolver.resolve(features: features1, resolvedParent: features2)
        XCTAssertEqual(merged12.SwiftFeatureTest_test.feature1, .value2)
        XCTAssertEqual(merged12.SwiftFeatureTest_test.feature2, .value2)
        XCTAssertEqual(merged12.SwiftFeatureTest_test.feature3, .value3)

        // Overlap, features overrides parent features
        let merged13 = resolver.resolve(features: features1, resolvedParent: features3)
        XCTAssertEqual(merged13.SwiftFeatureTest_test.feature1, .value2)
        XCTAssertEqual(merged13.SwiftFeatureTest_test.feature2, .value2)
        XCTAssertEqual(merged13.SwiftFeatureTest_test.feature3, .value4)
    }

    func testResolve_LegacyFieldInheritsResolvedParent() throws {
        let defaults = try Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_PROTO2
                maximum_edition: EDITION_2023
                defaults {
                    edition: EDITION_PROTO2
                    overridable_features {
                        field_presence: EXPLICIT
                        enum_type: CLOSED
                        repeated_field_encoding: EXPANDED
                        utf8_validation: NONE
                        message_encoding: LENGTH_PREFIXED
                        json_format: LEGACY_BEST_EFFORT
                    }
                }
                defaults {
                    edition: EDITION_PROTO3
                    overridable_features {
                        field_presence: IMPLICIT
                        enum_type: OPEN
                        repeated_field_encoding: PACKED
                        utf8_validation: VERIFY
                        message_encoding: LENGTH_PREFIXED
                        json_format: ALLOW
                    }
                }
                """
        )

        // Proto2 field should inherit non-default and custom features from resolvedParent.
        let proto2Resolver = try FeatureResolver(
            edition: .proto2,
            featureSetDefaults: defaults,
            featureExtensions: [SwiftFeatureTest_Extensions_test]
        )
        let proto2Parent = Google_Protobuf_FeatureSet.with {
            $0.fieldPresence = .explicit
            $0.enumType = .open
            $0.repeatedFieldEncoding = .expanded
            $0.utf8Validation = .verify
            $0.messageEncoding = .lengthPrefixed
            $0.jsonFormat = .legacyBestEffort
            $0.SwiftFeatureTest_test.feature1 = .value2
        }

        let requiredField = Google_Protobuf_FieldDescriptorProto.with {
            $0.name = "req"
            $0.label = .required
            $0.type = .int32
        }
        let resolvedRequired = proto2Resolver.resolve(requiredField, resolvedParent: proto2Parent)
        XCTAssertEqual(resolvedRequired.fieldPresence, .legacyRequired)
        XCTAssertEqual(resolvedRequired.enumType, .open)
        XCTAssertEqual(resolvedRequired.utf8Validation, .verify)
        XCTAssertEqual(resolvedRequired.SwiftFeatureTest_test.feature1, .value2)

        let optionalField = Google_Protobuf_FieldDescriptorProto.with {
            $0.name = "opt"
            $0.label = .optional
            $0.type = .int32
        }
        let resolvedOptional = proto2Resolver.resolve(optionalField, resolvedParent: proto2Parent)
        XCTAssertEqual(resolvedOptional, proto2Parent)

        // Proto3 field should also inherit non-default and custom features from resolvedParent.
        let proto3Resolver = try FeatureResolver(
            edition: .proto3,
            featureSetDefaults: defaults,
            featureExtensions: [SwiftFeatureTest_Extensions_test]
        )
        let proto3Parent = Google_Protobuf_FeatureSet.with {
            $0.fieldPresence = .implicit
            $0.enumType = .closed
            $0.repeatedFieldEncoding = .packed
            $0.utf8Validation = .verify
            $0.messageEncoding = .lengthPrefixed
            $0.jsonFormat = .legacyBestEffort
            $0.SwiftFeatureTest_test.feature3 = .value3
        }

        let unpackedField = Google_Protobuf_FieldDescriptorProto.with {
            $0.name = "unpacked"
            $0.label = .repeated
            $0.type = .int32
            $0.options.packed = false
        }
        let resolvedUnpacked = proto3Resolver.resolve(unpackedField, resolvedParent: proto3Parent)
        XCTAssertEqual(resolvedUnpacked.repeatedFieldEncoding, .expanded)
        XCTAssertEqual(resolvedUnpacked.enumType, .closed)
        XCTAssertEqual(resolvedUnpacked.jsonFormat, .legacyBestEffort)
        XCTAssertEqual(resolvedUnpacked.SwiftFeatureTest_test.feature3, .value3)

        let plainProto3Field = Google_Protobuf_FieldDescriptorProto.with {
            $0.name = "plain"
            $0.label = .optional
            $0.type = .int32
        }
        let resolvedPlainProto3 = proto3Resolver.resolve(plainProto3Field, resolvedParent: proto3Parent)
        XCTAssertEqual(resolvedPlainProto3, proto3Parent)
    }

    func testResolve_EmptyOverrides() throws {
        let resolver = simpleResolver(extensions: [SwiftFeatureTest_Extensions_test])
        let parent = Google_Protobuf_FeatureSet.with {
            $0.fieldPresence = .explicit
            $0.enumType = .closed
            $0.SwiftFeatureTest_test.feature1 = .value2
        }

        // Nil and empty FeatureSet overrides should both return parent features unchanged.
        XCTAssertEqual(resolver.resolve(features: nil, resolvedParent: parent), parent)
        XCTAssertEqual(
            resolver.resolve(features: Google_Protobuf_FeatureSet(), resolvedParent: parent),
            parent
        )

        // Legacy fields with options that produce no overrides should preserve parent features,
        // while multiple inferred overrides should all apply together on top of parent.
        let defaults = try Google_Protobuf_FeatureSetDefaults(
            textFormatString: """
                minimum_edition: EDITION_PROTO2
                maximum_edition: EDITION_2023
                defaults { edition: EDITION_PROTO2 }
                defaults { edition: EDITION_PROTO3 }
                """
        )
        let proto2Resolver = try FeatureResolver(
            edition: .proto2,
            featureSetDefaults: defaults,
            featureExtensions: [SwiftFeatureTest_Extensions_test]
        )
        let proto2UnpackedField = Google_Protobuf_FieldDescriptorProto.with {
            $0.name = "unpacked"
            $0.label = .repeated
            $0.type = .int32
            $0.options.packed = false
        }
        XCTAssertEqual(proto2Resolver.resolve(proto2UnpackedField, resolvedParent: parent), parent)

        let combinedField = Google_Protobuf_FieldDescriptorProto.with {
            $0.name = "combined"
            $0.label = .required
            $0.type = .group
            $0.options.packed = true
        }
        let resolvedCombined = proto2Resolver.resolve(combinedField, resolvedParent: parent)
        XCTAssertEqual(resolvedCombined.fieldPresence, .legacyRequired)
        XCTAssertEqual(resolvedCombined.messageEncoding, .delimited)
        XCTAssertEqual(resolvedCombined.repeatedFieldEncoding, .packed)
        XCTAssertEqual(resolvedCombined.enumType, .closed)
        XCTAssertEqual(resolvedCombined.SwiftFeatureTest_test.feature1, .value2)

        let proto3Resolver = try FeatureResolver(
            edition: .proto3,
            featureSetDefaults: defaults,
            featureExtensions: [SwiftFeatureTest_Extensions_test]
        )
        let proto3DeprecatedField = Google_Protobuf_FieldDescriptorProto.with {
            $0.name = "deprecated"
            $0.label = .optional
            $0.type = .int32
            $0.options.deprecated = true
        }
        XCTAssertEqual(proto3Resolver.resolve(proto3DeprecatedField, resolvedParent: parent), parent)
    }
}
