# Where SwiftScene installs, and how its modules are added.

# The Swift resource directory's name for the system: `linux`.
if(NOT SWIFT_SYSTEM_NAME)
  string(TOLOWER "${CMAKE_SYSTEM_NAME}" SWIFT_SYSTEM_NAME)
endif()

# The directory of the resource directory that holds modules for the
# target's architecture. When cross compiling, set this (or
# CMAKE_SYSTEM_PROCESSOR) to the target's.
if(NOT SWIFT_SYSTEM_ARCH)
  set(SWIFT_SYSTEM_ARCH "${CMAKE_SYSTEM_PROCESSOR}")
endif()

set(SCENE_INSTALL_LIBDIR "lib/swift/${SWIFT_SYSTEM_NAME}" CACHE STRING
  "Where libraries install, under the prefix")
set(SCENE_INSTALL_SWIFTMODULEDIR "${SCENE_INSTALL_LIBDIR}/${SWIFT_SYSTEM_ARCH}" CACHE STRING
  "Where Swift modules install, under the prefix")

# Adds one of SwiftScene's Swift libraries, named for its module, from the
# Swift sources in Sources/<name>.
#
#   scene_add_library(<name>)
function(scene_add_library name)
  file(GLOB_RECURSE sources CONFIGURE_DEPENDS
    ${PROJECT_SOURCE_DIR}/Sources/${name}/*.swift)
  add_library(${name} ${sources})
  target_compile_options(${name} PRIVATE ${SCENE_SWIFT_FEATURES})

  set_target_properties(${name} PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES ${CMAKE_Swift_MODULE_DIRECTORY})

  install(TARGETS ${name}
    ARCHIVE DESTINATION ${SCENE_INSTALL_LIBDIR}
    LIBRARY DESTINATION ${SCENE_INSTALL_LIBDIR}
    RUNTIME DESTINATION bin)
  install(FILES
      ${CMAKE_Swift_MODULE_DIRECTORY}/${name}.swiftmodule
      ${CMAKE_Swift_MODULE_DIRECTORY}/${name}.swiftdoc
    DESTINATION ${SCENE_INSTALL_SWIFTMODULEDIR}
    OPTIONAL)
endfunction()

# The upcoming features Package.swift turns on for every target, and the
# package name, which shares declarations with package access across the
# package's modules as SwiftPM does.
set(SCENE_SWIFT_FEATURES
  "SHELL:-enable-upcoming-feature ExistentialAny"
  "SHELL:-enable-upcoming-feature MemberImportVisibility"
  "SHELL:-package-name swift_scene")

# Adds one of swift-scene's tools, from the Swift sources in Tools/<name>.
#
#   scene_add_tool(<name>)
function(scene_add_tool name)
  file(GLOB_RECURSE sources CONFIGURE_DEPENDS
    ${PROJECT_SOURCE_DIR}/Tools/${name}/*.swift)
  add_executable(${name} ${sources})
  # A module name is an identifier: scene_convert, as SwiftPM names it.
  string(REPLACE "-" "_" module ${name})
  set_target_properties(${name} PROPERTIES Swift_MODULE_NAME ${module})
  target_compile_options(${name} PRIVATE -parse-as-library ${SCENE_SWIFT_FEATURES})
  install(TARGETS ${name} RUNTIME DESTINATION bin)
endfunction()
