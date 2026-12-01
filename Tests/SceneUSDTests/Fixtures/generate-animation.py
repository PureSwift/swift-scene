"""Author the animation and skinning fixtures with OpenUSD and record what OpenUSD computes from them.

Run with OpenUSD 26.11's Python API (`pip install usd-core`):

    python3 generate-animation.py

Writes `animation.usda`, `skinning.usda` and `animation-reference.json` beside this script. The reference holds,
for each file and time code, every Xformable prim's local-to-world matrix and every mesh's world-space points:
OpenUSD's own time-sample interpolation, and for skinned meshes `UsdSkel`'s skinning, moved from skeleton space to
the world by the skeleton's transform. Matrices are written row by row, which in our column-vector convention is
column-major.
"""
from pathlib import Path
import json

from pxr import Gf, Sdf, Usd, UsdGeom, UsdSkel, Vt

here = Path(__file__).parent


def stage(name, end):
    path = here / name
    if path.exists():
        path.unlink()
    result = Usd.Stage.CreateNew(str(path))
    result.SetStartTimeCode(0)
    result.SetEndTimeCode(end)
    result.SetTimeCodesPerSecond(24)
    UsdGeom.SetStageUpAxis(result, UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(result, 1)
    return result


def quad(prim_stage, path, size=1.0):
    mesh = UsdGeom.Mesh.Define(prim_stage, path)
    s = size
    mesh.CreatePointsAttr([(-s, 0, -s), (s, 0, -s), (s, 0, s), (-s, 0, s)])
    mesh.CreateFaceVertexCountsAttr([4])
    mesh.CreateFaceVertexIndicesAttr([0, 3, 2, 1])
    mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
    return mesh


# MARK: Transforms and points over time

animation = stage("animation.usda", 48)
UsdGeom.Xform.Define(animation, "/World")
animation.SetDefaultPrim(animation.GetPrimAtPath("/World"))

mover = UsdGeom.Xform.Define(animation, "/World/Mover")
translate = mover.AddTranslateOp()
translate.Set(Gf.Vec3d(0, 0, 0), 0)
translate.Set(Gf.Vec3d(2, 0, 0), 24)
translate.Set(Gf.Vec3d(2, 4, 0), 48)
rotate = mover.AddRotateXYZOp()
rotate.Set(Gf.Vec3f(0, 0, 0), 0)
rotate.Set(Gf.Vec3f(30, 90, 0), 48)
scale = mover.AddScaleOp()
scale.Set(Gf.Vec3f(1, 1, 1))  # A default that the samples override.
scale.Set(Gf.Vec3f(1, 1, 1), 12)
scale.Set(Gf.Vec3f(2, 1, 0.5), 36)

box = quad(animation, "/World/Mover/Box")
tilt = box.AddRotateXOp(opSuffix="tilt")
tilt.Set(0.0, 0)
tilt.Set(45.0, 48)
orient = box.AddOrientOp()
orient.Set(Gf.Quatf(1, 0, 0, 0), 0)
orient.Set(Gf.Quatf(0.70710677, 0, 0.70710677, 0), 24)
orient.Set(Gf.Quatf(0, 0, 1, 0), 48)
box.GetPointsAttr().Set(Vt.Vec3fArray([(-1, 0, -1), (1, 0, -1), (1, 0, 1), (-1, 0, 1)]), 0)
box.GetPointsAttr().Set(Vt.Vec3fArray([(-2, 0, -2), (2, 1, -2), (2, 0, 2), (-2, -1, 2)]), 48)

spinner = UsdGeom.Xform.Define(animation, "/World/Spinner")
pivot = spinner.AddTranslateOp(opSuffix="pivot")
pivot.Set(Gf.Vec3d(1, 0, 0))
matrix = spinner.AddTransformOp()
matrix.Set(Gf.Matrix4d(1), 0)
matrix.Set(Gf.Matrix4d().SetRotate(Gf.Rotation(Gf.Vec3d(0, 0, 1), 90)) * Gf.Matrix4d().SetTranslate(Gf.Vec3d(0, 3, 0)), 48)
spinner.AddTranslateOp(opSuffix="pivot", isInverseOp=True)
spun = quad(animation, "/World/Spinner/Panel", 0.5)
UsdGeom.Xformable(spun).AddRotateZOp().Set(15.0)

reset = UsdGeom.Xform.Define(animation, "/World/Mover/Detached")
reset.SetResetXformStack(True)
step = reset.AddTranslateOp()
step.Set(Gf.Vec3d(0, 1, 0), 0)
step.Set(Gf.Vec3d(0, 1, 6), 48)
quad(animation, "/World/Mover/Detached/Plate", 0.25)
animation.GetRootLayer().Save()

# MARK: Skinning

skinning = stage("skinning.usda", 24)
UsdGeom.Xform.Define(skinning, "/World")
skinning.SetDefaultPrim(skinning.GetPrimAtPath("/World"))
offset = UsdGeom.Xform.Define(skinning, "/World/Offset")
offset.AddTranslateOp().Set(Gf.Vec3d(0, 0, -3))
root = UsdSkel.Root.Define(skinning, "/World/Offset/Character")
UsdSkel.BindingAPI.Apply(root.GetPrim())

skeleton = UsdSkel.Skeleton.Define(skinning, "/World/Offset/Character/Skeleton")
UsdGeom.Xformable(skeleton).AddTranslateOp().Set(Gf.Vec3d(0, 0.5, 0))
joints = ["hip", "hip/knee", "hip/knee/ankle", "hip/tail"]
skeleton.CreateJointsAttr(joints)


def translation(x, y, z):
    return Gf.Matrix4d().SetTranslate(Gf.Vec3d(x, y, z))


skeleton.CreateBindTransformsAttr(Vt.Matrix4dArray([translation(0, 0, 0), translation(0, 1, 0), translation(0, 2, 0),
                                                    translation(1, 0, 0)]))
skeleton.CreateRestTransformsAttr(Vt.Matrix4dArray([translation(0, 0, 0), translation(0, 1, 0), translation(0, 1, 0),
                                                    translation(1, 0, 0)]))

walk = UsdSkel.Animation.Define(skinning, "/World/Offset/Character/Skeleton/Walk")
# The animation names its joints in its own order, and leaves the tail at rest.
walk.CreateJointsAttr(["hip/knee", "hip", "hip/knee/ankle"])
translations = walk.CreateTranslationsAttr()
translations.Set(Vt.Vec3fArray([(0, 1, 0), (0, 0, 0), (0, 1, 0)]), 0)
translations.Set(Vt.Vec3fArray([(0, 1, 0), (0.5, 0, 0), (0, 1.5, 0)]), 24)
rotations = walk.CreateRotationsAttr()
rotations.Set(Vt.QuatfArray([Gf.Quatf(1, 0, 0, 0)] * 3), 0)
rotations.Set(Vt.QuatfArray([Gf.Quatf(0.70710677, 0.70710677, 0, 0), Gf.Quatf(0.9238795, 0, 0, 0.38268343),
                             Gf.Quatf(1, 0, 0, 0)]), 12)
rotations.Set(Vt.QuatfArray([Gf.Quatf(0, 1, 0, 0), Gf.Quatf(0.70710677, 0, 0, 0.70710677), Gf.Quatf(0.70710677, 0, 0.70710677, 0)]), 24)
walk.CreateScalesAttr(Vt.Vec3hArray([Gf.Vec3h(1, 1, 1), Gf.Vec3h(1, 1, 1), Gf.Vec3h(2, 2, 2)]))
UsdSkel.BindingAPI.Apply(skeleton.GetPrim()).CreateAnimationSourceRel().SetTargets([walk.GetPath()])
UsdSkel.BindingAPI(root.GetPrim()).CreateSkeletonRel().SetTargets([skeleton.GetPath()])

# A leg of two quads, two influences per point, with a bind transform; it inherits the skeleton from the root.
leg = UsdGeom.Mesh.Define(skinning, "/World/Offset/Character/Leg")
leg.CreatePointsAttr([(-0.5, 0, 0), (0.5, 0, 0), (-0.5, 1, 0), (0.5, 1, 0), (-0.5, 2, 0), (0.5, 2, 0)])
leg.CreateFaceVertexCountsAttr([4, 4])
leg.CreateFaceVertexIndicesAttr([0, 1, 3, 2, 2, 3, 5, 4])
leg.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
UsdGeom.Xformable(leg).AddTranslateOp().Set(Gf.Vec3d(7, 7, 7))  # Ignored: skinned points are in skeleton space.
legBinding = UsdSkel.BindingAPI.Apply(leg.GetPrim())
legBinding.CreateJointIndicesPrimvar(False, 2).Set([0, 0, 0, 0, 0, 1, 0, 1, 1, 2, 1, 2])
legBinding.CreateJointWeightsPrimvar(False, 2).Set([1, 0, 1, 0, 0.5, 0.5, 0.25, 0.75, 0.2, 0.8, 0.1, 0.3])
legBinding.CreateGeomBindTransformAttr(Gf.Matrix4d().SetTranslate(Gf.Vec3d(0, 0, 0.25)))

# A rigid foot: one constant influence.
foot = UsdGeom.Mesh.Define(skinning, "/World/Offset/Character/Foot")
foot.CreatePointsAttr([(0, 2, 0), (0.5, 2, 0), (0, 2, 0.5)])
foot.CreateFaceVertexCountsAttr([3])
foot.CreateFaceVertexIndicesAttr([0, 1, 2])
foot.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
footBinding = UsdSkel.BindingAPI.Apply(foot.GetPrim())
footBinding.CreateJointIndicesPrimvar(True, 1).Set([2])
footBinding.CreateJointWeightsPrimvar(True, 1).Set([1])

# Five influences per point.
tail = UsdGeom.Mesh.Define(skinning, "/World/Offset/Character/Tail")
tail.CreatePointsAttr([(1, 0, 0), (2, 0, 0), (1, 1, 0)])
tail.CreateFaceVertexCountsAttr([3])
tail.CreateFaceVertexIndicesAttr([0, 1, 2])
tail.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
tailBinding = UsdSkel.BindingAPI.Apply(tail.GetPrim())
tailBinding.CreateJointIndicesPrimvar(False, 5).Set([3, 0, 1, 2, 3, 3, 2, 1, 0, 3, 0, 1, 2, 3, 3])
tailBinding.CreateJointWeightsPrimvar(False, 5).Set([0.6, 0.1, 0.1, 0.1, 0.1, 0.5, 0.2, 0.1, 0.1, 0.1, 0.2, 0.2, 0.2, 0.2, 0.2])

# Joint indices that count the joints `skel:joints` names, in its order.
arm = UsdGeom.Mesh.Define(skinning, "/World/Offset/Character/Arm")
arm.CreatePointsAttr([(0, 1, 1), (1, 1, 1), (0, 2, 1)])
arm.CreateFaceVertexCountsAttr([3])
arm.CreateFaceVertexIndicesAttr([0, 1, 2])
arm.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
armBinding = UsdSkel.BindingAPI.Apply(arm.GetPrim())
armBinding.CreateJointsAttr(["hip/knee/ankle", "hip"])
armBinding.CreateJointIndicesPrimvar(False, 2).Set([0, 1, 1, 0, 0, 0])
armBinding.CreateJointWeightsPrimvar(False, 2).Set([0.5, 0.5, 0.75, 0.25, 1, 0])

# Blend shapes: one over some points with an in-between at half weight, one over all points. The mesh lists them
# in another order than the animation, which weights them past 1 at the end.
face = UsdGeom.Mesh.Define(skinning, "/World/Offset/Character/Face")
face.CreatePointsAttr([(-1, 3, 0), (1, 3, 0), (1, 4, 0), (-1, 4, 0)])
face.CreateFaceVertexCountsAttr([4])
face.CreateFaceVertexIndicesAttr([0, 1, 2, 3])
face.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
faceBinding = UsdSkel.BindingAPI.Apply(face.GetPrim())
faceBinding.CreateJointIndicesPrimvar(True, 1).Set([0])
faceBinding.CreateJointWeightsPrimvar(True, 1).Set([1])
smile = UsdSkel.BlendShape.Define(skinning, "/World/Offset/Character/Face/Smile")
smile.CreateOffsetsAttr([(0, 0.5, 0), (0, 0.5, 0)])
smile.CreatePointIndicesAttr([0, 1])
smile.CreateInbetween("Half").SetOffsets([(0, 0.4, 0.1), (0, 0.1, 0.2)])
smile.GetInbetween("Half").SetWeight(0.5)
blink = UsdSkel.BlendShape.Define(skinning, "/World/Offset/Character/Face/Blink")
blink.CreateOffsetsAttr([(0, 0, 1), (0, 0, 1), (0.25, 0, 0), (-0.25, 0, 0)])
faceBinding.CreateBlendShapesAttr(["Smile", "Blink"])
faceBinding.CreateBlendShapeTargetsRel().SetTargets([smile.GetPath(), blink.GetPath()])
walk.CreateBlendShapesAttr(["Blink", "Smile"])
blendWeights = walk.CreateBlendShapeWeightsAttr()
blendWeights.Set(Vt.FloatArray([0, 0]), 0)
blendWeights.Set(Vt.FloatArray([1, 0.25]), 12)
blendWeights.Set(Vt.FloatArray([0.5, 1.5]), 24)
skinning.GetRootLayer().Save()

# MARK: Reference


def rows(matrix):
    return [float(matrix[r][c]) for r in range(4) for c in range(4)]


def record(stage_, times):
    cache = UsdSkel.Cache()
    result = {"times": times, "transforms": {}, "points": {}}
    for prim in stage_.Traverse():
        if prim.IsA(UsdSkel.Root):
            cache.Populate(UsdSkel.Root(prim), Usd.TraverseInstanceProxies())
    for prim in stage_.Traverse():
        if not prim.IsA(UsdGeom.Xformable):
            continue
        path = str(prim.GetPath())
        xformable = UsdGeom.Xformable(prim)
        result["transforms"][path] = {str(t): rows(xformable.ComputeLocalToWorldTransform(t)) for t in times}
        if not prim.IsA(UsdGeom.Mesh):
            continue
        mesh = UsdGeom.Mesh(prim)
        frames = {}
        skel_root = UsdSkel.Root.Find(prim)
        query = cache.GetSkinningQuery(prim) if skel_root else None
        for t in times:
            points = mesh.GetPointsAttr().Get(t)
            if query and query.HasJointInfluences():
                skeleton = UsdSkel.BindingAPI(prim).GetInheritedSkeleton()
                skel_query = cache.GetSkelQuery(skeleton)
                xforms = skel_query.ComputeSkinningTransforms(t)
                skinned = Vt.Vec3fArray(points)
                if query.HasBlendShapes():
                    # Blend shapes move the rest points before skinning.
                    weights = query.GetBlendShapeMapper().Remap(skel_query.GetAnimQuery().ComputeBlendShapeWeights(t))
                    shapes = UsdSkel.BlendShapeQuery(UsdSkel.BindingAPI(prim))
                    sub_weights, shape_indices, sub_indices = shapes.ComputeSubShapeWeights(weights)
                    assert shapes.ComputeDeformedPoints(sub_weights, shape_indices, sub_indices,
                                                        shapes.ComputeBlendShapePointIndices(),
                                                        shapes.ComputeSubShapePointOffsets(), skinned)
                assert query.ComputeSkinnedPoints(xforms, skinned, t)
                world = UsdGeom.Xformable(skeleton.GetPrim()).ComputeLocalToWorldTransform(t)
            else:
                skinned = points
                world = xformable.ComputeLocalToWorldTransform(t)
            frames[str(t)] = [[float(v) for v in world.Transform(Gf.Vec3d(p))] for p in skinned]
        result["points"][path] = frames
    return result


reference = {
    "animation.usda": record(Usd.Stage.Open(str(here / "animation.usda")), [0.0, 6.0, 12.0, 24.0, 30.5, 48.0, 60.0]),
    "skinning.usda": record(Usd.Stage.Open(str(here / "skinning.usda")), [0.0, 6.0, 12.0, 18.0, 24.0, 30.0]),
}
(here / "animation-reference.json").write_text(json.dumps(reference, indent=1, sort_keys=True) + "\n")
print("wrote animation.usda, skinning.usda and animation-reference.json")
