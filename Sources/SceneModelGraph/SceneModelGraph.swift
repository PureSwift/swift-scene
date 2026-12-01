// SceneModelGraph: conversions between SceneModel's assets and SceneGraph's scenes, the counterpart of
// SceneKit's SCNScene(mdlAsset:) and SCNGeometry(mdlMesh:). It converts Model I/O's conventions to SceneCore's here,
// such as bottom-origin texture coordinates to top-origin ones, and nowhere else. See Docs/ModelIOPlan.md.

import SceneGraph
import SceneModel
