"""Record what OpenUSD observes running `Scenarios/SchemaScenarios.swift`, for SceneUSDKit's `SchemaTests`.

Run with OpenUSD 26.11's Python API (`pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt`) from the
repository root:

    python3 Tests/SceneUSDKitTests/Fixtures/generate-schema-reference.py

Writes `schema-reference.json`: the scenario's observations, under the keys and in the text the Swift scenario records
them; and `schema-definitions.json`: for each concrete typed schema (a prim of that type) and each applied API schema
(applied to an untyped prim, a multiple-apply one as instance `x`), the prim's applied schemas and each property's
kind, type and variability. Apple's USDKit on macOS 27.0.1 knows schema types but loads no schema definitions (it can't parse the USDA they
are written in), so OpenUSD is the reference for the properties schemas define and the API schemas they build in.
"""
from pathlib import Path
import json
import struct

from pxr import Sdf, Tf, Usd

TYPES = ["Mesh", "Xform", "Scope", "SphereLight", "Material", "Shader", "Camera", "Bogus", ""]
SCHEMAS = [
    "Mesh", "PointBased", "Gprim", "Boundable", "Xformable", "Imageable", "Typed", "Xform", "Scope", "SphereLight",
    "BoundableLightBase", "Material", "NodeGraph", "Shader", "Camera", "UsdGeomMesh", "LightAPI", "Bogus", "",
]
APIS = ["LightAPI", "CollectionAPI", "ShadowAPI", "MaterialBindingAPI", "ModelAPI", "Bogus"]
ATTRIBUTES = [
    "subdivisionScheme", "doubleSided", "orientation", "purpose", "visibility", "points", "extent", "xformOpOrder",
    "inputs:intensity", "inputs:radius", "treatAsPoint", "projection", "focalLength", "clippingRange",
    "outputs:surface", "info:id", "collection:lightLink:includeRoot", "proxyPrim", "bogus",
]


def swift_float(value):
    """`Float.description`: the shortest digits that read back as the same single-precision value."""
    single = struct.unpack("f", struct.pack("f", value))[0]
    for digits in range(1, 10):
        text = "%.*g" % (digits, single)
        if struct.unpack("f", struct.pack("f", float(text)))[0] == single:
            break
    number = float(text)
    if number == int(number) and abs(number) < 2 ** 24:
        return "%d.0" % number
    return repr(number) if "e" not in text else text


def strings(names):
    """A Swift `[String]`'s description."""
    return "[" + ", ".join('"' + str(name) + '"' for name in names) + "]"


def boolean(value):
    return "true" if value else "false"


def describe(attribute):
    value = attribute.Get()
    kind = str(attribute.GetTypeName())
    if kind not in ("token", "bool", "float", "double"):
        return "unread"
    if value is None:
        return "nil"
    if kind == "token":
        return "token " + str(value)
    if kind == "bool":
        return "bool " + boolean(value)
    if kind == "float":
        return "float " + swift_float(value)
    return "double " + repr(float(value))


def outcome(body):
    try:
        return "ok" if body() is not False else "threw"
    except Tf.ErrorException:
        return "threw"


def is_schema(prim, name):
    if not name:
        return False
    try:
        return prim.IsA(name)
    except Tf.ErrorException:
        return False


def has_api(prim, name):
    try:
        return prim.HasAPI(name)
    except Tf.ErrorException:
        return False


def record(prim, observed, prefix):
    def put(key, value):
        observed[prefix + key] = value

    put("propertyNames", strings(prim.GetPropertyNames()))
    put("authoredPropertyNames", strings(prim.GetAuthoredPropertyNames()))
    put("attributes", strings(a.GetName() for a in prim.GetAttributes()))
    put("authoredAttributes", strings(a.GetName() for a in prim.GetAuthoredAttributes()))
    put("properties", strings(p.GetName() for p in prim.GetProperties()))
    for schema in SCHEMAS:
        put("isSchema." + schema, boolean(is_schema(prim, schema)))
    for api in APIS:
        put("hasAPISchema." + api, boolean(has_api(prim, api)))
    for name in ATTRIBUTES:
        attribute = prim.GetAttribute(name)
        put(name + ".isValid", boolean(attribute.IsValid()))
        if not attribute.IsValid():
            continue
        put(name + ".isDefined", boolean(attribute.IsDefined()))
        put(name + ".isAuthored", boolean(attribute.IsAuthored()))
        put(name + ".isCustom", boolean(attribute.IsCustom()))
        put(name + ".typeName", str(attribute.GetTypeName()))
        put(name + ".variability", "uniform" if attribute.GetVariability() == Sdf.VariabilityUniform else "varying")
        put(name + ".timeSamples", str(attribute.GetNumTimeSamples()))
        put(name + ".value", describe(attribute))
    relationship = prim.GetRelationship("proxyPrim")
    put("proxyPrim.relationship", boolean(relationship.IsValid()))
    if relationship.IsValid():
        put("proxyPrim.targets", strings(str(path) for path in relationship.GetTargets()))


def run():
    observed = {}
    stage = Usd.Stage.CreateInMemory()
    for kind in TYPES:
        prim = stage.DefinePrim("/P" + kind, kind)
        record(prim, observed, (kind or "untyped") + ".")
    mesh = stage.DefinePrim("/Applied", "Mesh")
    for api in APIS + ["Mesh"]:
        observed["apply." + api] = outcome(lambda: mesh.ApplyAPI(api))
    observed["apply.CollectionAPI:look"] = outcome(lambda: mesh.ApplyAPI("CollectionAPI", "look"))
    observed["apply.MaterialBindingAPI:look"] = outcome(lambda: mesh.ApplyAPI("MaterialBindingAPI", "look"))
    observed["apply.Bogus:look"] = outcome(lambda: mesh.ApplyAPI("Bogus", "look"))
    record(mesh, observed, "apply.")
    observed["apply.remove LightAPI"] = outcome(lambda: mesh.RemoveAPI("LightAPI"))
    observed["apply.after remove.propertyNames"] = strings(mesh.GetPropertyNames())

    authored = stage.DefinePrim("/Authored", "Mesh")
    attribute = authored.GetAttribute("subdivisionScheme")
    observed["author.before.isAuthored"] = boolean(attribute.IsAuthored())
    observed["author.set"] = boolean(attribute.Set("bilinear"))
    observed["author.after.value"] = str(attribute.Get())
    observed["author.after.isAuthored"] = boolean(attribute.IsAuthored())
    observed["author.after.isCustom"] = boolean(attribute.IsCustom())
    observed["author.after.variability"] = "uniform" if attribute.GetVariability() == Sdf.VariabilityUniform else "varying"
    observed["author.after.authoredPropertyNames"] = strings(authored.GetAuthoredPropertyNames())
    # SceneUSDKit's `setValue` refuses a value of another type; OpenUSD's Python API would convert it.
    observed["author.wrong type"] = boolean(authored.GetAttribute("doubleSided").GetTypeName() == Sdf.ValueTypeNames.Float)
    observed["author.clear"] = boolean(attribute.Clear())
    observed["author.cleared.value"] = str(attribute.Get())
    return observed


def definitions():
    stage = Usd.Stage.CreateInMemory()
    result = {}
    for schema_type in Tf.Type.FindByName("UsdSchemaBase").GetAllDerivedTypes():
        info = Usd.SchemaRegistry.FindSchemaInfo(schema_type)
        if info is None:
            continue
        name = info.identifier
        if info.kind == Usd.SchemaKind.ConcreteTyped:
            prim = stage.DefinePrim("/" + name, name)
        elif info.kind == Usd.SchemaKind.SingleApplyAPI:
            prim = stage.DefinePrim("/" + name)
            prim.ApplyAPI(name)
        elif info.kind == Usd.SchemaKind.MultipleApplyAPI:
            prim = stage.DefinePrim("/" + name)
            prim.ApplyAPI(name, "x")
        else:
            continue
        properties = {}
        for property in prim.GetProperties():
            if isinstance(property, Usd.Attribute):
                variability = "uniform" if property.GetVariability() == Sdf.VariabilityUniform else "varying"
                properties[property.GetName()] = str(property.GetTypeName()) + " " + variability
            else:
                properties[property.GetName()] = "relationship"
        result[name] = {"appliedSchemas": list(prim.GetAppliedSchemas()), "properties": properties}
    return result


(Path(__file__).parent / "schema-definitions.json").write_text(json.dumps(definitions(), indent=1, sort_keys=True) + "\n")
observed = run()
lines = ["{"]
keys = sorted(observed)
for index, key in enumerate(keys):
    entry = json.dumps({key: observed[key]}, ensure_ascii=False)[1:-1]
    lines.append("  " + entry + ("," if index < len(keys) - 1 else ""))
lines.append("}")
(Path(__file__).parent / "schema-reference.json").write_text("\n".join(lines) + "\n")
print(f"wrote schema-reference.json: {len(keys)} observations")
