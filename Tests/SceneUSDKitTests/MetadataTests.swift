@testable import SceneUSDKit
import Testing

/// Metadata Apple's USDKit on macOS 27.0.1 can't show, since it loads no schema definitions, against what OpenUSD 26.11
/// observes: `Scenarios/MetadataScenarios.swift` covers the rest, against Apple's.
@Suite struct MetadataTests {
    static func text(_ metadata: [USDToken: USDValue]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: metadata.map { ($0.key.string, "\($0.value)") })
    }

    /// A property its prim's schema defines takes its definition's `custom`, `typeName` and `variability` as
    /// authored; its other fields, and its `default`, are fallbacks; a dictionary only beneath an authored one.
    @Test func schemaPropertiesTakeTheirDefinitions() throws {
        let stage = USDStage()
        let sun = stage.definePrim(at: "/Sun", type: "DistantLight")
        let angle = sun.attribute(named: "inputs:angle")
        #expect(Self.text(angle.allAuthoredMetadata) == [
            "custom": "USDValue(core: 0)", "typeName": "USDValue(core: float)", "variability": "USDValue(core: SdfVariabilityVarying)",
        ])
        #expect(Self.text(angle.allMetadata) == [
            "custom": "USDValue(core: 0)", "typeName": "USDValue(core: float)", "variability": "USDValue(core: SdfVariabilityVarying)",
            "default": "USDValue(core: 0.53)", "displayGroup": "USDValue(core: Basic)", "displayName": "USDValue(core: Angle Extent)",
        ])
        #expect(angle.hasMetadata("displayGroup") && !angle.hasAuthoredMetadata("displayGroup"))
        #expect(angle.hasAuthoredMetadata("typeName"))
        #expect(angle.displayName == "Angle Extent" && angle.customData.isEmpty)

        _ = angle.setValue(Float(1))
        angle.displayName = "Mine"
        angle.setCustomDataByKey("mine", value: USDValue(Int32(1)))
        #expect(Self.text(angle.allAuthoredMetadata) == [
            "custom": "USDValue(core: 0)", "typeName": "USDValue(core: float)", "variability": "USDValue(core: SdfVariabilityVarying)",
            "displayName": "USDValue(core: Mine)", "customData": "USDValue(core: {'mine': 1})",
        ])
        let all = angle.allMetadata
        #expect("\(all["default"]!)" == "USDValue(core: 1)" && "\(all["displayName"]!)" == "USDValue(core: Mine)")
        #expect(angle.customData.keys.sorted() == ["mine", "userDocBrief"])

        let doubleSided = stage.definePrim(at: "/Mesh", type: "Mesh").attribute(named: "doubleSided")
        #expect(Self.text(doubleSided.allMetadata) == [
            "custom": "USDValue(core: 0)", "typeName": "USDValue(core: bool)", "variability": "USDValue(core: SdfVariabilityUniform)",
            "default": "USDValue(core: 0)",
        ])
    }

    /// The pseudo-root's metadata is the stage's: the session layer's and the root layer's, not their sublayers', and
    /// without the sublayer list.
    @Test func pseudoRootReadsTheSessionAndRootLayers() throws {
        let sublayer = try USDLayer(displayName: "sub")
        try sublayer.importContents(from: """
        #usda 1.0
        (
            customLayerData = {
                int s = 1
            }
            doc = "sub docs"
        )
        """)
        let root = try USDLayer(displayName: "root")
        try root.importContents(from: """
        #usda 1.0
        (
            customLayerData = {
                int r = 2
            }
            defaultPrim = "World"
            startTimeCode = 1
            subLayers = [
                @\(sublayer.identifier)@
            ]
            timeCodesPerSecond = 30
        )
        """)
        let session = try USDLayer(displayName: "session")
        try session.importContents(from: "#usda 1.0\n(\n    doc = \"session docs\"\n)\n")
        let stage = try USDStage.open(rootLayer: root, sessionLayer: session)
        stage.upAxis = "Z"
        let expected = [
            "customLayerData": "USDValue(core: {'r': 2})", "defaultPrim": "USDValue(core: World)",
            "documentation": "USDValue(core: session docs)", "startTimeCode": "USDValue(core: 1)",
            "timeCodesPerSecond": "USDValue(core: 30)", "upAxis": "USDValue(core: Z)",
        ]
        #expect(Self.text(stage.pseudoRoot.allMetadata) == expected)
        #expect(Self.text(stage.pseudoRoot.allAuthoredMetadata) == expected)
        #expect(!stage.pseudoRoot.hasMetadata("framesPerSecond"))
    }

    /// A dictionary opinion merges weaker dictionaries in, but resolves to a weaker opinion that isn't a dictionary;
    /// within dictionaries, the stronger entry wins.
    @Test func dictionariesComposeAsOpenUSDComposesThem() throws {
        let stage = USDStage()
        let asset = stage.definePrim(at: "/Asset", type: "Xform")
        asset.documentation = "Asset docs."
        asset.setCustomDataByKey("k", value: USDValue(Int32(1)))
        let ref = stage.definePrim(at: "/Ref", type: "Xform")
        try ref.references.add(to: "/Asset")
        try ref.setMetadata("documentation", keyPath: "x", value: "y")
        ref.setCustomDataByKey("k:z", value: USDValue(Int32(2)))
        #expect(ref.documentation == "Asset docs.")
        #expect("\(ref.allMetadata["documentation"]!)" == "USDValue(core: Asset docs.)")
        #expect("\(ref.allMetadata["customData"]!)" == "USDValue(core: {'k': {'z': 2}})")

        let world = stage.definePrim(at: "/World", type: "Xform")
        try world.setMetadata("documentation", keyPath: "x", value: "y")
        let strong = stage.definePrim(at: "/Strong", type: "Xform")
        try strong.references.add(to: "/World")
        strong.documentation = "strong"
        #expect("\(world.allMetadata["documentation"]!)" == "USDValue(core: {'x': y})")
        #expect(strong.documentation == "strong")
    }
}
