#if canImport(SceneUSDKit)
import SceneUSDKit
#else
import USDKit
#endif

/// `USDLayer.Path`: validity, kinds, names, parents and the path algebra.
enum PathScenarios {
    static let samples = ["", "/", ".", "/World", "/World/Prop", "World/Prop", "../Sibling", "/World.size",
                          "/World.xformOp:translate", "/World{look=red}", "/World{look=red}Child", "/World{look=}",
                          "/World.rel[/Target]", "/World.rel[/Target].attr", "/World/", "//World", "/1World",
                          "/World.", "/World.size.more", "/World/../Other", "./Child", "/World/Prop.a:b:c"]

    static func run() -> Observations {
        var o = Observations()
        for text in samples {
            o.group("[" + text + "]") { o in
                let validated = USDLayer.Path(validating: text)
                o.record("valid", validated != nil)
                let path = USDLayer.Path(text)
                o.record("text", path.description)
                o.record("kind", path.kind)
                o.record("isAbsolute", path.isAbsolute)
                o.record("isRootPrim", path.isRootPrim)
                o.record("isPrimProperty", path.isPrimProperty)
                o.record("isNamespacedProperty", path.isNamespacedProperty)
                o.record("isRelationalAttribute", path.isRelationalAttribute)
                o.record("name", path.name)
                o.record("depth", path.depth)
                o.record("target", path.target?.description)
                o.record("variantSelection", path.variantSelection.map { "\($0.set)=\($0.variant)" })
                o.record("parent", path.parent?.description)
                o.record("primPath", path.primPath.description)
                o.record("ancestors", path.ancestors.map(\.description))
                o.record("stripped", path.strippingAllVariantSelections().description)
            }
        }
        let world: USDLayer.Path = "/World"
        o.record("appendChild", world.appending(child: "Prop").description)
        o.record("appendRootChild", USDLayer.Path.absoluteRoot.appending(child: "Prop").description)
        o.record("appendProperty", world.appending(property: "size").description)
        o.record("appendVariant", world.appending(variantSet: "look", variant: "red").description)
        o.record("appendTarget", world.appending(property: "rel").appending(target: "/Target").description)
        o.record("appendRelational", world.appending(property: "rel").appending(target: "/Target").appending(relationalAttribute: "attr").description)
        o.record("appendPath", world.appending(path: "Prop/Leaf").description)
        o.record("appendPathUp", world.appending(path: "../Other").description)
        o.record("appendPathProperty", world.appending(path: ".size").description)
        o.record("replacePrimName", USDLayer.Path("/World/Prop").replacing(name: "Other").description)
        o.record("replacePropertyName", USDLayer.Path("/World.size").replacing(name: "width").description)
        o.record("replaceTarget", USDLayer.Path("/World.rel[/A]").replacing(target: "/B").description)
        o.record("absolute", USDLayer.Path("Child/Leaf").absolute(at: "/World").description)
        o.record("absoluteUp", USDLayer.Path("../Other").absolute(at: "/World/Prop").description)
        o.record("relative", USDLayer.Path("/World/Prop/Leaf").relative(to: "/World").description)
        o.record("relativeSibling", USDLayer.Path("/World/Other").relative(to: "/World/Prop").description)
        o.record("relativeSelf", USDLayer.Path("/World").relative(to: "/World").description)
        o.record("relativeProperty", USDLayer.Path("/World.size").relative(to: "/World").description)
        o.record("hasPrefix", USDLayer.Path("/World/Prop").hasPrefix("/World"))
        o.record("hasPrefixPartial", USDLayer.Path("/WorldWide").hasPrefix("/World"))
        o.record("hasPrefixRoot", USDLayer.Path("/World").hasPrefix(.absoluteRoot))
        o.record("hasPrefixProperty", USDLayer.Path("/World.size").hasPrefix("/World"))
        o.record("commonPrefix", USDLayer.Path("/World/A/B").commonPrefix(with: "/World/A/C").description)
        o.record("commonPrefixRoot", USDLayer.Path("/A").commonPrefix(with: "/B").description)
        o.record("less", USDLayer.Path("/A/B") < USDLayer.Path("/A.b"))
        o.record("lessSibling", USDLayer.Path("/A") < USDLayer.Path("/B"))
        return o
    }
}
