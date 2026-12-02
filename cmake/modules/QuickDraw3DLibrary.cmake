# libQuickDraw3D: QuickDraw 3D 1.6's C API, for programs written against
# Apple's headers, over SceneQuickDraw3D, drawing pixmaps with SceneSDL.
#
# One shared library, from SceneQuickDraw3DABI's Swift and CQuickDraw3D's
# stubs, exporting exactly the functions the headers declare: the ELF version
# script or the Mach-O exported symbols list that
# Tools/quickdraw3d-abi/generate-abi.py writes hides everything else, Swift's
# symbols included. Its headers install under include/QuickDraw3D, so a program
# includes <QD3D.h> with -I<prefix>/include/QuickDraw3D, as it included Apple's.
#
#   scene_add_quickdraw3d_library(<engine target> <SDL target>)

include(GNUInstallDirs)

function(scene_add_quickdraw3d_library engine sdl)
  set(source_dir ${PROJECT_SOURCE_DIR}/Sources)
  file(GLOB abi_sources CONFIGURE_DEPENDS ${source_dir}/SceneQuickDraw3DABI/*.swift)

  add_library(QuickDraw3D SHARED ${abi_sources} ${source_dir}/CQuickDraw3D/stubs.c)
  set_target_properties(QuickDraw3D PROPERTIES
    # MathAPI.swift names its own module, as SwiftPM builds it.
    Swift_MODULE_NAME SceneQuickDraw3DABI
    # The link the Swift driver does, which brings the Swift runtime.
    LINKER_LANGUAGE Swift
    C_VISIBILITY_PRESET hidden
    VERSION 1.6.0
    SOVERSION 1)
  target_compile_options(QuickDraw3D PRIVATE
    $<$<COMPILE_LANGUAGE:Swift>:${SCENE_SWIFT_FEATURES}>)
  # The headers for stubs.c, and their module map for the Swift.
  target_include_directories(QuickDraw3D PRIVATE ${source_dir}/CQuickDraw3D/include)
  target_compile_definitions(QuickDraw3D PRIVATE $<$<COMPILE_LANGUAGE:C>:Q3_EXPORT_SYMBOLS>)
  target_link_libraries(QuickDraw3D PRIVATE ${engine} ${sdl})

  if(APPLE)
    # CMake gives a Swift link no Mach-O versions of its own.
    target_link_options(QuickDraw3D PRIVATE
      "LINKER:-exported_symbols_list,${source_dir}/CQuickDraw3D/QuickDraw3D.exp"
      "LINKER:-compatibility_version,1.0.0"
      "LINKER:-current_version,1.6.0")
  else()
    target_link_options(QuickDraw3D PRIVATE
      "LINKER:--version-script=${source_dir}/CQuickDraw3D/QuickDraw3D.vers")
  endif()
  set_property(TARGET QuickDraw3D APPEND PROPERTY LINK_DEPENDS
    ${source_dir}/CQuickDraw3D/QuickDraw3D.exp ${source_dir}/CQuickDraw3D/QuickDraw3D.vers)

  install(TARGETS QuickDraw3D
    LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
  install(DIRECTORY ${source_dir}/CQuickDraw3D/include/
    DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}/QuickDraw3D
    FILES_MATCHING PATTERN "QD3D*.h")
endfunction()
