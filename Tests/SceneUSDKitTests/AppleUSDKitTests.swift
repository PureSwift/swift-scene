import Foundation
import SceneUSDKit
import Testing

/// Each scenario in `Scenarios/` against what Apple's USDKit observed running it (`Tools/usdkit-oracle`).
@Suite struct AppleUSDKitTests {
    static func recorded(_ name: String) throws -> [String: String] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/oracle"))
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }

    /// Observations not compared yet, by scenario, as key prefixes with the reason.
    static let pending: [String: [(prefix: String, reason: String)]] = [
        "layers": [
            // Apple's USDKit on macOS 27.0.1 can't read the layer it exports (its value type registry fails).
            ("authoring.export", "Apple's USDKit can't reopen its export on macOS 27.0.1"),
            ("authoring.reopened", "Apple's USDKit can't reopen its export on macOS 27.0.1"),
            // Apple's USDKit on macOS 27.0.1 can't parse USDA with typed values (its value type registry fails), so
            // these record its failure; OpenUSD's Python API is the reference for reading.
            ("import.", "Apple's USDKit can't parse USDA on macOS 27.0.1"),
            ("specs.", "Apple's USDKit can't parse USDA on macOS 27.0.1"),
        ],
        "objects": [
            ("specs.usda.", "Apple's USDKit can't reopen its USDA export on macOS 27.0.1"),
            ("specs.usdc.relocates", "Apple's USDKit drops prim relocates from Crate on macOS 27.0.1"),
        ],
    ]

    #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
    /// Apple's USDKit has no half-precision types where Swift has no `Float16`, and neither has this one.
    static let halfPrecision: [String: [String]] = [
        "values": ["half.", "vec2h.", "vec3h.", "vec4h.", "quath."],
        "objects": ["halves."],
    ]
    #endif

    static func isPending(_ scenario: String, _ key: String) -> Bool {
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        if halfPrecision[scenario]?.contains(where: key.hasPrefix) == true { return true }
        #endif
        if scenario == "schemas" { return !isComparedSchemaKey(key) }
        return pending[scenario]?.contains { key.hasPrefix($0.prefix) } ?? false
    }

    /// Apple's USDKit on macOS 27.0.1 knows schema types but loads no schema definitions (it can't parse the USDA
    /// they're written in), so its prims have no schema-defined properties or built-in API schemas. Schema inheritance
    /// and which API schemas apply are compared with it; the rest with OpenUSD, in `SchemaTests`.
    static func isComparedSchemaKey(_ key: String) -> Bool {
        if key.contains(".isSchema.") { return true }
        let outcomes = SchemaScenarios.apis.map { "apply." + $0.string } + [
            "apply.Mesh", "apply.CollectionAPI:look", "apply.MaterialBindingAPI:look", "apply.Bogus:look", "apply.remove LightAPI",
        ]
        return outcomes.contains(key)
    }

    @Test(arguments: scenarios.map(\.name))
    func observesWhatAppleUSDKitObserves(_ name: String) throws {
        let expected = try Self.recorded(name).filter { !Self.isPending(name, $0.key) }
        let observed = try #require(scenarios.first { $0.name == name }).run().dictionary.filter { !Self.isPending(name, $0.key) }
        #expect(Set(observed.keys) == Set(expected.keys), "\(name): observations")
        for key in expected.keys.sorted() {
            guard let ours = observed[key] else { continue }
            #expect(ours == expected[key], "\(name) \(key): \(ours) vs \(expected[key]!)")
        }
    }

    /// Apple's static value types are invalid on macOS 27.0.1 (its registry fails to set them up), so these are
    /// checked against the named types, as the API means them.
    @Test func staticValueTypesAreTheNamedOnes() {
        typealias ValueType = USDPrim.Attribute.ValueType
        let pairs: [(ValueType, String)] = [
            (.bool, "bool"), (.int32, "int"), (.uint32, "uint"), (.int64, "int64"), (.uint64, "uint64"), (.uchar, "uchar"),
            (.half, "half"), (.float, "float"), (.double, "double"), (.timeCode, "timecode"), (.string, "string"),
            (.token, "token"), (.asset, "asset"), (.pathExpression, "pathExpression"), (.group, "group"),
            (.opaque, "opaque"), (.matrix4d, "matrix4d"), (.frame4d, "frame4d"), (.quatf, "quatf"), (.int3, "int3"),
            (.half2, "half2"), (.float3, "float3"), (.double4, "double4"), (.point3f, "point3f"),
            (.vector3d, "vector3d"), (.normal3h, "normal3h"), (.color4f, "color4f"),
            (.textureCoordinate2f, "texCoord2f"), (.textureCoordinate3d, "texCoord3d"),
        ]
        for (type, name) in pairs { #expect(type == ValueType.type(named: USDToken(name)), "\(name)") }
        #expect(ValueType.invalid == ValueType.type(named: "bogus"))
        #expect(Float.valueType == .float)
        #expect(Int.valueType == .int64)
        #expect(USDValue.Vec3f.valueType == .float3)
        #expect(USDArray<USDValue.Vec3f>.valueType == ValueType.type(named: "float3[]"))
    }
}
