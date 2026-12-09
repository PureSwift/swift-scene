# Builds SwiftScene as shared Swift libraries for a system image (Buildroot and
# the like), where Swift modules live in the compiler's resource directory and
# programs link them like the system's own libraries.
#
# SwiftPM (Package.swift) stays the way to develop and test SwiftScene.
# swift-png, swift-zlib, swift-jpeg, swift-binary-parsing, SDL3Swift, swift-argument-parser and
# box3d are the installed ones, found where the compiler finds its own modules,
# in search paths given in CMAKE_Swift_FLAGS, or (box3d) by find_package.

cmake_minimum_required(VERSION 3.22...4.2)

if(POLICY CMP0157)
  # Swift's new build model: modules are emitted on their own, in parallel.
  cmake_policy(SET CMP0157 NEW)
endif()

project(SwiftScene
  LANGUAGES Swift)

option(BUILD_SHARED_LIBS "Build shared libraries" ON)
option(SCENE_BUILD_PHYSICS "Build ScenePhysics, over Box3D" ON)
option(SCENE_BUILD_SDL "Build SceneSDL and scene-viewer, over SDL3Swift" ON)
option(SCENE_BUILD_TEXT "Build SceneRealityText, over FreeTypeSwift and FontConfig" ON)
option(SCENE_BUILD_TOOLS "Build scene-convert, and scene-viewer with SCENE_BUILD_SDL" ON)
option(SCENE_BUILD_QUICKDRAW3D "Build libQuickDraw3D, QuickDraw 3D 1.6's C API" ON)

if(SCENE_BUILD_QUICKDRAW3D)
  # The C half of libQuickDraw3D: the stubs of functions not yet in Swift.
  enable_language(C)
endif()

set(CMAKE_Swift_LANGUAGE_VERSION 6)

set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_Swift_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/swift)

list(APPEND CMAKE_MODULE_PATH ${PROJECT_SOURCE_DIR}/cmake/modules)
include(SwiftSceneSupport)

add_subdirectory(Sources)
if(SCENE_BUILD_TOOLS)
  add_subdirectory(Tools)
endif()
