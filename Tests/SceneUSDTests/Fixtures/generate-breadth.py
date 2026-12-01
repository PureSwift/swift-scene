"""Author the lights, display-color and subdivision fixture with OpenUSD and record what OpenUSD resolves from it.

Run with OpenUSD 26.11's Python API (`pip install usd-core`):

    python3 generate-breadth.py

Writes `breadth.usda` and `breadth-reference.json`:
- for each light, every UsdLux input OpenUSD resolves, schema fallbacks included;
- for each mesh, its display color and opacity as OpenUSD finds them (through primvar inheritance), flattened,
  with their interpolation and each point's position, and its subdivision scheme.
"""
from pathlib import Path
import json

from pxr import Gf, Sdf, Usd, UsdGeom, UsdLux, Vt

here = Path(__file__).parent
path = here / "breadth.usda"
if path.exists():
    path.unlink()
stage = Usd.Stage.CreateNew(str(path))
UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
UsdGeom.SetStageMetersPerUnit(stage, 1)
world = UsdGeom.Xform.Define(stage, "/World")
stage.SetDefaultPrim(world.GetPrim())

# Lights: authored inputs over schema fallbacks.
sun = UsdLux.DistantLight.Define(stage, "/World/Sun")
sun.CreateAngleAttr(2.0)
sun.CreateIntensityAttr(3.0)
sun.CreateShadowEnableAttr(True) if hasattr(sun, "CreateShadowEnableAttr") else UsdLux.ShadowAPI.Apply(sun.GetPrim()).CreateShadowEnableAttr(True)

spot = UsdLux.SphereLight.Define(stage, "/World/Spot")
spot.CreateRadiusAttr(0.25)
spot.CreateColorAttr(Gf.Vec3f(1, 0.5, 0.25))
spot.CreateEnableColorTemperatureAttr(True)
spot.CreateColorTemperatureAttr(3000)
spot.CreateExposureAttr(1)
shaping = UsdLux.ShapingAPI.Apply(spot.GetPrim())
shaping.CreateShapingConeAngleAttr(30)
shaping.CreateShapingConeSoftnessAttr(0.5)
UsdLux.ShadowAPI.Apply(spot.GetPrim()).CreateShadowEnableAttr(False)
UsdGeom.Xformable(spot).AddTranslateOp().Set(Gf.Vec3d(0, 3, 0))

bulb = UsdLux.SphereLight.Define(stage, "/World/Bulb")
bulb.CreateTreatAsPointAttr(True)
bulb.CreateIntensityAttr(20)

panel = UsdLux.RectLight.Define(stage, "/World/Panel")
panel.CreateWidthAttr(2)
panel.CreateHeightAttr(0.5)
panel.CreateIntensityAttr(4)

disk = UsdLux.DiskLight.Define(stage, "/World/Disk")
disk.CreateRadiusAttr(0.3)
disk.CreateNormalizeAttr(True)
disk.CreateIntensityAttr(6)

tube = UsdLux.CylinderLight.Define(stage, "/World/Tube")
tube.CreateLengthAttr(3)
tube.CreateRadiusAttr(0.1)

sky = UsdLux.DomeLight.Define(stage, "/World/Sky")
sky.CreateIntensityAttr(0.5)
sky.CreateColorAttr(Gf.Vec3f(0.5, 0.7, 1))

# Meshes: a Catmull-Clark cube with per-point colors, constant opacity and authored normals it ignores.
cube = UsdGeom.Mesh.Define(stage, "/World/Cube")
cube.CreatePointsAttr([(-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1), (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)])
cube.CreateFaceVertexCountsAttr([4] * 6)
cube.CreateFaceVertexIndicesAttr([0, 3, 2, 1, 4, 5, 6, 7, 0, 1, 5, 4, 1, 2, 6, 5, 2, 3, 7, 6, 3, 0, 4, 7])
cube.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.catmullClark)
cube.CreateNormalsAttr([(0, 0, 1)] * 8)
cube.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
colors = cube.CreateDisplayColorPrimvar(UsdGeom.Tokens.vertex)
colors.Set([(i / 7, 1 - i / 7, 0.5) for i in range(8)])
cube.CreateDisplayOpacityPrimvar(UsdGeom.Tokens.constant).Set([0.75])
UsdGeom.PrimvarsAPI(cube).CreatePrimvar("foo", Sdf.ValueTypeNames.FloatArray, UsdGeom.Tokens.vertex).Set([1] * 8)

# A group whose constant color its mesh inherits.
group = UsdGeom.Xform.Define(stage, "/World/Group")
UsdGeom.PrimvarsAPI(group).CreatePrimvar("displayColor", Sdf.ValueTypeNames.Color3fArray, UsdGeom.Tokens.constant).Set([(0.2, 0.4, 0.6)])
tile = UsdGeom.Mesh.Define(stage, "/World/Group/Tile")
tile.CreatePointsAttr([(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)])
tile.CreateFaceVertexCountsAttr([4])
tile.CreateFaceVertexIndicesAttr([0, 3, 2, 1])
tile.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
stage.GetRootLayer().Save()

# Reference.
stage = Usd.Stage.Open(str(path))
lights = {}
for prim in stage.Traverse():
    if not prim.HasAPI(UsdLux.LightAPI) and not prim.IsA(UsdLux.BoundableLightBase) and not prim.IsA(UsdLux.NonboundableLightBase):
        continue
    inputs = {}
    for attribute in prim.GetAttributes():
        name = attribute.GetName()
        if not (name.startswith("inputs:") or name in ("treatAsPoint", "treatAsLine")):
            continue
        value = attribute.Get()
        if value is None:
            continue
        if isinstance(value, (bool, int, float)):
            inputs[name] = [float(value)]
        elif isinstance(value, str):
            continue
        else:
            try:
                inputs[name] = [float(v) for v in value]
            except TypeError:
                continue
    lights[str(prim.GetPath())] = {"type": str(prim.GetTypeName()), "inputs": inputs}

meshes = {}
for prim in stage.Traverse():
    if not prim.IsA(UsdGeom.Mesh):
        continue
    mesh = UsdGeom.Mesh(prim)
    api = UsdGeom.PrimvarsAPI(prim)
    entry = {"subdivisionScheme": str(mesh.GetSubdivisionSchemeAttr().Get()),
             "points": [[float(c) for c in p] for p in mesh.GetPointsAttr().Get()]}
    for name in ("displayColor", "displayOpacity"):
        primvar = api.FindPrimvarWithInheritance(name)
        if primvar and primvar.HasValue():
            values = primvar.ComputeFlattened()
            entry[name] = {"interpolation": str(primvar.GetInterpolation()),
                           "values": [[float(c) for c in v] if hasattr(v, "__len__") else [float(v)] for v in values]}
    meshes[str(prim.GetPath())] = entry

(here / "breadth-reference.json").write_text(json.dumps({"lights": lights, "meshes": meshes}, indent=1, sort_keys=True) + "\n")
print("wrote breadth.usda and breadth-reference.json")
