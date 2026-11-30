import Foundation
@testable import SceneUSD
import Testing

/// Layers written as USDA and as Crate read back as the stages they were written from.
@Suite struct USDLayerWriterTests {

    static func fixture(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return [UInt8](try Data(contentsOf: url))
    }

    static let fixtures = ["triangle.usda", "preview-surface.usda", "time-samples.usda", "time-samples.usdc", "scalar-values.usdc",
                           "structure-values.usdc"]

    /// USDA reading refuses connections outside shading, which `structure-values.usdc` has.
    @Test(arguments: fixtures.filter { $0 != "structure-values.usdc" })
    func layersRoundTripThroughUSDA(_ file: String) throws {
        let stage = try USDStage(bytes: try Self.fixture(file))
        let text = try USDLayerWriter(stage: stage).usda()
        let read = try USDStage(usda: text)
        Self.expectSame(read, stage, file)
    }

    @Test(arguments: fixtures)
    func layersRoundTripThroughCrate(_ file: String) throws {
        let stage = try USDStage(bytes: try Self.fixture(file))
        let bytes = try USDLayerWriter(stage: stage).crate()
        #expect(bytes.prefix(16).elementsEqual(Array("PXR-USDC".utf8) + [0, 8, 0, 0, 0, 0, 0, 0]))
        let read = try USDStage(crate: bytes)
        Self.expectSame(read, stage, file)
    }

    @Test func crateValuesKeepTheirTypes() throws {
        let text = """
        #usda 1.0
        (
            customLayerData = {
                string creator = "test"
                dictionary nested = {
                    int count = 3
                }
            }
            defaultPrim = "A"
            timeCodesPerSecond = 30
        )

        def Xform "A" (
            kind = "component"
            prepend apiSchemas = ["MaterialBindingAPI"]
        )
        {
            custom uniform bool flag = true
            double big = 1.0000000001
            int64 wide = 5000000000
            matrix4d xformOp:transform.timeSamples = {
                0: ( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) ),
                1.5: ( (2, 0, 0, 0), (0, 2, 0, 0), (0, 0, 2, 0), (0.5, 0, 0, 1) ),
            }
            quatf orient = (1, 0, 0, 0)
            asset texture = @tex.png@
            string[] names = ["a", "b"]
            point3f[] points = [(0, 0, 0), (1.5, 2, -3)]
            int3 cell = (1, -200, 3)
            rel material:binding = </A/M>
            token[] xformOpOrder = ["xformOp:transform"]
            normal3f[] empty = []

            def Material "M"
            {
                token outputs:surface.connect = </A/M/S.outputs:surface>

                def Shader "S"
                {
                    token outputs:surface
                }
            }
        }
        """
        let stage = try USDStage(usda: Array(text.utf8))
        let read = try USDStage(crate: try USDLayerWriter(stage: stage).crate())
        Self.expectSame(read, stage, "values")
        let prim = try #require(read.prim(at: "/A"))
        #expect(prim[property: "flag"]?.variability == .uniform && prim[property: "flag"]?.isCustom == true)
        #expect(prim[property: "points"]?.typeName == "point3f[]")
        #expect(read.metadata["timeCodesPerSecond"] == .number("30.0"))
    }

    /// Stages equal up to number spelling and float precision.
    static func expectSame(_ a: USDStage, _ b: USDStage, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(same(.dictionary(a.metadata.mapValues { USDTypedValue(typeName: "", value: $0) }),
                     .dictionary(b.metadata.mapValues { USDTypedValue(typeName: "", value: $0) })), "\(label) metadata",
                sourceLocation: sourceLocation)
        #expect(a.rootPrims.count == b.rootPrims.count, "\(label)", sourceLocation: sourceLocation)
        for (x, y) in zip(a.rootPrims, b.rootPrims) { expectSame(x, y, label, sourceLocation: sourceLocation) }
    }

    static func expectSame(_ a: USDPrim, _ b: USDPrim, _ label: String, sourceLocation: SourceLocation) {
        #expect(a.path == b.path && a.typeName == b.typeName && a.specifier == b.specifier, "\(label) \(b.path)",
                sourceLocation: sourceLocation)
        #expect(same(.dictionary(a.metadata.mapValues { USDTypedValue(typeName: "", value: $0) }),
                     .dictionary(b.metadata.mapValues { USDTypedValue(typeName: "", value: $0) })), "\(label) \(b.path) metadata",
                sourceLocation: sourceLocation)
        #expect(a.properties.map(\.name).sorted() == b.properties.map(\.name).sorted(), "\(label) \(b.path) properties",
                sourceLocation: sourceLocation)
        for property in b.properties {
            guard let other = a[property: property.name] else { continue }
            #expect(other.kind == property.kind && other.typeName == property.typeName && other.isCustom == property.isCustom
                    && other.variability == property.variability, "\(label) \(b.path).\(property.name)", sourceLocation: sourceLocation)
            let values = (other.value, property.value)
            let sameValue: Bool
            switch values {
            case (nil, nil): sameValue = true
            case (let x?, let y?): sameValue = same(x, y) || same(x, .array([y])) || same(.array([x]), y)
            default: sameValue = false
            }
            #expect(sameValue, "\(label) \(b.path).\(property.name) value", sourceLocation: sourceLocation)
            #expect(other.timeSamples.count == property.timeSamples.count
                    && zip(other.timeSamples, property.timeSamples).allSatisfy { $0.time == $1.time && same($0.value, $1.value) },
                    "\(label) \(b.path).\(property.name) samples", sourceLocation: sourceLocation)
            #expect(same(.dictionary(other.metadata.mapValues { USDTypedValue(typeName: "", value: $0) }),
                         .dictionary(property.metadata.mapValues { USDTypedValue(typeName: "", value: $0) })),
                    "\(label) \(b.path).\(property.name) metadata", sourceLocation: sourceLocation)
        }
        #expect(a.children.map(\.name) == b.children.map(\.name), "\(label) \(b.path) children", sourceLocation: sourceLocation)
        for (x, y) in zip(a.children, b.children) { expectSame(x, y, label, sourceLocation: sourceLocation) }
    }

    static func same(_ a: USDValue, _ b: USDValue) -> Bool {
        switch (a, b) {
        case (.number(let x), .number(let y)):
            guard let x = Double(x), let y = Double(y) else { return false }
            return x == y || abs(x - y) <= 1e-6 * max(1, abs(y))
        case (.array(let x), .array(let y)), (.tuple(let x), .tuple(let y)):
            return x.count == y.count && zip(x, y).allSatisfy { same($0, $1) }
        case (.dictionary(let x), .dictionary(let y)):
            return Set(x.keys) == Set(y.keys) && x.allSatisfy { key, value in
                y[key].map { same(value.value, $0.value) && (value.typeName.isEmpty || $0.typeName.isEmpty || value.typeName == $0.typeName) } ?? false
            }
        default: return a == b
        }
    }
}
