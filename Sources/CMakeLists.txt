scene_add_library(SceneCore)

scene_add_library(SceneGraph)
target_link_libraries(SceneGraph PUBLIC SceneCore)

# A software drawing engine for RAVE.
scene_add_library(SceneRAVE)

# The same with OpenGL ES, or any current OpenGL.
scene_add_library(SceneRAVEGL)
target_link_libraries(SceneRAVEGL PUBLIC SceneRAVE PRIVATE ${CMAKE_DL_LIBS})

# The baked scene form, which a program reads without a format's decoder.
scene_add_library(SceneArchive)
target_link_libraries(SceneArchive PUBLIC SceneCore SceneGraph BinaryParsing)

scene_add_library(SceneFormats)
target_link_libraries(SceneFormats PUBLIC SceneCore SceneGraph PNG Zlib JPEG BinaryParsing)

scene_add_library(SceneUSD)
target_link_libraries(SceneUSD PUBLIC
  SceneCore SceneGraph SceneFormats BinaryParsing)

scene_add_library(SceneUSDKit)
target_link_libraries(SceneUSDKit PUBLIC SceneUSD)

scene_add_library(USDKit)
target_link_libraries(USDKit PUBLIC SceneUSDKit)

scene_add_library(SceneModel)
target_link_libraries(SceneModel PUBLIC SceneCore SceneFormats SceneUSD)

scene_add_library(SceneModelGraph)
target_link_libraries(SceneModelGraph PUBLIC SceneModel SceneGraph)

scene_add_library(SceneQuickDraw3D)
target_link_libraries(SceneQuickDraw3D PUBLIC SceneCore SceneGraph SceneFormats)

scene_add_library(SceneSCN)
target_link_libraries(SceneSCN PUBLIC SceneCore SceneGraph SceneFormats SceneUSD)

# SceneKit, re-exporting SceneSCN, where Apple's framework isn't there to be hidden by it.
if(NOT APPLE)
  scene_add_library(SceneKit)
  target_link_libraries(SceneKit PUBLIC SceneSCN)
endif()

scene_add_library(SceneReality)
target_link_libraries(SceneReality PUBLIC SceneCore SceneGraph SceneFormats SceneUSD)

# RealityKit, re-exporting SceneReality, where Apple's framework isn't there to be hidden by it.
if(NOT APPLE)
  scene_add_library(RealityKit)
  target_link_libraries(RealityKit PUBLIC SceneReality)
endif()

# Physics3D, Box3D ported to Swift, and ScenePhysics over it.
if(SCENE_BUILD_PHYSICS)
  scene_add_library(Physics3D)

  scene_add_library(ScenePhysics)
  target_link_libraries(ScenePhysics PUBLIC SceneCore SceneGraph Physics3D)

  # SceneKit's physics API, over ScenePhysics.
  scene_add_library(SceneSCNPhysics)
  target_link_libraries(SceneSCNPhysics PUBLIC SceneCore SceneGraph SceneSCN ScenePhysics)

  # RealityKit's collision and physics, which RealityKit re-exports where it's built.
  scene_add_library(SceneRealityPhysics)
  target_link_libraries(SceneRealityPhysics PUBLIC SceneReality ScenePhysics Physics3D)
  if(NOT APPLE)
    target_link_libraries(RealityKit PUBLIC SceneRealityPhysics)
  endif()
endif()

# RealityKit's generated text, over the installed FreeTypeSwift and FontConfig
# modules, which RealityKit re-exports where it's built.
if(SCENE_BUILD_TEXT)
  scene_add_library(SceneRealityText)
  target_link_libraries(SceneRealityText PUBLIC SceneReality FreeTypeSwift FontConfig)
  if(NOT APPLE)
    target_link_libraries(RealityKit PUBLIC SceneRealityText)
  endif()
endif()

# The OpenGL renderer, which needs nothing but a GL context's procedure lookup.
scene_add_library(SceneGL)
target_link_libraries(SceneGL PUBLIC SceneCore)

if(SCENE_BUILD_SDL)
  scene_add_library(SceneSDL)
  target_link_libraries(SceneSDL PUBLIC SceneCore SceneGL SDL3Swift)
  # SCNView and SCNRenderer draw offscreen through it; without it they draw nothing.
  target_link_libraries(SceneSCN PUBLIC SceneSDL)
  # ARView draws offscreen through it too.
  target_link_libraries(SceneReality PUBLIC SceneSDL)
endif()

# libQuickDraw3D draws pixmap draw contexts with SceneSDL's offscreen OpenGL.
if(SCENE_BUILD_QUICKDRAW3D)
  if(NOT SCENE_BUILD_SDL)
    message(FATAL_ERROR "SCENE_BUILD_QUICKDRAW3D needs SCENE_BUILD_SDL")
  endif()
  include(QuickDraw3DLibrary)
  scene_add_quickdraw3d_library(SceneQuickDraw3D SceneSDL)
endif()
