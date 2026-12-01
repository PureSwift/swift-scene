"""Record how OpenUSD reads USDA layers into specs and fields, for SceneUSDKit's `SdfReadingTests`.

Run with OpenUSD 26.11's Python API (`pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt`) from the
repository root:

    python3 Tests/SceneUSDKitTests/Fixtures/generate-sdf-reference.py

For each USDA, Crate or USDZ file listed below, and each Crate file SceneUSDKit wrote from them (by path from the repository root), writes to `sdf-reference.json` every spec
`Sdf.Layer.Traverse` visits, in order, with its spec type and its fields (its info keys, and the lists of its children),
each field's value in the canonical text `canon` gives, which the Swift test reproduces from SceneUSDKit's values.
"""
from pathlib import Path
import json

from pxr import Gf, Sdf, Vt

root = Path(__file__).resolve().parents[3]
FILES = [
    "Tests/SceneUSDKitTests/Fixtures/sdf/layer.usda",
    "Tests/SceneUSDTests/Fixtures/animation.usda",
    "Tests/SceneUSDTests/Fixtures/breadth.usda",
    "Tests/SceneUSDTests/Fixtures/skinning.usda",
    "Tests/SceneUSDTests/Fixtures/hardening/base.usda",
    "Tests/SceneUSDTests/Fixtures/hardening/root.usda",
    "Tests/SceneUSDTests/Fixtures/composition-text/root.usd",
    "Tests/SceneUSDTests/Fixtures/composition-text/asset.usd",
    "Tests/SceneUSDTests/Fixtures/composition-text/anim.usd",
    "Tests/SceneUSDTests/Fixtures/composition-text/clip1.usd",
    "Tests/SceneUSDTests/Fixtures/preview-surface.usda",
    "Tests/SceneUSDTests/Fixtures/time-samples.usda",
    # Crate.
    "Tests/SceneUSDTests/Fixtures/composition-crate/root.usd",
    "Tests/SceneUSDTests/Fixtures/composition-crate/asset.usd",
    "Tests/SceneUSDTests/Fixtures/composition-crate/anim.usd",
    "Tests/SceneUSDTests/Fixtures/composition-crate/clip1.usd",
    "Tests/SceneUSDTests/Fixtures/scalar-values.usdc",
    "Tests/SceneUSDTests/Fixtures/structure-values.usdc",
    "Tests/SceneUSDTests/Fixtures/time-samples.usdc",
    "Tests/SceneUSDTests/Fixtures/variants-values.usdc",
    "Tests/SceneUSDTests/Fixtures/variant-root.usdc",
    "Tests/SceneUSDTests/Fixtures/compose-model.usdc",
    "Tests/SceneUSDTests/Fixtures/compose-over.usdc",
    # USDZ: a package's layer is its first file, USDA in reference.usdz; package.usdz is variants-values.usdc packaged
    # by OpenUSD's UsdUtils.CreateNewUsdzPackage.
    "Tests/SceneUSDTests/Fixtures/reference.usdz",
    "Tests/SceneUSDKitTests/Fixtures/sdf/package.usdz",
]
# The Crate files SceneUSDKit writes from those (`SdfReadingTests.writesCrate`, with SCENE_USDKIT_WRITE_CRATE set), so
# its tests check OpenUSD reads them as SceneUSDKit does.
FILES += sorted(str(p.relative_to(root)) for p in (root / "Tests/SceneUSDKitTests/Fixtures/sdf/crate").glob("*.usdc"))

def spec_kind(layer, path):
    """The spec's type, as USDKit's `USDLayer.SpecType` names it."""
    if path == Sdf.Path.absoluteRootPath:
        return "pseudoRoot"
    spec = layer.GetObjectAtPath(path)
    for kind, name in [(Sdf.VariantSpec, "variant"), (Sdf.VariantSetSpec, "variantSet"), (Sdf.PrimSpec, "prim"),
                       (Sdf.AttributeSpec, "attribute"), (Sdf.RelationshipSpec, "relationship")]:
        if isinstance(spec, kind):
            return name
    return "connection" if layer.GetAttributeAtPath(path.GetParentPath()) else "relationshipTarget"


def number(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    return repr(float(value))


def canon(value):
    """A value as canonical text: the same text the Swift test makes from SceneUSDKit's value."""
    if value is None:
        return "nil"
    if isinstance(value, Sdf.ValueBlock):
        return "None"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return number(value)
    if isinstance(value, Sdf.TimeCode):
        return number(float(value))
    if isinstance(value, str):
        return value
    if isinstance(value, Sdf.AssetPath):
        return "@" + value.path + "@"
    if isinstance(value, Sdf.Path):
        return "<" + str(value) + ">"
    if isinstance(value, Sdf.Specifier):
        return {Sdf.SpecifierDef: "def", Sdf.SpecifierOver: "over", Sdf.SpecifierClass: "class"}[value]
    if isinstance(value, Sdf.Variability):
        return {Sdf.VariabilityVarying: "varying", Sdf.VariabilityUniform: "uniform"}[value]
    if isinstance(value, Sdf.Permission):
        return {Sdf.PermissionPublic: "public", Sdf.PermissionPrivate: "private"}[value]
    if isinstance(value, Sdf.LayerOffset):
        return "(" + number(value.offset) + ", " + number(value.scale) + ")"
    if isinstance(value, (Sdf.Reference, Sdf.Payload)):
        text = ("@" + value.assetPath + "@" if value.assetPath else "") + ("<" + str(value.primPath) + ">" if not value.primPath.isEmpty else "")
        offset = value.layerOffset
        if offset.offset != 0 or offset.scale != 1:
            text += canon(offset)
        return text
    if isinstance(value, (Gf.Quatf, Gf.Quatd, Gf.Quath)):
        imaginary = value.GetImaginary()
        return "(" + ", ".join(number(x) for x in [value.GetReal(), imaginary[0], imaginary[1], imaginary[2]]) + ")"
    if isinstance(value, (Gf.Matrix2d, Gf.Matrix3d, Gf.Matrix4d, Gf.Matrix2f, Gf.Matrix3f, Gf.Matrix4f)):
        size = value.dimension[0]
        return "(" + ", ".join("(" + ", ".join(number(value[r][c]) for c in range(size)) + ")" for r in range(size)) + ")"
    if type(value).__name__.startswith("Vec") and not type(value).__name__.endswith("Array"):
        return "(" + ", ".join(number(x) for x in value) + ")"
    if isinstance(value, dict):
        return "{" + ", ".join(k + ": " + canon(value[k]) for k in sorted(value)) + "}"
    if type(value).__name__.endswith("ListOp"):
        if value.isExplicit:
            return "explicit[" + ", ".join(canon(x) for x in value.explicitItems) + "]"
        parts = []
        for name, items in [("delete", value.deletedItems), ("prepend", value.prependedItems), ("append", value.appendedItems)]:
            if items:
                parts.append(name + "[" + ", ".join(canon(x) for x in items) + "]")
        return " ".join(parts)
    if hasattr(value, "__len__") and hasattr(value, "__getitem__"):
        return "[" + ", ".join(canon(x) for x in value) + "]"
    return str(value)


def record(path):
    return record_layer(Sdf.Layer.OpenAsAnonymous(str(root / path)))


def record_layer(layer):
    """Every spec `Sdf.Layer.Traverse` visits in the layer, in order, with its type and fields."""
    specs = []

    def visit(spec_path):
        spec_type = spec_kind(layer, spec_path)
        spec = layer.pseudoRoot if spec_path == Sdf.Path.absoluteRootPath else layer.GetObjectAtPath(spec_path)
        if spec is None:
            # Relationship targets and connections are specs without fields here.
            specs.append({"path": str(spec_path), "type": spec_type, "fields": {}})
            return
        # A variant's contents are a prim spec at its path.
        contents = spec.primSpec if spec_type == "variant" else spec
        fields = {}
        for name in spec.ListInfoKeys():
            if name in ("subLayers", "subLayerOffsets"):
                continue  # Read through the layer below.
            if name == "timeSamples":
                samples = {t: layer.QueryTimeSample(spec_path, t) for t in layer.ListTimeSamplesForPath(spec_path)}
                fields[name] = "{" + ", ".join(number(t) + ": " + canon(samples[t]) for t in sorted(samples)) + "}"
            else:
                fields[name] = canon(spec.GetInfo(name))
        # The lists of a spec's children, which aren't info keys.
        if spec_type in ("prim", "pseudoRoot", "variant"):
            if len(contents.nameChildren):
                fields["primChildren"] = canon([child.name for child in contents.nameChildren])
            if len(contents.properties):
                fields["properties"] = canon([prop.name for prop in contents.properties])
            if spec_type != "pseudoRoot" and len(contents.variantSets):
                fields["variantSetChildren"] = canon(list(contents.variantSets.keys()))
        if spec_type == "variantSet" and len(spec.variants):
            fields["variantChildren"] = canon(list(spec.variants.keys()))
        if spec_type == "pseudoRoot" and layer.subLayerPaths:
            fields["subLayers"] = canon(list(layer.subLayerPaths))
            fields["subLayerOffsets"] = canon(list(layer.subLayerOffsets))
        specs.append({"path": str(spec_path), "type": spec_type, "fields": fields})

    layer.Traverse(Sdf.Path.absoluteRootPath, visit)
    return specs


reference = {path: record(path) for path in FILES}
(Path(__file__).parent / "sdf-reference.json").write_text(json.dumps(reference, indent=1, sort_keys=True) + "\n")
print(f"wrote sdf-reference.json: {sum(len(v) for v in reference.values())} specs in {len(reference)} files")
