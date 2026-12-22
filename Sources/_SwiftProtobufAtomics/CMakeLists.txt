add_library(_SwiftProtobufAtomics INTERFACE)
target_include_directories(_SwiftProtobufAtomics INTERFACE
  $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
  $<INSTALL_INTERFACE:include/_SwiftProtobufAtomics>)

install(TARGETS _SwiftProtobufAtomics)
install(DIRECTORY include/
  DESTINATION include/_SwiftProtobufAtomics)
set_property(GLOBAL APPEND PROPERTY Protobuf_EXPORTS _SwiftProtobufAtomics)
