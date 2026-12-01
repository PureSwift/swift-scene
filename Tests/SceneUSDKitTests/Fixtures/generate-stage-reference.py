"""Record how OpenUSD composes stages, for SceneUSDKit's `StageReadingTests`.

Run with OpenUSD 26.11's Python API (`pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt`) from the
repository root:

    python3 Tests/SceneUSDKitTests/Fixtures/generate-stage-reference.py

For each file listed below (by path from the repository root), opened as a stage with payloads loaded and unloaded,
writes to `stage-reference.json` the stage's settings, every prim `TraverseAll` visits with its specifier, type name,
flags, children, authored metadata, transform operations and local transforms, and authored properties (each attribute's type, variability, sample times and values at its sample
times, between them and beyond them; each relationship's targets), and the prims `Traverse` visits. Values are in
the canonical text `generate-sdf-reference.py`'s `canon` gives.
"""
from pathlib import Path
import json

from pxr import Sdf, Usd, UsdGeom

root = Path(__file__).resolve().parents[3]

# `canon` and `number`, from the layer reference's script.
_sdf = Path(__file__).with_name("generate-sdf-reference.py")
_source = _sdf.read_text()
_shared = {"__file__": str(_sdf)}
exec(compile(_source[:_source.index("reference = {path")], str(_sdf), "exec"), _shared)
canon, number = _shared["canon"], _shared["number"]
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


def probe_times(samples):
    """The sample times, the midpoints between them, and a time before and after them."""
    if not samples:
        return []
    times = set(samples) | {samples[0] - 1, samples[-1] + 1}
    times |= {(a + b) / 2 for a, b in zip(samples, samples[1:])}
    return sorted(times)


def metadata(obj):
    """An object's authored metadata, composed."""
    return {key: canon(value) for key, value in obj.GetAllAuthoredMetadata().items()}


def properties(prop):
    result = {"name": prop.GetName(), "custom": prop.IsCustom(), "metadata": metadata(prop)}
    if isinstance(prop, Usd.Attribute):
        samples = prop.GetTimeSamples()
        result.update({
            "kind": "attribute",
            "typeName": str(prop.GetTypeName()),
            "variability": "uniform" if prop.GetVariability() == Sdf.VariabilityUniform else "varying",
            "default": canon(prop.Get()),
            "samples": [number(t) for t in samples],
            "values": {number(t): canon(prop.Get(t)) for t in probe_times(samples)},
            "connections": [str(path) for path in prop.GetConnections()],
        })
    else:
        result.update({"kind": "relationship", "targets": [str(path) for path in prop.GetTargets()]})
    return result


def transform(prim):
    """A prim's transform operations and its local transform at the default time and around their samples; None
    when it authors no `xformOpOrder`."""
    xformable = UsdGeom.Xformable(prim)
    if not xformable or not xformable.GetXformOpOrderAttr().HasAuthoredValue():
        return None
    ops = xformable.GetOrderedXformOps()
    times = sorted({t for op in ops for t in op.GetTimeSamples()})
    result = {"ops": [op.GetOpName() for op in ops], "resets": xformable.GetResetXformStack(),
              "values": {"default": canon(xformable.GetLocalTransformation(Usd.TimeCode.Default()))}}
    for t in probe_times(times):
        result["values"][number(t)] = canon(xformable.GetLocalTransformation(Usd.TimeCode(t)))
    return result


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
            "properties": [properties(p) for p in prim.GetAuthoredProperties()],
            "metadata": metadata(prim),
            "transform": transform(prim),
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
