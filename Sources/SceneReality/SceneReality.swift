// RealityKit's API — Entity, Component, System, Scene, ModelEntity, MeshResource, materials and ARView — over
// SceneCore's EntityStore, so RealityKit code builds and runs where Apple's framework isn't. The `RealityKit` module
// re-exports it there.
//
// SceneCore's `Transform` and `BoundingBox` are RealityKit's: they have its fields and meanings. Where there is no simd
// module, SceneCore gives simd's names (`simd_quatf`, `float4x4`), so `import RealityKit` brings them as Apple's does.
@_exported import SceneCore
// As RealityKit's does, `import SceneReality` brings Foundation and the platform's colour type: `NSColor` or `UIColor`.
@_exported import Foundation
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
@_exported import AppKit
#elseif canImport(UIKit)
@_exported import UIKit
#endif
