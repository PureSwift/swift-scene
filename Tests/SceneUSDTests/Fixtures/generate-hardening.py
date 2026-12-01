"""Author the real-world USD fixture with OpenUSD and record what OpenUSD draws from it, for `USDHardeningTests`.

Run with OpenUSD 26.11's Python API (`pip install usd-core`):

    python3 generate-hardening.py

Writes `hardening/` (a root layer over a sublayer) and `hardening-reference.json`, in the format and by the rules of
`generate-usd-wg-reference.py`. The stage has what files from other tools hold and the sample assets showed:
purposes; material bindings for the preview purpose, through collections (whose includes a stronger layer edits
with `prepend` and `delete`), stronger than descendants, and on face subsets; a material wrapped in a node graph
whose input a material interface feeds; implicit surfaces along each axis; and a point instancer with
half-precision orientations, scales and hidden instances.
"""
from pathlib import Path
import importlib.util
import shutil

from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, Vt

here = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("reference", here / "generate-usd-wg-reference.py")
reference = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reference)

folder = here / "hardening"
shutil.rmtree(folder, ignore_errors=True)
folder.mkdir()

# The sublayer: collections and the base material bindings, which the root layer edits.
base = Usd.Stage.CreateNew(str(folder / "base.usda"))
world = UsdGeom.Xform.Define(base, "/World")
looks = UsdGeom.Scope.Define(base, "/World/Looks")


def preview(stage, path, color, wrap=False):
    material = UsdShade.Material.Define(stage, path)
    if wrap:
        # The surface is a node graph's output, and the shader's color the material's input.
        graph = UsdShade.NodeGraph.Define(stage, f"{path}/Graph")
        shader = UsdShade.Shader.Define(stage, f"{path}/Graph/Surface")
        shader.CreateIdAttr("UsdPreviewSurface")
        interface = material.CreateInput("tint", Sdf.ValueTypeNames.Color3f)
        interface.Set(Gf.Vec3f(*color))
        shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(interface)
        output = graph.CreateOutput("surface", Sdf.ValueTypeNames.Token)
        output.ConnectToSource(shader.ConnectableAPI(), "surface")
        material.CreateSurfaceOutput().ConnectToSource(output)
    else:
        shader = UsdShade.Shader.Define(stage, f"{path}/Surface")
        shader.CreateIdAttr("UsdPreviewSurface")
        shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*color))
        material.CreateSurfaceOutput().ConnectToSource(shader.ConnectableAPI(), "surface")
    return material


red = preview(base, "/World/Looks/Red", (1, 0, 0))
green = preview(base, "/World/Looks/Green", (0, 1, 0), wrap=True)
blue = preview(base, "/World/Looks/Blue", (0, 0, 1))
gold = preview(base, "/World/Looks/Gold", (1, 0.8, 0))
# A material only a MaterialX renderer draws: the default material here.
other = UsdShade.Material.Define(base, "/World/Looks/Other")
mtlx = UsdShade.Shader.Define(base, "/World/Looks/Other/Surface")
mtlx.CreateIdAttr("ND_standard_surface_surfaceshader")
other.CreateSurfaceOutput("mtlx").ConnectToSource(mtlx.ConnectableAPI(), "out")


def quad(stage, path, x, y=0.0, z=0.0, faces=1):
    mesh = UsdGeom.Mesh.Define(stage, path)
    points, counts, indices = [], [], []
    for f in range(faces):
        start = len(points)
        points += [(x + f, y, z), (x + f + 1, y, z), (x + f + 1, y + 1, z), (x + f, y + 1, z)]
        counts.append(4)
        indices += [start, start + 1, start + 2, start + 3]
    mesh.CreatePointsAttr(points)
    mesh.CreateFaceVertexCountsAttr(counts)
    mesh.CreateFaceVertexIndicesAttr(indices)
    mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
    return mesh


# Bindings: a collection on /World/Props binds red to what it includes; one prop has its own blue binding.
props = UsdGeom.Xform.Define(base, "/World/Props")
for index, name in enumerate(["A", "B", "C", "D"]):
    quad(base, f"/World/Props/{name}", index * 2)
collection = Usd.CollectionAPI.Apply(props.GetPrim(), "reds")
collection.CreateIncludesRel().SetTargets(["/World/Props/A", "/World/Props/B"])
UsdShade.MaterialBindingAPI.Apply(props.GetPrim()).Bind(collection, red, "reds")
UsdShade.MaterialBindingAPI.Apply(base.GetPrimAtPath("/World/Props/C")).Bind(blue)
base.GetRootLayer().Save()

# The root layer.
stage = Usd.Stage.CreateNew(str(folder / "root.usda"))
stage.GetRootLayer().subLayerPaths.append("base.usda")
UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
UsdGeom.SetStageMetersPerUnit(stage, 1)
stage.SetDefaultPrim(stage.GetPrimAtPath("/World"))
layer = stage.GetRootLayer()

# The root edits the collection's includes: it drops B and adds C, whose own binding still wins, being nearer.
includes = layer.GetPrimAtPath("/World/Props") or Sdf.CreatePrimInLayer(layer, "/World/Props")
rel = Sdf.RelationshipSpec(includes, "collection:reds:includes", custom=False)
rel.targetPathList.prependedItems = ["/World/Props/C"]
rel.targetPathList.deletedItems = ["/World/Props/B"]

# A preview binding beats the all-purpose one; a full one doesn't count.
quad(stage, "/World/Purpose/Preview", 0, 2)
api = UsdShade.MaterialBindingAPI.Apply(stage.GetPrimAtPath("/World/Purpose/Preview"))
api.Bind(red)
api.Bind(green, materialPurpose=UsdShade.Tokens.preview)
quad(stage, "/World/Purpose/Full", 2, 2)
api = UsdShade.MaterialBindingAPI.Apply(stage.GetPrimAtPath("/World/Purpose/Full"))
api.Bind(red)
api.Bind(blue, materialPurpose=UsdShade.Tokens.full)
quad(stage, "/World/Purpose/MaterialX", 4, 2)
UsdShade.MaterialBindingAPI.Apply(stage.GetPrimAtPath("/World/Purpose/MaterialX")).Bind(other)

# Stronger than descendants: the group's gold wins over the child's own blue.
group = UsdGeom.Xform.Define(stage, "/World/Strong")
UsdShade.MaterialBindingAPI.Apply(group.GetPrim()).Bind(gold, UsdShade.Tokens.strongerThanDescendants)
quad(stage, "/World/Strong/Child", 0, 4)
UsdShade.MaterialBindingAPI.Apply(stage.GetPrimAtPath("/World/Strong/Child")).Bind(blue)

# Face subsets: two of four faces red and green, the rest the mesh's blue.
subsets = quad(stage, "/World/Subsets", 0, 6, faces=4)
UsdShade.MaterialBindingAPI.Apply(subsets.GetPrim()).Bind(blue)
for name, faces, material in [("Left", [0], red), ("Right", [2], green)]:
    subset = UsdShade.MaterialBindingAPI(subsets.GetPrim()).CreateMaterialBindSubset(name, Vt.IntArray(faces))
    UsdShade.MaterialBindingAPI.Apply(subset.GetPrim()).Bind(material)

# Purposes: proxy and default are drawn, render and guide aren't.
for index, purpose in enumerate(["default", "render", "proxy", "guide"]):
    mesh = quad(stage, f"/World/Purposes/{purpose.capitalize()}", index * 2, 8)
    mesh.CreatePurposeAttr(purpose)
hidden = quad(stage, "/World/Purposes/Invisible", 8, 8)
hidden.CreateVisibilityAttr(UsdGeom.Tokens.invisible)

# Implicit surfaces.
shapes = UsdGeom.Xform.Define(stage, "/World/Shapes")
shapes.AddTranslateOp().Set(Gf.Vec3d(0, 12, 0))
UsdGeom.Cube.Define(stage, "/World/Shapes/Cube").CreateSizeAttr(3)
sphere = UsdGeom.Sphere.Define(stage, "/World/Shapes/Sphere")
sphere.CreateRadiusAttr(0.5)
sphere.AddTranslateOp().Set(Gf.Vec3d(4, 0, 0))
for index, (kind, axis) in enumerate([("Cylinder", "X"), ("Cone", "Y"), ("Capsule", "Z"), ("Cylinder_1", "Y"),
                                      ("Plane", "X"), ("Plane", "Y")]):
    prim = stage.DefinePrim(f"/World/Shapes/{kind}{axis}", kind)
    prim.GetAttribute("axis").Set(axis)
    UsdGeom.Xformable(prim).AddTranslateOp().Set(Gf.Vec3d(8 + index * 4, 0, 0))
    if kind == "Cylinder_1":
        prim.GetAttribute("radiusTop").Set(0.25)
        prim.GetAttribute("height").Set(3.0)
    if kind == "Plane":
        prim.GetAttribute("width").Set(3.0)
        prim.GetAttribute("length").Set(1.0)
    if kind == "Capsule":
        prim.GetAttribute("height").Set(2.0)

# A point instancer: its prototype has its own transform, orientations are halves (not quite unit length), one
# instance is hidden by id.
instancer = UsdGeom.PointInstancer.Define(stage, "/World/Instancer")
instancer.AddTranslateOp().Set(Gf.Vec3d(0, 16, 0))
prototype = UsdGeom.Xform.Define(stage, "/World/Instancer/Prototypes/Marker")
prototype.AddTranslateOp().Set(Gf.Vec3d(0, 0.5, 0))
quad(stage, "/World/Instancer/Prototypes/Marker/Plate", 0)
UsdGeom.Cube.Define(stage, "/World/Instancer/Prototypes/Block").CreateSizeAttr(0.5)
instancer.CreatePrototypesRel().SetTargets(["/World/Instancer/Prototypes/Marker", "/World/Instancer/Prototypes/Block"])
instancer.CreateProtoIndicesAttr([0, 1, 0, 1])
instancer.CreatePositionsAttr([(0, 0, 0), (2, 0, 0), (4, 0, 0), (6, 0, 0)])
instancer.CreateOrientationsAttr(Vt.QuathArray([Gf.Quath(1, 0, 0, 0), Gf.Quath(-0.347656, 0, 0.9375, 0),
                                                Gf.Quath(0.707, 0.707, 0, 0), Gf.Quath(0.5, 0.5, 0.5, 0.5)]))
instancer.CreateScalesAttr([(1, 1, 1), (2, 2, 2), (1, 0.5, 1), (1, 1, 1)])
instancer.CreateIdsAttr([10, 11, 12, 13])
instancer.CreateInvisibleIdsAttr([12])
stage.GetRootLayer().Save()

result = reference.record(folder / "root.usda")
assert result["opens"], "OpenUSD can't open the fixture"
reference.write(here / "hardening-reference.json", {}, {"hardening/root.usda": result})
print(f"wrote hardening/ and hardening-reference.json: {len(result['gprims'])} gprims")
