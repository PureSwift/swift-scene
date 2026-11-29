import Foundation
import Testing
import SceneFormats
@testable import SceneUSD

/// Sublayers, references and payloads, over USDA text and Crate layers.
@Suite struct USDCompositionTests {
    private struct Missing: Error {}

    private func stage(_ root: String, _ layers: [String: String] = [:]) throws -> USDStage {
        try USDStage(bytes: Array(root.utf8)) { path in
            guard let text = layers[path] else { throw Missing() }
            return Array(text.utf8)
        }
    }

    private func value(_ stage: USDStage, _ path: String, _ property: String) -> USDValue? {
        stage.prim(at: path)?[property: property]?.value
    }

    // MARK: Sublayers

    @Test func sublayersAreWeakerThanTheirParentAndStrongerLaterOnesLose() throws {
        let result = try stage("""
        #usda 1.0
        (subLayers = [@a.usda@, @b.usda@] upAxis = "Z")
        over "X" { float v = 1 }
        """, [
            "a.usda": """
            #usda 1.0
            (upAxis = "Y" metersPerUnit = 1)
            over "X" { float v = 2 float w = 20 }
            def "OnlyA" {}
            """,
            "b.usda": """
            #usda 1.0
            (metersPerUnit = 0.01)
            def Xform "X" { float v = 3 float w = 30 float u = 40 }
            """])
        #expect(result.rootPrims.map(\.name) == ["X", "OnlyA"])
        #expect(value(result, "/X", "v") == .number("1"))
        #expect(value(result, "/X", "w") == .number("20"))
        #expect(value(result, "/X", "u") == .number("40"))
        #expect(result.prim(at: "/X")?.typeName == "Xform")
        #expect(result.metadata["upAxis"] == .string("Z"))
        #expect(result.metadata["metersPerUnit"] == .number("1"))
        #expect(result.metadata["subLayers"] == nil)
    }

    @Test func nestedSublayersAreAnchoredToTheirOwnDirectory() throws {
        let result = try stage("#usda 1.0\n(subLayers = [@sub/a.usda@])\n", [
            "sub/a.usda": "#usda 1.0\n(subLayers = [@./deeper/b.usda@ (offset = 10)])\n",
            "sub/deeper/b.usda": "#usda 1.0\ndef \"FromB\" { asset tex = @./t.png@ }\n"])
        #expect(result.rootPrims.map(\.name) == ["FromB"])
        // Asset paths are written relative to the root layer.
        #expect(value(result, "/FromB", "tex") == .asset("./sub/deeper/t.png"))
    }

    @Test func sublayerProblemsAreErrors() {
        #expect(throws: SceneFormatError.self) { try stage("#usda 1.0\n(subLayers = [@missing.usda@])\n") }
        for asset in ["../escape.usda", "/absolute.usda", "https://host/x.usda", "a\\\\b.usda"] {
            #expect(throws: SceneFormatError.self) { try stage("#usda 1.0\n(subLayers = [@\(asset)@])\n", ["x.usda": ""]) }
        }
        #expect(throws: SceneFormatError.self) { // a cycle
            try stage("#usda 1.0\n(subLayers = [@a.usda@])\n", ["a.usda": "#usda 1.0\n(subLayers = [@b.usda@])\n",
                                                                 "b.usda": "#usda 1.0\n(subLayers = [@a.usda@])\n"])
        }
    }

    // MARK: References and payloads

    private let library = """
    #usda 1.0
    (defaultPrim = "Root")
    def Xform "Root" (customData = { int lib = 1 }) {
        float size = 5
        float keep = 1
        rel look = </Root/Body>
        def Mesh "Body" { float inputs:a.connect = </Root/Body.outputs:b> }
        asset tex = @./tex.png@
    }
    def "Other" { float other = 9 }
    """

    @Test func referenceUsesDefaultPrimRemapsPathsAndKeepsLocalOpinionsStronger() throws {
        let result = try stage("""
        #usda 1.0
        def "Model" (customData = { int local = 2 } references = @lib/model.usda@) {
            float size = 1
            over "Body" { float extra = 7 }
        }
        """, ["lib/model.usda": library])
        let model = try #require(result.prim(at: "/Model"))
        #expect(model.typeName == "Xform")
        #expect(value(result, "/Model", "size") == .number("1"))
        #expect(value(result, "/Model", "keep") == .number("1"))
        #expect(value(result, "/Model", "look") == .path("/Model/Body"))
        #expect(value(result, "/Model/Body", "extra") == .number("7"))
        #expect(value(result, "/Model/Body", "inputs:a.connect") == .path("/Model/Body.outputs:b"))
        #expect(value(result, "/Model", "tex") == .asset("./lib/tex.png"))
        #expect(model.metadata["customData"] == .dictionary([
            "lib": USDTypedValue(typeName: "int", value: .number("1")),
            "local": USDTypedValue(typeName: "int", value: .number("2"))]))
        #expect(model.children.map(\.name) == ["Body"])
        #expect(result.prim(at: "/Model/Body")?.path == "/Model/Body")
        #expect(result.prim(at: "/Other") == nil)
    }

    @Test func referencesNameAPrimPathAndNestAnchoredToTheirLayer() throws {
        let result = try stage("""
        #usda 1.0
        def "Thing" (prepend references = [@lib/model.usda@</Other>, @shared/common.usda@]) {}
        """, [
            "lib/model.usda": library,
            "shared/common.usda": "#usda 1.0\n(defaultPrim = \"C\")\ndef \"C\" (references = @../lib/model.usda@) { float c = 1 }\n"])
        // /Other (stronger, listed first) and the nested chain through common.usda to /Root.
        #expect(value(result, "/Thing", "other") == .number("9"))
        #expect(value(result, "/Thing", "c") == .number("1"))
        #expect(value(result, "/Thing", "size") == .number("5"))
        #expect(result.prim(at: "/Thing/Body") != nil)
    }

    @Test func internalReferencesPayloadsAndStrengthOrder() throws {
        let result = try stage("""
        #usda 1.0
        def "Template" { float a = 1 float b = 1 float c = 1 }
        def "Inst" (references = </Template> payload = @p.usda@</P>) { float a = 9 }
        """, ["p.usda": "#usda 1.0\ndef \"P\" { float b = 2 float c = 2 float d = 2 }\n"])
        #expect(value(result, "/Inst", "a") == .number("9"))
        #expect(value(result, "/Inst", "b") == .number("1")) // references are stronger than payloads
        #expect(value(result, "/Inst", "d") == .number("2"))
        // Each instance is its own copy.
        #expect(result.prim(at: "/Template") != nil)
    }

    @Test func overridesAndClassesAreNotInstantiatedButOverridesStillApply() throws {
        let result = try stage("""
        #usda 1.0
        over "Ghost" { float x = 1 }
        class "_abstract" { float x = 1 }
        def "Real" { over "Missing" {} def "Kept" {} }
        """)
        #expect(result.rootPrims.map(\.name) == ["Real"])
        #expect(result.prim(at: "/Real")?.children.map(\.name) == ["Kept"])
    }

    @Test func referenceProblemsAreErrors() {
        let model = ["lib.usda": "#usda 1.0\n(defaultPrim = \"R\")\ndef \"R\" {}\ndef \"S\" {}\n",
                     "nodefault.usda": "#usda 1.0\ndef \"R\" {}\n"]
        let cases: [(String, String)] = [
            ("missing layer", "def \"A\" (references = @nowhere.usda@) {}"),
            ("missing prim", "def \"A\" (references = @lib.usda@</Nothing>) {}"),
            ("missing internal prim", "def \"A\" (references = </Nothing>) {}"),
            ("no default prim", "def \"A\" (references = @nodefault.usda@) {}"),
            ("self reference", "def \"A\" (references = </A>) {}"),
            ("ancestor reference", "def \"A\" { def \"B\" (references = </A>) {} }"),
            ("variant prim path", "def \"A\" (references = @lib.usda@</S{v=a}>) {}"),
            ("absolute asset", "def \"A\" (references = @/lib.usda@) {}")]
        for (label, body) in cases {
            #expect(throws: SceneFormatError.self, "\(label)") { try stage("#usda 1.0\n" + body, model) }
        }
        #expect(throws: SceneFormatError.self) { // mutual references
            try stage("#usda 1.0\ndef \"A\" (references = @x.usda@) {}", [
                "x.usda": "#usda 1.0\n(defaultPrim = \"X\")\ndef \"X\" (references = @y.usda@) {}",
                "y.usda": "#usda 1.0\n(defaultPrim = \"Y\")\ndef \"Y\" (references = @x.usda@) {}"])
        }
    }

    @Test func targetsOutsideTheReferencedPrimAreRejected() {
        #expect(throws: SceneFormatError.self) {
            try stage("#usda 1.0\ndef \"A\" (references = @l.usda@) {}", [
                "l.usda": "#usda 1.0\n(defaultPrim = \"R\")\ndef \"R\" { rel x = </Elsewhere> }\ndef \"Elsewhere\" {}\n"])
        }
    }

    @Test func apiSchemasAreUnitedStrongestFirst() throws {
        let result = try stage("""
        #usda 1.0
        def Mesh "M" (apiSchemas = ["Local"] references = @r.usda@</R>) {}
        """, ["r.usda": "#usda 1.0\ndef Mesh \"R\" (apiSchemas = [\"Local\", \"Far\"]) {}\n"])
        #expect(result.prim(at: "/M")?.metadata["apiSchemas"] == .array([.string("Local"), .string("Far")]))
    }

    @Test func expansionIsBounded() {
        // Each level has two children that reference the previous level, so the stage would hold 2^40 prims.
        var layers: [String: String] = [:]
        for level in 1..<40 {
            layers["l\(level).usda"] = """
            #usda 1.0
            (defaultPrim = "P")
            def "P" { def "L" (references = @l\(level - 1).usda@) {} def "R" (references = @l\(level - 1).usda@) {} }
            """
        }
        layers["l0.usda"] = "#usda 1.0\n(defaultPrim = \"P\")\ndef \"P\" { def \"C\" {} }\n"
        #expect(throws: SceneFormatError.self) { try stage("#usda 1.0\ndef \"Top\" (references = @l39.usda@) {}", layers) }
    }

    // MARK: Crate layers

    private func bytes(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "usdc", subdirectory: "Fixtures"))
        return Array(try Data(contentsOf: url))
    }

    private func package(root: String) throws -> USDZArchive {
        try USDZArchive(entries: [
            .init(path: root + ".usdc", data: try bytes(root)),
            .init(path: "lib/compose-model.usdc", data: try bytes("compose-model")),
            .init(path: "over/compose-over.usdc", data: try bytes("compose-over"))])
    }

    @Test func composesCrateSublayersReferencesAndPayloadsInAPackage() throws {
        let result = try USDStage(archive: package(root: "compose-root"))
        #expect(result.rootPrims.map(\.name) == ["Asset", "Heavy", "Abstract"])
        // The sublayer's override is stronger than the reference's value; the library supplies the rest.
        #expect(value(result, "/Asset", "size") == .number("7.0"))
        #expect(value(result, "/Asset", "mine") == .number("3.0"))
        #expect(value(result, "/Asset", "keep") == .number("1.0"))
        #expect(result.prim(at: "/Asset")?.typeName == "Xform")
        #expect(result.prim(at: "/Asset/Body")?.typeName == "Cube")
        #expect(value(result, "/Asset", "look") == .array([.path("/Asset/Body")]))
        #expect(value(result, "/Heavy", "look") == .array([.path("/Heavy/Body")]))
        #expect(value(result, "/Asset", "skin") == .asset("./over/skin.png"))
        #expect(value(result, "/Asset", "texture") == .asset("./lib/tex.png"))
        guard case .dictionary(let custom)? = result.prim(at: "/Asset")?.metadata["customData"] else {
            Issue.record("Expected merged customData")
            return
        }
        #expect(custom["over"]?.value == .number("2"))
        #expect(custom["lib"]?.value == .number("1"))
        #expect(result.prim(at: "/_class") == nil)
    }

    @Test func listEditedTargetsOverAWeakerOpinionAreRejectedButExplicitOnesReplaceIt() throws {
        #expect(throws: SceneFormatError.self) { try USDStage(archive: package(root: "compose-conflict")) }
        let result = try USDStage(archive: package(root: "compose-explicit"))
        #expect(value(result, "/Asset", "look") == .array([.path("/Asset/Extra")]))
    }

    @Test func crateReferencesNeedTheirLayers() throws {
        #expect(throws: SceneFormatError.self) { try USDStage(crate: bytes("compose-root")) }
        let incomplete = try USDZArchive(entries: [.init(path: "compose-root.usdc", data: bytes("compose-root"))])
        #expect(throws: SceneFormatError.self) { try USDStage(archive: incomplete) }
    }
}
