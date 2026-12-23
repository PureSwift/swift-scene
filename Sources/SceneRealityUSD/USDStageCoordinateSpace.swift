import SceneCore
import SceneReality
import SceneUSD
@_spi(SceneRealityEngine) import SceneUSD
import SceneUSDKit
@_spi(SceneRealityEngine) import SceneUSDKit
#if os(visionOS)
public import SceneReality
public import SceneUSDKit
public import Spatial
#endif

extension USDStageComponent {

    /// Where a prim is below the entity that draws its stage: at a time code, or else at the one it's drawn at.
    @MainActor
    static func placement(of path: USDLayer.Path, on root: Entity, timeCode: SceneUSDKit.USDStage.TimeCode?) throws -> Matrix4x4 {
        guard let component = root.components[USDStageComponent.self], let stage = component.stage else {
            throw USDRenderError("The entity draws no stage")
        }
        let time = (timeCode ?? component.timeCode).value ?? -.greatestFiniteMagnitude
        let evaluator = USDStageMeshes(stage: try SceneUSD.USDStage(usda: USDStageSource(stage).usda)) { _ in nil }
        guard let place = try evaluator.placement(of: path.text, at: time) else { throw USDRenderError("There's no prim at \(path.text)") }
        return place
    }
}

#if os(visionOS)
/// A prim's space within that of the entity that draws its stage, as the stage has it when it's asked.
@available(visionOS 26.0, *)
private struct StagePrimSpace: @MainActor CoordinateSpace3DFloat {
    typealias AncestorCoordinateSpace = Entity

    let root: Entity
    let path: USDLayer.Path
    let timeCode: SceneUSDKit.USDStage.TimeCode?

    @MainActor var ancestorSpace: Entity? { root }

    @MainActor func ancestorFromSpaceTransformFloat() throws -> ProjectiveTransform3DFloat {
        ProjectiveTransform3DFloat(try USDStageComponent.placement(of: path, on: root, timeCode: timeCode))
    }
}

@available(visionOS 26.0, *)
public extension USDStageComponent {
    /// The space of a prim of the stage an entity draws, at a time code, or else at the one it's drawn at.
    @MainActor
    static func coordinateSpace(on root: Entity, at path: USDLayer.Path, timeCode: SceneUSDKit.USDStage.TimeCode? = nil) -> some CoordinateSpace3DFloat {
        StagePrimSpace(root: root, path: path, timeCode: timeCode)
    }
}
#endif
