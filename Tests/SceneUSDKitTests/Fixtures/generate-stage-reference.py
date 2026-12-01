"""Record how OpenUSD composes stages, for SceneUSDKit's `StageReadingTests`.

Run with OpenUSD 26.11's Python API (`pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt`) from the
repository root:

    python3 Tests/SceneUSDKitTests/Fixtures/generate-stage-reference.py

For each file listed below (by path from the repository root), opened as a stage with payloads loaded and unloaded,
writes to `stage-reference.json` the stage's settings, every prim `TraverseAll` visits with its specifier, type name,
flags and children, and the prims `Traverse` visits.
"""
from pathlib import Path
import json

from pxr import Usd, UsdGeom

root = Path(__file__).resolve().parents[3]
FILES = [
    "Tests/SceneUSDKitTests/Fixtures/stage/root.usda",
    "Tests/SceneUSDKitTests/Fixtures/sdf/layer.usda",
    "Tests/SceneUSDKitTests/Fixtures/sdf/package.usdz",
    "Tests/SceneUSDTests/Fixtures/animation.usda",
    "Tests/SceneUSDTests/Fixtures/breadth.usda",
    "Tests/SceneUSDTests/Fixtures/skinning.usda",
    "Tests/SceneUSDTests/Fixtures/hardening/root.usda",
    "Tests/SceneUSDTests/Fixtures/composition-text/root.usd",
    "Tests/SceneUSDTests/Fixtures/composition-crate/root.usd",
    "Tests/SceneUSDTests/Fixtures/preview-surface.usda",
    "Tests/SceneUSDTests/Fixtures/reference.usdz",
    "Tests/SceneUSDTests/Fixtures/variant-root.usdc",
    "Tests/SceneUSDTests/Fixtures/compose-model.usdc",
]
FLAGS = ["IsDefined", "IsAbstract", "IsActive", "IsLoaded", "IsModel", "IsGroup", "IsComponent", "IsInstance",
         "HasDefiningSpecifier"]


def record(path, load):
    stage = Usd.Stage.Open(str(root / path), load=load)
    specifiers = {"Sdf.SpecifierDef": "def", "Sdf.SpecifierOver": "over", "Sdf.SpecifierClass": "class"}
    prims = []
    for prim in stage.TraverseAll():
        prims.append({
            "path": str(prim.GetPath()),
            "specifier": specifiers[str(prim.GetSpecifier())],
            "typeName": str(prim.GetTypeName()),
            "flags": [name[0].lower() + name[1:] for name in FLAGS if getattr(prim, name)()],
            "children": [child.GetName() for child in prim.GetAllChildren()],
        })
    default = stage.GetDefaultPrim()
    range_ = (stage.GetStartTimeCode(), stage.GetEndTimeCode()) if stage.HasAuthoredTimeCodeRange() else None
    return {
        "defaultPrim": str(default.GetPath()) if default else None,
        "upAxis": str(UsdGeom.GetStageUpAxis(stage)),
        "metersPerUnit": UsdGeom.GetStageMetersPerUnit(stage),
        "hasAuthoredMetersPerUnit": stage.HasAuthoredMetadata("metersPerUnit"),
        "timeCodesPerSecond": stage.GetTimeCodesPerSecond(),
        "timeCodeRange": list(range_) if range_ else None,
        "prims": prims,
        "traverse": [str(prim.GetPath()) for prim in stage.Traverse()],
    }


# Composition errors (a missing reference, say) are expected in some files; OpenUSD reports them and goes on.
reference = {path: {"loaded": record(path, Usd.Stage.LoadAll), "unloaded": record(path, Usd.Stage.LoadNone)} for path in FILES}
(Path(__file__).parent / "stage-reference.json").write_text(json.dumps(reference, indent=1, sort_keys=True) + "\n")
print(f"wrote stage-reference.json: {len(reference)} stages")
