// Apple's RealityKit framework, for platforms that don't ship it: `SceneReality` implements RealityKit's API over
// SceneCore's entity store, and this module re-exports it, so `import RealityKit` works unchanged.
//
// On Apple platforms this module isn't built: `import RealityKit` there is Apple's framework.
#if !canImport(Darwin)
@_exported import SceneReality
@_exported import Foundation
#if canImport(SceneRealityPhysics)
@_exported import SceneRealityPhysics
#endif
#if canImport(SceneRealityUSD)
@_exported import SceneRealityUSD
#endif
#if canImport(SceneRealityText)
@_exported import SceneRealityText
#endif
#endif
