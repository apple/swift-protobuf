#
# Key targets in this makefile:
#
# make build
#   Build the runtime library and plugin
# make test
#   Build everything, run both plugin and library tests:
#   Plugin test verifies that plugin output matches the "Reference" files
#      exactly
#   Library test exercises most features of the generated code
# make regenerate
#   Recompile all the necessary protos
#   (requires protoc in path)
#
# Caution: 'test' does not 'regenerate', so if you've made changes to the code
# generation, you'll need to do more than just 'test':
#    1. 'make build' to build the plugin
#    2. 'make regenerate' to rebuild the Swift code from protos using the new
#       plugin
#    3. 'make build' again to recompile everything with the regenerated protos
#    4. 'make test' to run the test suites
#

# How to run a 'swift' executable that supports the 'swift update', 'swift build',
# 'swift test', etc commands.
SWIFT=swift

# How to run a working version of protoc. By default, we build our own copy
# from vendored protobuf sources using Swift Package Manager. Invoke make with
# PROTOC=[path] to override this value, i.e. -
#   make [TARGET] PROTOC=../protobuf/src/protoc
PROTOC?=.build/debug/protoc

# How to run awk on your system
AWK=awk

# Installation directory
BINDIR=/usr/local/bin

# Install tool name
INSTALL=install

# Where to find a google/protobuf checkout. Defaults to the vendored subtree.
# Invoke make with GOOGLE_PROTOBUF_CHECKOUT=[PATH_TO_CHECKOUT] to
# override this value, i.e. -
#   make check-proto-files GOOGLE_PROTOBUF_CHECKOUT=[PATH_TO_CHECKOUT]
# Usually the only time this needs overriding is when needed to pick up
# newer proto files that are bundled or when wanting to use a newer
# conformance test.
GOOGLE_PROTOBUF_CHECKOUT?=Sources/protobuf/protobuf

# This is not intended to be overridden, it is needed for `test-plugin` so
# the generation of lot of proto files can be checked.
LOCAL_PROTOBUF=Sources/protobuf/protobuf

# Helpers for the common parts of source generation.
#
# To ensure that the local version of the plugin is always used (and not a
# previously installed one), we use a custom output name (-tfiws_out).
PROTOC_GEN_SWIFT=.build/debug/protoc-gen-swift
# Need to provide paths to find the language specific editions features files
# also. If we used a released protoc distro, they would be bundled like the WKTs.
PROTOC_INVOKE=${PROTOC} --plugin=protoc-gen-tfiws=${PROTOC_GEN_SWIFT} -I ${GOOGLE_PROTOBUF_CHECKOUT}/go -I ${GOOGLE_PROTOBUF_CHECKOUT}/java/core/src/main/resources
# Used when generating directly from the vendored upstream protobuf tree.
GENERATE_UPSTREAM_SRCS=${PROTOC_INVOKE} \
	-I "${LOCAL_PROTOBUF}/src" \
	-I "${LOCAL_PROTOBUF}"
# Used when generating from Protos/, searching the core Protos directories so
# the WKTs, compiler/plugin.proto, and json options can be found.
GENERATE_PROTOS_SRCS=${PROTOC_INVOKE} \
	-I Protos/Sources/SwiftProtobuf \
	-I Protos/Sources/SwiftProtobufPluginLibrary \
	-I Protos/Sources/protoc-gen-swift

REGEN_TMP_DIR=.build/regen_tmp

# Helper to prepare a clean temporary staging directory before regenerating
# .pb.swift and .pbschema.swift files for a directory:
#   $(call prepare_pb_swift_staging,<dir>)
define prepare_pb_swift_staging
@rm -rf "${REGEN_TMP_DIR}/$(1)" && mkdir -p "${REGEN_TMP_DIR}/$(1)"
endef

# Helper to sync generated .pb.swift and .pbschema.swift files from the
# temporary staging directory into a destination directory (arg 1),
# only touching destination files whose content actually changed and removing
# stale generated files no longer present in the staging directory:
#   $(call sync_pb_swift,<dir>)
define sync_pb_swift
@for f in `cd "${REGEN_TMP_DIR}/$(1)" && find . -type f \( -name "*.pb.swift" -o -name "*.pbschema.swift" \)`; do \
	rel=$${f#./}; \
	dst="$(1)/$$rel"; \
	mkdir -p "$$(dirname "$$dst")"; \
	if [ ! -f "$$dst" ] || ! cmp -s "${REGEN_TMP_DIR}/$(1)/$$rel" "$$dst"; then \
		cp "${REGEN_TMP_DIR}/$(1)/$$rel" "$$dst"; \
	fi; \
done; \
if [ -d "$(1)" ]; then \
	for f in `cd "$(1)" && find . -type f \( -name "*.pb.swift" -o -name "*.pbschema.swift" \)`; do \
		rel=$${f#./}; \
		if [ ! -f "${REGEN_TMP_DIR}/$(1)/$$rel" ]; then \
			rm -f "$(1)/$$rel"; \
		fi; \
	done; \
fi; \
rm -rf "${REGEN_TMP_DIR}/$(1)"
endef

# Helper to replace a destination file (arg 2) with a temporary file (arg 1)
# only when the destination does not exist or its contents changed:
#   $(call replace_if_changed,<tmp_file>,<dst_file>)
define replace_if_changed
@if [ ! -f "$(2)" ] || ! cmp -s "$(1)" "$(2)"; then mv "$(1)" "$(2)"; else rm -f "$(1)"; fi
endef

# Helper to clean and regenerate .pb.swift files for a directory:
#   $(call regenerate_protos,<dir>[,<extra_protoc_flags>])
define regenerate_protos
$(call prepare_pb_swift_staging,$(1))
${GENERATE_PROTOS_SRCS} \
	-I Protos/$(1) \
	--tfiws_opt=FileNaming=DropPath $(2) \
	--tfiws_out=${REGEN_TMP_DIR}/$(1) \
	`find Protos/$(1) -type f -name "*.proto"`
$(call sync_pb_swift,$(1))
endef

# Helper to embed a binary file as a [UInt8] array in a Swift source file:
#   $(call embed_bytes_in_swift,<bin_file>,<swift_var_name>,<output_swift_file>)
define embed_bytes_in_swift
@echo '// See Makefile how this is generated.' > $(3).tmp
@echo '// swift-format-ignore-file' >> $(3).tmp
@echo 'import Foundation' >> $(3).tmp
@echo 'let $(2): [UInt8] = [' >> $(3).tmp
@xxd -i < $(1) >> $(3).tmp
@echo ']' >> $(3).tmp
$(call replace_if_changed,$(3).tmp,$(3))
endef

# Where to find the Swift conformance test runner executable.
SWIFT_CONFORMANCE_PLUGIN=.build/debug/Conformance

# Where to find the conformance-test-runner. Defaults to being in your protobuf
# checkout when built with CMake. Invoke make with
# CONFORMANCE_TEST_RUNNER=[PATH_TO_BINARY] to override this value.
CONFORMANCE_TEST_RUNNER?=${GOOGLE_PROTOBUF_CHECKOUT}/cmake_build/conformance_test_runner

# Hook to pass arge to swift build|test (mainly for the CI setup)
SWIFT_BUILD_TEST_HOOK?=

# The directories within Protos/. Used for the maintenance of the 'Reference' target and
# test-plugin.
#
# NOTE: Sources/Conformance is *not* in here as of Jan 2026 there are some proto file that
# use features the release version of protobuf doesn't support. So this keeps
# `test-plugin` working with the tagged version that predates that support.
PROTOS_DIRS=Sources/SwiftProtobuf Sources/SwiftProtobufPluginLibrary Sources/protoc-gen-swift Tests/protoc-gen-swiftTests Tests/SwiftProtobufPluginLibraryTests Tests/SwiftProtobufTests

.PHONY: \
	_test \
	all \
	build \
	check \
	check-for-conformance-runner \
	check-for-protobuf-checkout \
	check-proto-files \
	check-version-numbers \
	check-traits \
	check-traits-disable-default \
	check-traits-BinaryDelimitedStreams \
	check-traits-FieldMaskUtilities \
	clean \
	compile-tests \
	compile-tests-multimodule \
	compile-tests-internalimportsbydefault \
	compile-tests-nonisolateddeclarations \
	compile-tests-weakimports \
	default \
	docs \
	install \
	reference \
	regenerate \
	regenerate-compiletests-multimodule-protos \
	regenerate-compiletests-weakimports-protos \
	copy-compiletests-internalimportsbydefault-protos \
	copy-compiletests-nonisolateddeclarations-protos \
	regenerate-compiletests-protos \
	regenerate-conformance-protos \
	regenerate-fuzz-protos \
	regenerate-library-protos \
	regenerate-plugin-protos \
	regenerate-test-protos \
	runtime-benchmarks \
	size-benchmarks \
	test \
	test-all \
	test-everything \
	test-plugin \
	test-runtime \
	test-spm-plugin \
	update-proto-files

default: build

all: build

# Builds all the targets of the package.
build:
	${SWIFT} build ${SWIFT_BUILD_TEST_HOOK}

# Anything that needs the plugin should do a build.
${PROTOC_GEN_SWIFT}: build

# Build our local copy of protoc from vendored sources
${PROTOC}: build

# Does it really make sense to install a debug build, or should this be forcing
# a release build and then installing that instead?
install: build
	${INSTALL} ${PROTOC_GEN_SWIFT} ${BINDIR}

clean:
	${SWIFT} package clean
	rm -rf .build _test ${PROTOC_GEN_SWIFT} *DescriptorTestData.bin *EditionDefaults.bin \
	  Performance/_generated Performance/_results Protos/mined_words.txt \
	  docs build
	find . -name '*~' | xargs rm -f

# Build a local copy of the API documentation, using the same process used
# by cocoadocs.org.
docs:
	@if which jazzy >/dev/null; then \
		jazzy; \
	else \
		echo "Jazzy not installed, use 'gem install jazzy' or download from https://github.com/realm/jazzy"; \
	fi

#
# Test the runtime and the plugin
#
# This must pass before any commit.
#
check test: build test-runtime test-plugin test-conformance check-version-numbers

# Test everything (runtime, plugin)
test-all test-everything: test

# Check the version numbers are all in sync.
check-version-numbers:
	@scripts/LibraryVersions.py --validate

#
# The Swift test suite includes unit tests for the runtime library
# and functional tests for the Swift code generated by the plugin.
#
test-runtime: build
	${SWIFT} test ${SWIFT_BUILD_TEST_HOOK}

# Shared helper target for `test-plugin` and `reference`:
#   * Translate every proto in upstream and Protos into Swift using local protoc-gen-swift
#   * Put result in _test directory
#
# Note: Some of the upstream protos define the same package.(message|enum)s, so
# they can't be done in a single protoc/proto-gen-swift invoke and have to be
# done one at a time instead.
_test: build ${PROTOC_GEN_SWIFT} ${PROTOC}
	@rm -rf _test && mkdir -p _test/upstream
	for p in `find \
	            "${LOCAL_PROTOBUF}/conformance" \
	            "${LOCAL_PROTOBUF}/go" \
	            "${LOCAL_PROTOBUF}/java/core/src/main/resources" \
	            "${LOCAL_PROTOBUF}/src" \
	            -type f -name '*.proto'`; do \
		${GENERATE_UPSTREAM_SRCS} \
		  --tfiws_out=_test/upstream $$p || exit 1; \
	done
	for d in ${PROTOS_DIRS}; do \
	    mkdir -p _test/$$d ; \
		${GENERATE_PROTOS_SRCS} \
		  -I Protos/$$d \
		  --tfiws_out=_test/$$d \
		  `find Protos/$$d -type f -name "*.proto"` || exit 1; \
	done
	# Specific test of `EnumGeneration=NonExhaustive` in Reference
	@mkdir -p _test/Tests/protoc-gen-swiftTests/NonExhaustive
	${GENERATE_PROTOS_SRCS} \
	    -I Protos/Tests/protoc-gen-swiftTests \
		--tfiws_opt=Visibility=Public \
		--tfiws_opt=EnumGeneration=NonExhaustive \
		--tfiws_out=_test/Tests/protoc-gen-swiftTests/NonExhaustive \
		Protos/Tests/protoc-gen-swiftTests/enum_generation_test.proto
	@mkdir -p _test/CompileTests/MultiModule
	${GENERATE_PROTOS_SRCS} \
	    -I Protos/CompileTests/MultiModule \
		--tfiws_opt=Visibility=Public \
		--tfiws_opt=ProtoPathModuleMappings=Protos/CompileTests/MultiModule/module_mappings.pbascii \
		--tfiws_out=_test/CompileTests/MultiModule \
		`find Protos/CompileTests/MultiModule -type f -name "*.proto"`
	@mkdir -p _test/CompileTests/InternalImportsByDefault
	${GENERATE_PROTOS_SRCS} \
	    -I Protos/CompileTests/InternalImportsByDefault \
		--tfiws_opt=Visibility=Public \
		--tfiws_opt=UseAccessLevelOnImports=true \
		--tfiws_out=_test/CompileTests/InternalImportsByDefault \
		`find Protos/CompileTests/InternalImportsByDefault -type f -name "*.proto"`
	@mkdir -p _test/CompileTests/WeakImports
	${GENERATE_PROTOS_SRCS} \
	    -I Protos/CompileTests/WeakImports \
		--tfiws_opt=Visibility=Public \
		--tfiws_opt=ExperimentalWeakImports=true \
		--tfiws_opt=ProtoPathModuleMappings=Protos/CompileTests/WeakImports/module_mappings.pbascii \
		--tfiws_out=_test/CompileTests/WeakImports \
		`find Protos/CompileTests/WeakImports -type f -name "*.proto"`

#
# Test the plugin by itself:
#   * Generate output into _test directory
#   * Compare output with reference output in Reference directory
#   * If generated output and reference output don't match exactly, fail.
#
# Of course, this will fail if you've made any changes to the generated output.
# In that case, you'll need to do the following before committing:
#   * `make regenerate` to rebuild the protos used by the runtime and plugin
#   * `make test-runtime` to verify that the runtime works correctly with the new changes
#   * `make reference` to update the Reference directory
#   * MANUALLY go through `git diff Reference` to verify that the generated Swift changed in the way you expect
#   * `make clean build test` to do a final check
#
test-plugin: _test
	diff -ru Reference _test

# Test the SPM plugin.
test-spm-plugin:
	${SWIFT} test --package-path PluginExamples

compile-tests: \
	compile-tests-multimodule \
	compile-tests-internalimportsbydefault \
	compile-tests-nonisolateddeclarations \
	compile-tests-weakimports

# Test that ensures generating public into multiple modules with `import public`
# yields buildable code.
compile-tests-multimodule:
	${SWIFT} test --package-path CompileTests/MultiModule

# Test that ensures that using access level modifiers on imports yields code that's buildable
# when `InternalImportsByDefault` is enabled on the module.
compile-tests-internalimportsbydefault:
	${SWIFT} build --package-path CompileTests/InternalImportsByDefault

# Test that generated code with the `NonisolatedDeclarations` option compiles in a
# target that has `.defaultIsolation(MainActor.self)`.
compile-tests-nonisolateddeclarations:
	${SWIFT} build --package-path CompileTests/NonisolatedDeclarations

# Test that ensures weak imports across multiple modules compile.
# Note that this is a `swift run` because we're verifying the runtime behavior
# of our harness as well as the codegen.
#
# Since this is experimental and requires some features that are only supported
# by Swift 6.3, we don't run the test on earlier compiler versions.
compile-tests-weakimports:
	@SWIFT_MAJOR=$$(${SWIFT} --version 2>/dev/null | sed -E -n 's/.*Swift version ([0-9]+)\.([0-9]+).*/\1/p' | head -n1); \
	SWIFT_MINOR=$$(${SWIFT} --version 2>/dev/null | sed -E -n 's/.*Swift version ([0-9]+)\.([0-9]+).*/\2/p' | head -n1); \
	if [ "$$SWIFT_MAJOR" -gt 6 ] 2>/dev/null || ([ "$$SWIFT_MAJOR" -eq 6 ] && [ "$$SWIFT_MINOR" -ge 3 ]) 2>/dev/null; then \
		SWIFT="${SWIFT}" SWIFTC="${SWIFT}c" ./CompileTests/WeakImports/run_test.sh; \
	fi


# Build the binary size benchmarks and report how much of each benchmark
# executable comes from generated code, the runtime, and everything else. Set
# SIZE_BENCHMARKS_BASELINE to a git ref (for example,
# `make size-benchmarks SIZE_BENCHMARKS_BASELINE=origin/table-driven-branch`)
# to also measure that ref and compare the results.
size-benchmarks:
	SWIFT="${SWIFT}" SWIFTC="${SWIFT}c" ./Benchmarks/BinarySize/run_benchmarks.sh \
		$(if ${SIZE_BENCHMARKS_BASELINE},--baseline "${SIZE_BENCHMARKS_BASELINE}")

# Run the runtime instruction-count and allocation benchmarks in
# Benchmarks/Runtime. Set RUNTIME_BENCHMARKS_BASELINES to one or more
# space-separated git refs (for example,
# `make runtime-benchmarks RUNTIME_BENCHMARKS_BASELINES="origin/main HEAD^1"`)
# to measure those revisions and compare the results.
runtime-benchmarks:
	SWIFT="${SWIFT}" ./Benchmarks/Runtime/run_benchmarks.sh \
		$(foreach ref,${RUNTIME_BENCHMARKS_BASELINES},--baseline "${ref}")

# Ensure all the the different traits compile correct.
# NOTE: Not currently part of the regular "check" target.
check-traits: check-traits-disable-default check-traits-BinaryDelimitedStreams check-traits-FieldMaskUtilities

check-traits-disable-default:
	${SWIFT} test --disable-default-traits

check-traits-BinaryDelimitedStreams:
	${SWIFT} test --traits BinaryDelimitedStreams

check-traits-FieldMaskUtilities:
	${SWIFT} test --traits FieldMaskUtilities

# Rebuild the reference files by running the local version of protoc-gen-swift
# against our menagerie of sample protos.
#
# If you do this, you MUST MANUALLY verify these files before checking them in,
# since the new checkin will become the new main reference.
reference: _test
	@rm -rf Reference && cp -R _test Reference

#
# Rebuild the generated .pb.swift test files by running
# protoc over all the relevant inputs.
#
# Before running this, ensure that:
#  * protoc-gen-swift is built and installed somewhere in your system PATH
#  * protoc is built and installed
#  * PROTOC at the top of this file is set correctly
#
regenerate: \
	regenerate-library-protos \
	regenerate-fuzz-protos \
	regenerate-plugin-protos \
	regenerate-test-protos \
	regenerate-compiletests-protos \
	regenerate-conformance-protos \
	Sources/SwiftProtobufPluginLibrary/PluginLibEditionDefaults.swift \
	Tests/protoc-gen-swiftTests/DescriptorTestData.swift \
	Tests/SwiftProtobufPluginLibraryTests/DescriptorTestData.swift \
	Tests/SwiftProtobufPluginLibraryTests/PluginLibTestingEditionDefaults.swift

# Rebuild just the protos included in the runtime library
# NOTE: dependencies doesn't include the source .proto files, should fix that;
# would also need to list all the outputs.
regenerate-library-protos: build ${PROTOC_GEN_SWIFT} ${PROTOC}
	$(call regenerate_protos,Sources/SwiftProtobuf,--tfiws_opt=Visibility=Public)

# Rebuild just the protos used by the plugin
# NOTE: dependencies doesn't include the source .proto files, should fix that;
# would also need to list all the outputs.
regenerate-plugin-protos: build ${PROTOC_GEN_SWIFT} ${PROTOC}
	$(call regenerate_protos,Sources/SwiftProtobufPluginLibrary,--tfiws_opt=Visibility=Public)
	$(call regenerate_protos,Sources/protoc-gen-swift,--tfiws_opt=Visibility=Package)

# Is this based on the upstream bazel rules `compile_edition_defaults` and
# `embed_edition_defaults`.
Sources/SwiftProtobufPluginLibrary/PluginLibEditionDefaults.swift: build ${PROTOC_GEN_SWIFT} ${PROTOC} Protos/Sources/SwiftProtobuf/google/protobuf/descriptor.proto
	@${PROTOC} \
		--edition_defaults_out=PluginLibEditionDefaults.bin \
		--edition_defaults_minimum=PROTO2 \
		--edition_defaults_maximum=2026 \
		-I Protos/Sources/SwiftProtobuf \
		Protos/Sources/SwiftProtobuf/google/protobuf/descriptor.proto
	$(call embed_bytes_in_swift,PluginLibEditionDefaults.bin,bundledFeatureSetDefaultBytes,$@)

# Some defaults for the testing of custom features
Tests/SwiftProtobufPluginLibraryTests/PluginLibTestingEditionDefaults.swift: build ${PROTOC_GEN_SWIFT} ${PROTOC} Protos/Tests/SwiftProtobufPluginLibraryTests/test_features.proto
	@${PROTOC} \
		--edition_defaults_out=PluginLibTestingEditionDefaults.bin \
		--edition_defaults_minimum=PROTO2 \
		--edition_defaults_maximum=2026 \
		-I Protos/Sources/SwiftProtobuf \
		-I Protos/Tests/SwiftProtobufPluginLibraryTests \
		Protos/Tests/SwiftProtobufPluginLibraryTests/test_features.proto
	$(call embed_bytes_in_swift,PluginLibTestingEditionDefaults.bin,testFeatureSetDefaultBytes,$@)

# Rebuild just the protos used by the tests
# NOTE: dependencies doesn't include the source .proto files, should fix that;
# would also need to list all the outputs.
regenerate-test-protos: build ${PROTOC_GEN_SWIFT} ${PROTOC} Protos/Tests/SwiftProtobufTests/generated_swift_names_enums.proto Protos/Tests/SwiftProtobufTests/generated_swift_names_enum_cases.proto Protos/Tests/SwiftProtobufTests/generated_swift_names_fields.proto Protos/Tests/SwiftProtobufTests/generated_swift_names_messages.proto
	$(call regenerate_protos,Tests/SwiftProtobufTests)
	$(call regenerate_protos,Tests/SwiftProtobufPluginLibraryTests)

# Rebuild the protos for FuzzTesting/Sources/FuzzCommon, the file lives in the
# Protos/Tests/SwiftProtobufTests to have just one copy.
regenerate-fuzz-protos: build ${PROTOC_GEN_SWIFT} ${PROTOC}
	$(call prepare_pb_swift_staging,FuzzTesting/Sources/FuzzCommon)
	${GENERATE_PROTOS_SRCS} \
	    -I Protos/Tests/SwiftProtobufTests \
		--tfiws_opt=FileNaming=DropPath \
		--tfiws_opt=Visibility=Public \
		--tfiws_out=${REGEN_TMP_DIR}/FuzzTesting/Sources/FuzzCommon \
		Protos/Tests/SwiftProtobufTests/fuzz_testing.proto
	$(call sync_pb_swift,FuzzTesting/Sources/FuzzCommon)

SWIFT_PLUGINLIB_DESCRIPTOR_TEST_PROTOS= \
	Protos/Tests/SwiftProtobufPluginLibraryTests/pluginlib_descriptor_test.proto \
	Protos/Tests/SwiftProtobufPluginLibraryTests/pluginlib_descriptor_test2.proto \
	Protos/Tests/SwiftProtobufPluginLibraryTests/pluginlib_descriptor_test_import.proto \
	Protos/Tests/SwiftProtobufPluginLibraryTests/pluginlib_descriptor_delimited.proto \
	Protos/Tests/SwiftProtobufPluginLibraryTests/unittest_delimited.proto \
	Protos/Tests/SwiftProtobufPluginLibraryTests/unittest_delimited_import.proto \
	Protos/Sources/SwiftProtobufPluginLibrary/swift_protobuf_module_mappings.proto

Tests/SwiftProtobufPluginLibraryTests/DescriptorTestData.swift: build ${PROTOC_GEN_SWIFT} ${PROTOC} ${SWIFT_PLUGINLIB_DESCRIPTOR_TEST_PROTOS}
	@${PROTOC} \
		--include_source_info \
		--descriptor_set_out=PluginLibDescriptorTestData.bin \
		-I Protos/Sources/SwiftProtobuf \
		-I Protos/Sources/SwiftProtobufPluginLibrary \
		-I Protos/Tests/SwiftProtobufPluginLibraryTests \
		${SWIFT_PLUGINLIB_DESCRIPTOR_TEST_PROTOS}
	$(call embed_bytes_in_swift,PluginLibDescriptorTestData.bin,fileDescriptorSetBytes,$@)

SWIFT_PLUGIN_DESCRIPTOR_TEST_PROTOS= \
       Protos/Tests/protoc-gen-swiftTests/plugin_descriptor_test.proto

Tests/protoc-gen-swiftTests/DescriptorTestData.swift: build ${PROTOC_GEN_SWIFT} ${PROTOC} ${SWIFT_PLUGIN_DESCRIPTOR_TEST_PROTOS}
	@${PROTOC} \
		--descriptor_set_out=PluginDescriptorTestData.bin \
		-I Protos/Tests/protoc-gen-swiftTests \
		${SWIFT_PLUGIN_DESCRIPTOR_TEST_PROTOS}
	$(call embed_bytes_in_swift,PluginDescriptorTestData.bin,fileDescriptorSetBytes,$@)

#
# Collect a list of words that appear in the SwiftProtobuf library
# source.  These are words that may cause problems for generated code.
#
# The logic here builds a word list as follows:
#  = Look at every Swift source file in the library
#  = Take every line with the word 'public', 'func', or 'var'
#  = Remove any comments from the line.
#  = Remove any string literals from the line.
#  = Break each such line into words (stripping all punctuation)
#  = Remove words that differ only in case
#  = Remove anything that will cause proto parsing issues (things named "reserved")
#
# Selecting lines with 'public', 'func' or 'var' ensures we get every
# public protocol, struct, enum, or class name, as well as every
# method or property defined in a public protocol, struct, or class.
# It also gives us a large collection of Swift names.
Protos/mined_words.txt: Sources/SwiftProtobuf/*.swift
	@echo Building $@
	@cat $^ | \
	grep -E '\b(public|func|var)\b' | \
	grep -vE '\b(private|internal|fileprivate)\b' | \
	sed -e 's|//.*$$||g' | \
	sed -e 's|"\([^"\\]*\\.\)*[^"]*"||g' | \
	sed -e 's/[^a-zA-Z0-9_]/ /g' | \
	tr " " "\n" | \
	sed -e 's/^_//' | \
	sort -uf | \
	grep -vE '(reserved)' | \
	grep '^[a-zA-Z_]' > $@.tmp
	$(call replace_if_changed,$@.tmp,$@)

# Build some proto files full of landmines
#
# This takes the word list Protos/mined_words.txt and uses
# it to build several proto files:
#  = Build a message with one `int32` field for each word
#  = Build an enum with a case for each such word
#  = Build a message with a submessage named with each word
#  = Build a message with an enum named with each word
#
# If the Swift compiler can actually compile the result, that suggests
# we can correctly handle every symbol in the library itself that
# might cause problems.  Failures compiling this indicate weaknesses
# in protoc-gen-swift's name sanitization logic.
#
# Helper: $(call generate_swift_names_proto,<decl_header>,<awk_script>,<output_proto_file>)
define generate_swift_names_proto
@echo Building $(3)
@echo '// See Makefile for the logic that generates this' > $(3).tmp
@echo '// Protoc errors imply this file is being generated incorrectly' >> $(3).tmp
@echo '// Swift compile errors are probably bugs in protoc-gen-swift' >> $(3).tmp
@echo 'syntax = "proto3";' >> $(3).tmp
@echo 'package swift_proto_testing.generated;' >> $(3).tmp
@echo '$(1)' >> $(3).tmp
@cat Protos/mined_words.txt | ${AWK} '$(2)' >> $(3).tmp
@echo '}' >> $(3).tmp
$(call replace_if_changed,$(3).tmp,$(3))
endef

Protos/Tests/SwiftProtobufTests/generated_swift_names_fields.proto: Protos/mined_words.txt
	$(call generate_swift_names_proto,message GeneratedSwiftReservedFields {,BEGIN{n = 1} {print "  int32 " $$1 " = " n ";"; n += 1 },$@)

Protos/Tests/SwiftProtobufTests/generated_swift_names_enum_cases.proto: Protos/mined_words.txt
	$(call generate_swift_names_proto,enum GeneratedSwiftReservedEnum {,BEGIN{n = 1; print "  NONE = 0;"} {print "  " $$1 " = " n ";"; n += 1 },$@)

Protos/Tests/SwiftProtobufTests/generated_swift_names_messages.proto: Protos/mined_words.txt
	$(call generate_swift_names_proto,message GeneratedSwiftReservedMessages {,{print "  message " $$1 " { int32 " $$1 " = 1; }"},$@)

Protos/Tests/SwiftProtobufTests/generated_swift_names_enums.proto: Protos/mined_words.txt
	$(call generate_swift_names_proto,message GeneratedSwiftReservedEnums {,{print "  enum " $$1 " { NONE_" $$1 " = 0; }"},$@)

# Rebuild just the protos used by the conformance test runner.
regenerate-conformance-protos: build ${PROTOC_GEN_SWIFT} ${PROTOC}
	$(call regenerate_protos,Sources/Conformance)

# Rebuild just the protos used by the CompileTests.
regenerate-compiletests-protos: \
	regenerate-compiletests-multimodule-protos \
	copy-compiletests-internalimportsbydefault-protos \
	copy-compiletests-nonisolateddeclarations-protos \
	regenerate-compiletests-weakimports-protos

# Update the CompileTests/MultiModule files.
# NOTE: Any changes here must also be done on the "_test" target so it
# generates in the same way.
regenerate-compiletests-multimodule-protos: build ${PROTOC_GEN_SWIFT} ${PROTOC}
	$(call prepare_pb_swift_staging,CompileTests/MultiModule)
	${GENERATE_PROTOS_SRCS} \
	    -I Protos/CompileTests/MultiModule \
		--tfiws_opt=Visibility=Public \
		--tfiws_opt=ProtoPathModuleMappings=Protos/CompileTests/MultiModule/module_mappings.pbascii \
		--tfiws_out=${REGEN_TMP_DIR}/CompileTests/MultiModule \
		`find Protos/CompileTests/MultiModule -type f -name "*.proto"`
	$(call sync_pb_swift,CompileTests/MultiModule)

# Update the CompileTests/WeakImports files.
# NOTE: Any changes here must also be done on the "_test" target so it
# generates in the same way.
regenerate-compiletests-weakimports-protos: build ${PROTOC_GEN_SWIFT} ${PROTOC}
	$(call prepare_pb_swift_staging,CompileTests/WeakImports)
	${GENERATE_PROTOS_SRCS} \
	    -I Protos/CompileTests/WeakImports \
		--tfiws_opt=Visibility=Public \
		--tfiws_opt=ExperimentalWeakImports=true \
		--tfiws_opt=ProtoPathModuleMappings=Protos/CompileTests/WeakImports/module_mappings.pbascii \
		--tfiws_out=${REGEN_TMP_DIR}/CompileTests/WeakImports \
		`find Protos/CompileTests/WeakImports -type f -name "*.proto"`
	$(call sync_pb_swift,CompileTests/WeakImports)

# We use the plugin for the InternalImportsByDefault test, so we don't actually need to regenerate
# anything. However, to keep the protos centralised in a single place (the Protos directory),
# this simply copies those files to the InternalImportsByDefault package in case they change.
copy-compiletests-internalimportsbydefault-protos:
	@for p in Protos/CompileTests/InternalImportsByDefault/*; do \
		dst="CompileTests/InternalImportsByDefault/Sources/InternalImportsByDefault/Protos/$$(basename "$$p")"; \
		if [ ! -f "$$dst" ] || ! cmp -s "$$p" "$$dst"; then cp "$$p" "$$dst"; fi; \
	done

# We use the plugin for the NonisolatedDeclarations test, so we don't actually need to regenerate
# anything. However, to keep the protos centralised in a single place (the Protos directory), this
# simply copies those files to the NonisolatedDeclarations package in case they change.
copy-compiletests-nonisolateddeclarations-protos:
	@for p in Protos/CompileTests/NonisolatedDeclarations/*; do \
		dst="CompileTests/NonisolatedDeclarations/Sources/NonisolatedDeclarations/Protos/$$(basename "$$p")"; \
		if [ ! -f "$$dst" ] || ! cmp -s "$$p" "$$dst"; then cp "$$p" "$$dst"; fi; \
	done

# Helper to check if there is a protobuf checkout as expected.
check-for-protobuf-checkout:
	@if [ ! -d "${GOOGLE_PROTOBUF_CHECKOUT}/src/google/protobuf" ]; then \
	  echo "ERROR: ${GOOGLE_PROTOBUF_CHECKOUT} does not appear to be a checkout of"; \
	  echo "ERROR:   github.com/protocolbuffers/protobuf. Please check it out or set"; \
	  echo "ERROR:   GOOGLE_PROTOBUF_CHECKOUT to point to a checkout."; \
	  exit 1; \
	fi

#
# Helper to update the .proto files copied from the protocolbuffers/protobuf distro.
#
# (We also have to pick up some the the [LANG]_features.proto files for language
# specific Editions, if when generating we used a release protoc, then they would
# be copied like the WKTs to live "next too" the compiler and we wouldn't need to
# provide them on input paths.)
#
update-proto-files: check-for-protobuf-checkout
	@rm -rf Protos/Sources/Conformance/conformance/test_protos && mkdir -p Protos/Sources/Conformance/conformance/test_protos
	@cp -v "${GOOGLE_PROTOBUF_CHECKOUT}"/conformance/*.proto Protos/Sources/Conformance/conformance
	@cp -v "${GOOGLE_PROTOBUF_CHECKOUT}"/conformance/test_protos/*.proto Protos/Sources/Conformance/conformance/test_protos
	@rm -rf Protos/Sources/Conformance/google && mkdir -p Protos/Sources/Conformance/google/protobuf Protos/Sources/Conformance/editions
	@cp -v \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/test_messages_proto2.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/test_messages_proto3.proto \
	  Protos/Sources/Conformance/google/protobuf/
	@cp -v \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/editions/golden/test_messages_proto2_editions.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/editions/golden/test_messages_proto3_editions.proto \
	  Protos/Sources/Conformance/editions/
	@rm -rf Protos/Sources/SwiftProtobuf/google && mkdir -p Protos/Sources/SwiftProtobuf/google/protobuf
	@cp -v \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/timestamp.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/field_mask.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/api.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/duration.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/struct.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/wrappers.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/source_context.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/any.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/type.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/empty.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/descriptor.proto \
	  Protos/Sources/SwiftProtobuf/google/protobuf
	@rm -rf Protos/Sources/SwiftProtobufPluginLibrary/google && mkdir -p Protos/Sources/SwiftProtobufPluginLibrary/google/protobuf/compiler
	@cp -v "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/compiler/*.proto Protos/Sources/SwiftProtobufPluginLibrary/google/protobuf/compiler
	@rm -rf Protos/Sources/protoc-gen-swift/google && mkdir -p Protos/Sources/protoc-gen-swift/google/protobuf/compiler
	@cp -v \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/json_options.proto \
	  "${GOOGLE_PROTOBUF_CHECKOUT}"/src/google/protobuf/json_enumvalue_options.proto \
	  Protos/Sources/protoc-gen-swift/google/protobuf

#
# Helper to see if update-proto-files should be done
#
# Usually want to also provide `GOOGLE_PROTOBUF_CHECKOUT=some_local_head_protobuf` so
# you are checking against a state this project hasn't adopted yet.
#
# Since there are multiple things to check we direct the diffs all into a file and check
# at the end.
check-proto-files: check-for-protobuf-checkout
	@rm -f _check_protos.txt && touch _check_protos.txt
	@for p in `cd ${GOOGLE_PROTOBUF_CHECKOUT} && ls conformance/*.proto conformance/test_protos/*.proto`; do \
		diff -u "Protos/Sources/Conformance/$$p" "${GOOGLE_PROTOBUF_CHECKOUT}/$$p" >> _check_protos.txt; \
	done ; \
	for p in `cd ${GOOGLE_PROTOBUF_CHECKOUT}/src && ls google/protobuf/*.proto | grep -v test | grep -v features | grep -v option | grep -v sample`; do \
		diff -u "Protos/Sources/SwiftProtobuf/$$p" "${GOOGLE_PROTOBUF_CHECKOUT}/src/$$p" >> _check_protos.txt; \
	done ; \
	for p in `cd ${GOOGLE_PROTOBUF_CHECKOUT}/src && ls google/protobuf/compiler/*.proto`; do \
		diff -u "Protos/Sources/SwiftProtobufPluginLibrary/$$p" "${GOOGLE_PROTOBUF_CHECKOUT}/src/$$p" >> _check_protos.txt; \
	done ; \
	for p in `cd ${GOOGLE_PROTOBUF_CHECKOUT}/src && ls google/protobuf/json_*options*.proto`; do \
		diff -u "Protos/Sources/protoc-gen-swift/$$p" "${GOOGLE_PROTOBUF_CHECKOUT}/src/$$p" >> _check_protos.txt; \
	done ; \
	if [ -s _check_protos.txt ] ; then \
	    cat _check_protos.txt; \
	    rm -f _check_protos.txt; \
	    echo "ERROR: Time to do a 'make update-proto-files'"; \
	    exit 1; \
	else \
	    rm -f _check_protos.txt; \
	fi

check-for-conformance-runner:
	@if [ ! -x "${CONFORMANCE_TEST_RUNNER}" ]; then \
	  echo "ERROR: ${CONFORMANCE_TEST_RUNNER} does not appear to exist"; \
	  echo "ERROR:   built build it or set CONFORMANCE_TEST_RUNNER to point"; \
	  echo "ERROR:   a runner."; \
	  exit 1; \
	fi

# Runs the conformance tests.
test-conformance: check-for-conformance-runner build Sources/Conformance/failure_list_swift.txt Sources/Conformance/text_format_failure_list_swift.txt
	$(CONFORMANCE_TEST_RUNNER) \
	  --enforce_recommended \
	  --failure_list Sources/Conformance/failure_list_swift.txt \
	  --text_format_failure_list Sources/Conformance/text_format_failure_list_swift.txt \
	  --maximum_edition 2026 \
	  $(SWIFT_CONFORMANCE_PLUGIN)
