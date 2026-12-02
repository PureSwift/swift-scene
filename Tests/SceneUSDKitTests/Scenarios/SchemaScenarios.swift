import Foundation
#if canImport(SceneUSDKit)
import SceneUSDKit
#else
import USDKit
#endif

/// Schemas: the properties a prim's type and applied API schemas define (their names, types, variability and fallback
/// values), schema inheritance, applying API schemas (and which are refused), and authoring a value on a property the
/// schema defines.
enum SchemaScenarios {
    static let types: [USDToken] = ["Mesh", "Xform", "Scope", "SphereLight", "Material", "Shader", "Camera", "Bogus", ""]
    static let schemas: [USDToken] = [
        "Mesh", "PointBased", "Gprim", "Boundable", "Xformable", "Imageable", "Typed", "Xform", "Scope", "SphereLight",
        "BoundableLightBase", "Material", "NodeGraph", "Shader", "Camera", "UsdGeomMesh", "LightAPI", "Bogus", "",
    ]
    static let apis: [USDToken] = ["LightAPI", "CollectionAPI", "ShadowAPI", "MaterialBindingAPI", "ModelAPI", "Bogus"]
    static let attributes: [USDToken] = [
        "subdivisionScheme", "doubleSided", "orientation", "purpose", "visibility", "points", "extent", "xformOpOrder",
        "inputs:intensity", "inputs:radius", "treatAsPoint", "projection", "focalLength", "clippingRange",
        "outputs:surface", "info:id", "collection:lightLink:includeRoot", "proxyPrim", "bogus",
    ]

    static func run() -> Observations {
        var observations = Observations()
        guard let stage = try? USDStage(displayName: "Schemas") else { return observations }
        for type in types {
            let prim = stage.definePrim(at: USDLayer.Path(stringLiteral: "/P" + type.string), type: type)
            observations.group(type.string.isEmpty ? "untyped" : type.string) { observations in
                record(prim, &observations)
            }
        }
        // Applying API schemas: which are refused, and what applying one adds.
        let mesh = stage.definePrim(at: "/Applied", type: "Mesh")
        observations.group("apply") { observations in
            for api in apis + ["Mesh"] {
                observations.record(api.string, outcome { try mesh.applyAPISchema(api) })
            }
            observations.record("CollectionAPI:look", outcome { try mesh.applyAPISchema("CollectionAPI", instanceName: "look") })
            observations.record("MaterialBindingAPI:look", outcome { try mesh.applyAPISchema("MaterialBindingAPI", instanceName: "look") })
            observations.record("Bogus:look", outcome { try mesh.applyAPISchema("Bogus", instanceName: "look") })
            record(mesh, &observations)
            observations.record("remove LightAPI", outcome { try mesh.removeAPISchema("LightAPI") })
            observations.record("after remove.propertyNames", mesh.propertyNames.map(\.string))
        }
        // Authoring a value on a property only the schema defines.
        let authored = stage.definePrim(at: "/Authored", type: "Mesh")
        observations.group("author") { observations in
            let attribute = authored.attribute(named: "subdivisionScheme")
            observations.record("before.isAuthored", authored.property(named: "subdivisionScheme").isAuthored)
            observations.record("set", attribute.setValue(USDToken("bilinear")))
            observations.record("after.value", (attribute.value() as USDToken?)?.string)
            observations.record("after.isAuthored", authored.property(named: "subdivisionScheme").isAuthored)
            observations.record("after.isCustom", authored.property(named: "subdivisionScheme").isCustom)
            observations.record("after.variability", attribute.variability)
            observations.record("after.authoredPropertyNames", authored.authoredPropertyNames.map(\.string))
            observations.record("wrong type", authored.attribute(named: "doubleSided").setValue(Float(1)))
            observations.record("clear", attribute.clear())
            observations.record("cleared.value", (attribute.value() as USDToken?)?.string)
        }
        return observations
    }

    static func record(_ prim: USDPrim, _ observations: inout Observations) {
        observations.record("propertyNames", prim.propertyNames.map(\.string))
        observations.record("authoredPropertyNames", prim.authoredPropertyNames.map(\.string))
        observations.record("attributes", prim.attributes.map(\.name.string))
        observations.record("authoredAttributes", prim.authoredAttributes.map(\.name.string))
        observations.record("properties", prim.properties.map(\.name.string))
        for schema in schemas { observations.record("isSchema." + schema.string, prim.isSchema(schema)) }
        for api in apis { observations.record("hasAPISchema." + api.string, prim.hasAPISchema(api)) }
        for name in attributes {
            let attribute = prim.attribute(named: name)
            observations.group(name.string) { observations in
                observations.record("isValid", attribute.isValid)
                guard attribute.isValid else { return }
                let property = prim.property(named: name)
                observations.record("isDefined", property.isDefined)
                observations.record("isAuthored", property.isAuthored)
                observations.record("isCustom", property.isCustom)
                observations.record("typeName", attribute.typeName)
                observations.record("variability", attribute.variability)
                observations.record("timeSamples", attribute.timeSamples.count)
                observations.record("value", describe(attribute))
            }
        }
        let relationship = prim.relationship(named: "proxyPrim")
        observations.record("proxyPrim.relationship", relationship.isValid)
        if relationship.isValid { observations.record("proxyPrim.targets", relationship.targets.map(\.description)) }
    }

    /// An attribute's default value, by its type.
    static func describe(_ attribute: USDPrim.Attribute) -> String {
        switch String(describing: attribute.typeName) {
        case "token": return (attribute.value() as USDToken?).map { "token " + $0.string } ?? "nil"
        case "bool": return (attribute.value() as Bool?).map { "bool \($0)" } ?? "nil"
        case "float": return (attribute.value() as Float?).map { "float \($0)" } ?? "nil"
        case "double": return (attribute.value() as Double?).map { "double \($0)" } ?? "nil"
        default: return "unread"
        }
    }

    static func outcome(_ body: () throws -> Void) -> String {
        do { try body(); return "ok" } catch { return "threw" }
    }
}
