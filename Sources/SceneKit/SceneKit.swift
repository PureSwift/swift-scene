// Apple's SceneKit framework, for platforms that don't ship it: `SceneSCN` implements SceneKit's API on SceneGraph,
// and this module re-exports it, so `import SceneKit` works unchanged.
//
// On Apple platforms this module is empty: `import SceneKit` there is Apple's framework.
#if !canImport(Darwin)
@_exported import SceneSCN
@_exported import Foundation
#endif
