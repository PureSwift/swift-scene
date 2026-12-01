"""Record how OpenUSD authors on stages, for SceneUSDKit's `StageAuthoringTests`.

Run with OpenUSD 26.11's Python API (`pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt`) from the
repository root:

    python3 Tests/SceneUSDKitTests/Fixtures/generate-authoring-reference.py

Each scenario in `authoring/scenarios.json` opens a stage on a new root layer whose sublayer is `stage/weak.usda`,
performs its operations through `Usd`, and records each operation's result and the root layer's specs and fields
afterwards (as `generate-sdf-reference.py` records a layer, without the root's `subLayers`) to
`authoring-reference.json`. Values are USDA literals of the operation's type.
"""
from pathlib import Path
import json

from pxr import Sdf, Tf, Usd

here = Path(__file__).parent
_sdf = here / "generate-sdf-reference.py"
_source = _sdf.read_text()
_shared = {"__file__": str(_sdf)}
exec(compile(_source[:_source.index("reference = {path")], str(_sdf), "exec"), _shared)
record_layer = _shared["record_layer"]

WEAK = here / "stage" / "weak.usda"


def literal(type_name, text):
    """A value of a USD type from its USDA literal, as OpenUSD reads it."""
    layer = Sdf.Layer.CreateAnonymous(".usda")
    layer.ImportFromString('#usda 1.0\ndef "X"\n{\n    %s v = %s\n}\n' % (type_name, text))
    return layer.GetAttributeAtPath("/X.v").default


def perform(stage, op):
    kind = op["op"]
    path = Sdf.Path(op["path"])
    if kind == "definePrim":
        return stage.DefinePrim(path, op["type"]).IsValid()
    if kind == "overridePrim":
        return stage.OverridePrim(path).IsValid()
    if kind == "removePrim":
        return stage.RemovePrim(path)
    if kind == "makeAttribute":
        prim = stage.GetPrimAtPath(path)
        if not prim:
            return False
        variability = Sdf.VariabilityUniform if op["variability"] == "uniform" else Sdf.VariabilityVarying
        return prim.CreateAttribute(op["name"], Sdf.ValueTypeNames.Find(op["type"]), op["custom"], variability).IsValid()
    if kind == "makeRelationship":
        prim = stage.GetPrimAtPath(path)
        return bool(prim) and prim.CreateRelationship(op["name"], op["custom"]).IsValid()
    if kind == "setValue":
        attribute = stage.GetAttributeAtPath(path)
        if not attribute or str(attribute.GetTypeName()) != op["type"]:
            return False
        time = op.get("time")
        return attribute.Set(literal(op["type"], op["value"]), Usd.TimeCode.Default() if time is None else time)
    if kind == "clear":
        return stage.GetAttributeAtPath(path).Clear()
    if kind == "setTargets":
        return stage.GetRelationshipAtPath(path).SetTargets([Sdf.Path(p) for p in op["targets"]])
    if kind == "setConnections":
        return stage.GetAttributeAtPath(path).SetConnections([Sdf.Path(p) for p in op["targets"]])
    prim = stage.GetPrimAtPath(path)
    if kind == "setMetadata":
        return prim.SetMetadata(op["key"], literal(op["type"], op["value"]))
    if kind == "clearMetadata":
        return prim.ClearMetadata(op["key"])
    if kind == "setDocumentation":
        return prim.SetDocumentation(op["value"])
    if kind == "setHidden":
        return prim.SetHidden(op["value"])
    if kind == "setCustomDataByKey":
        prim.SetCustomDataByKey(op["key"], literal(op["type"], op["value"]))
        return True
    raise ValueError(kind)


reference = {}
for scenario in json.loads((here / "authoring" / "scenarios.json").read_text()):
    root = Sdf.Layer.CreateAnonymous("root.usda")
    root.subLayerPaths.append(str(WEAK))
    stage = Usd.Stage.Open(root)
    results = []
    for op in scenario["ops"]:
        # An operation OpenUSD refuses (defining a prim under an inactive one, say) reports an error: a false result.
        try:
            results.append(bool(perform(stage, op)))
        except Tf.ErrorException:
            results.append(False)
    specs = record_layer(root)
    for spec in specs:
        if spec["path"] == "/":
            spec["fields"].pop("subLayers", None)
            spec["fields"].pop("subLayerOffsets", None)
    reference[scenario["name"]] = {"results": results, "specs": specs}
(here / "authoring-reference.json").write_text(json.dumps(reference, indent=1, sort_keys=True) + "\n")
print(f"wrote authoring-reference.json: {len(reference)} scenarios")
