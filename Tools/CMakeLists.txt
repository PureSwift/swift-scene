scene_add_tool(scene-convert)
target_link_libraries(scene-convert PRIVATE
  SceneCore SceneGraph SceneFormats SceneUSD SceneArchive ArgumentParser)

if(SCENE_BUILD_SDL)
  scene_add_tool(scene-viewer)
  target_link_libraries(scene-viewer PRIVATE
    SceneCore SceneGraph SceneFormats SceneUSD SceneSDL SDL3Swift ArgumentParser)
endif()
