"""Record how OpenUSD authors on stages, for SceneUSDKit's `StageAuthoringTests`.

Run with OpenUSD 26.11's Python API (`pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt`) from the
repository root:

    python3 Tests/SceneUSDKitTests/Fixtures/generate-authoring-reference.py

Each scenario in `authoring/scenarios.json` opens a stage on a new root layer whose sublayer is `stage/weak.usda`,
performs its operations through `Usd` (or, for `layer…` operations, through the root layer's `Sdf` API), and records each operation's result, the `ObjectsChanged` notices it
sends (resynced and changed-info-only paths), the root layer's specs and fields
afterwards (as `generate-sdf-reference.py` records a layer, without the root's `subLayers`) to
`authoring-reference.json`. Values are USDA literals of the operation's type; an operation that reads gives JSON text.
"""
from pathlib import Path
import json

from pxr import Sdf, Tf, Usd, UsdGeom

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


POSITIONS = {"frontOfPrependList": Usd.ListPositionFrontOfPrependList, "backOfPrependList": Usd.ListPositionBackOfPrependList,
             "frontOfAppendList": Usd.ListPositionFrontOfAppendList, "backOfAppendList": Usd.ListPositionBackOfAppendList}


def arc(item, kind=Sdf.Reference):
    offset = Sdf.LayerOffset(*item["offset"]) if "offset" in item else Sdf.LayerOffset()
    return kind(item.get("asset", ""), Sdf.Path(item["prim"]) if "prim" in item else Sdf.Path(), offset)


def perform(stage, op):
    kind = op["op"]
    path = Sdf.Path(op["path"])
    prim = stage.GetPrimAtPath(path)
    position = POSITIONS.get(op.get("position"))
    for name, getter, item_type in [("Reference", "GetReferences", Sdf.Reference), ("Payload", "GetPayloads", Sdf.Payload)]:
        if kind == "add" + name:
            return getattr(getattr(prim, getter)(), "Add" + name)(arc(op, item_type), position)
        if kind == "remove" + name:
            return getattr(getattr(prim, getter)(), "Remove" + name)(arc(op, item_type))
        if kind == "clear" + name + "s":
            return getattr(getattr(prim, getter)(), "Clear" + name + "s")()
        if kind == "set" + name + "s":
            return getattr(getattr(prim, getter)(), "Set" + name + "s")([arc(item, item_type) for item in op["items"]])
    for name, getter in [("Inherit", "GetInherits"), ("Specialize", "GetSpecializes")]:
        collection = getattr(prim, getter)() if prim else None
        if kind == "add" + name:
            return getattr(collection, "Add" + name)(Sdf.Path(op["target"]), position)
        if kind == "remove" + name:
            return getattr(collection, "Remove" + name)(Sdf.Path(op["target"]))
        if kind == "clear" + name + "s":
            return getattr(collection, "Clear" + name + "s")()
        if kind == "set" + name + "s":
            return getattr(collection, "Set" + name + "s")([Sdf.Path(t) for t in op["targets"]])
    if kind == "readArcs":
        return json.dumps({"inherits": [str(p) for p in prim.GetInherits().GetAllDirectInherits()],
                           "references": prim.HasAuthoredReferences(), "payloads": prim.HasAuthoredPayloads(),
                           "inheritsAuthored": prim.HasAuthoredInherits(), "specializes": prim.HasAuthoredSpecializes()},
                          sort_keys=True)
    if kind == "applyAPI":
        return prim.ApplyAPI(op["schema"], op["instance"]) if "instance" in op else prim.ApplyAPI(op["schema"])
    if kind == "removeAPI":
        return prim.RemoveAPI(op["schema"], op["instance"]) if "instance" in op else prim.RemoveAPI(op["schema"])
    if kind == "readSchemas":
        return json.dumps({"applied": list(prim.GetAppliedSchemas()), "binding": prim.HasAPI("MaterialBindingAPI"),
                           "collection": prim.HasAPI("CollectionAPI", "parts"), "isXform": prim.IsA("Xform")}, sort_keys=True)
    if kind == "setUpAxis":
        return UsdGeom.SetStageUpAxis(stage, op["value"])
    if kind == "setMetersPerUnit":
        return UsdGeom.SetStageMetersPerUnit(stage, op["number"])
    if kind == "muteWeak":
        stage.MuteLayer(str(WEAK))
        return True
    if kind == "unmuteWeak":
        stage.UnmuteLayer(str(WEAK))
        return True
    if kind == "readStage":
        return json.dumps({"metersPerUnit": UsdGeom.GetStageMetersPerUnit(stage), "muted": stage.IsLayerMuted(str(WEAK)),
                           "prims": [str(p.GetPath()) for p in stage.TraverseAll()], "upAxis": UsdGeom.GetStageUpAxis(stage)},
                          sort_keys=True)
    if kind == "addTransformOp":
        name = op["kind"][0].upper() + op["kind"][1:]
        return UsdGeom.Xformable(prim).AddXformOp(getattr(UsdGeom.XformOp, "Type" + name)).IsDefined()
    if kind == "clearTransformOps":
        return UsdGeom.Xformable(prim).ClearXformOpOrder()
    if kind == "readTransform":
        xformable = UsdGeom.Xformable(prim)
        # Rounded, as rotation matrices differ from OpenUSD's in their last bits.
        matrix = xformable.GetLocalTransformation()
        return json.dumps({"ops": [o.GetOpName() for o in xformable.GetOrderedXformOps()],
                           "transform": [round(matrix[r][c], 6) + 0.0 for r in range(4) for c in range(4)]}, sort_keys=True)
    if kind == "addVariantSet":
        return prim.GetVariantSets().AddVariantSet(op["set"]).IsValid()
    variant_set = prim.GetVariantSet(op["set"]) if "set" in op and prim else None
    if kind == "addVariant":
        return variant_set.AddVariant(op["variant"])
    if kind == "setSelection":
        return variant_set.SetVariantSelection(op["variant"])
    if kind == "clearSelection":
        return variant_set.ClearVariantSelection()
    if kind == "blockSelection":
        return variant_set.BlockVariantSelection()
    if kind == "readVariants":
        sets = prim.GetVariantSets()
        return json.dumps({"names": sets.GetNames(), "selections": sets.GetAllVariantSelections(),
                           "variants": variant_set.GetVariantNames(), "selection": variant_set.GetVariantSelection(),
                           "valid": variant_set.IsValid()}, sort_keys=True)
    if kind == "inVariant":
        with variant_set.GetVariantEditContext():
            return all(perform(stage, inner) for inner in op["ops"])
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
    if kind == "setMetadata":
        return prim.SetMetadata(op["key"], literal(op["type"], op["value"]))
    if kind == "clearMetadata":
        return prim.ClearMetadata(op["key"])
    if kind == "setDocumentation":
        return prim.SetDocumentation(op["value"])
    if kind == "setHidden":
        return prim.SetHidden(op["value"])
    # Edits made through the root layer itself, not the stage.
    layer = stage.GetRootLayer()
    if kind == "layerDefinePrim":
        parent = layer.GetPrimAtPath(path.GetParentPath()) if path.GetParentPath() != Sdf.Path.absoluteRootPath else layer.pseudoRoot
        specifier = {"over": Sdf.SpecifierOver, "class": Sdf.SpecifierClass}.get(op.get("specifier"), Sdf.SpecifierDef)
        return Sdf.PrimSpec(parent, path.name, specifier, op.get("type", "")) is not None
    if kind == "layerRemovePrim":
        parent = layer.GetPrimAtPath(path.GetParentPath()) if path.GetParentPath() != Sdf.Path.absoluteRootPath else layer.pseudoRoot
        del parent.nameChildren[path.name]
        return True
    if kind == "layerCreateAttribute":
        owner = layer.GetPrimAtPath(path.GetPrimPath())
        return Sdf.AttributeSpec(owner, path.name, Sdf.ValueTypeNames.Find(op["type"])) is not None
    if kind == "layerSetField":
        layer.GetObjectAtPath(path).SetInfo(op["key"], literal(op["type"], op["value"]))
        return True
    if kind == "layerClearField":
        layer.GetObjectAtPath(path).ClearInfo(op["key"])
        return True
    if kind == "layerSetTimeSample":
        layer.SetTimeSample(path, op["time"], literal(op["type"], op["value"]))
        return True
    if kind == "setCustomDataByKey":
        prim.SetCustomDataByKey(op["key"], literal(op["type"], op["value"]))
        return True
    raise ValueError(kind)


reference = {}
for scenario in json.loads((here / "authoring" / "scenarios.json").read_text()):
    root = Sdf.Layer.CreateAnonymous("root.usda")
    root.subLayerPaths.append(str(WEAK))
    stage = Usd.Stage.Open(root)
    notices = []
    def listen(notice, sender):
        notices[-1].append({"resynced": sorted(str(p) for p in notice.GetResyncedPaths()),
                            "changed": sorted(str(p) for p in notice.GetChangedInfoOnlyPaths())})
    listener = Tf.Notice.Register(Usd.Notice.ObjectsChanged, listen, stage)
    results = []
    for op in scenario["ops"]:
        notices.append([])
        # An operation OpenUSD refuses (defining a prim under an inactive one, say) reports an error: a false result.
        try:
            result = perform(stage, op)
            results.append(result if isinstance(result, str) else bool(result))
        except Tf.ErrorException:
            results.append(False)
    specs = record_layer(root)
    for spec in specs:
        if spec["path"] == "/":
            spec["fields"].pop("subLayers", None)
            spec["fields"].pop("subLayerOffsets", None)
    listener.Revoke()
    reference[scenario["name"]] = {"results": results, "specs": specs, "notices": notices}
(here / "authoring-reference.json").write_text(json.dumps(reference, indent=1, sort_keys=True) + "\n")
print(f"wrote authoring-reference.json: {len(reference)} scenarios")
