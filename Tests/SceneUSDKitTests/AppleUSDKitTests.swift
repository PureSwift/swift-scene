import Foundation
import SceneUSDKit
import Testing

/// Each scenario in `Scenarios/` against what Apple's USDKit observed running it (`Tools/usdkit-oracle`).
@Suite struct AppleUSDKitTests {
    static func recorded(_ name: String) throws -> [String: String] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/oracle"))
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }

    /// Observations not compared yet, by scenario, by key, with the reason.
    static let pending: [String: [(key: String, reason: String)]] = [
        "objects": [("specs.usdc.relocates", "Apple's USDKit drops prim relocates from Crate on macOS 27.0.1")],
        // Apple's schemas describe each type of prim in a line of its custom data, `userDocBrief`, which OpenUSD 26.11's
        // registry, where these come from, doesn't.
        "metadata": ["read./Asset", "read./Mesh", "read./Ref", "read./World", "read.object(/Ref)"].flatMap { object in
            [".all", ".customData", ".has.customData", ".hasCustomData"].map { (object + $0, "Apple's schemas describe their prims") }
        } + ["write./World", "write.object(/Ref)"].map { ($0 + ".customData.afterClearKey", "Apple's schemas describe their prims") },
    ]

    /// Collections' `mode` is newer than the OpenUSD in macOS 27.0.1.
    static func withoutNewerProperties(_ value: String) -> String {
        guard value.hasPrefix("[") else { return value }
        return value.replacingOccurrences(of: #""collection:[A-Za-z]+:mode"(, )?"#, with: "", options: .regularExpression)
    }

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
        return pending[scenario]?.contains { $0.key == key } ?? false
    }

    @Test(arguments: scenarios.map(\.name))
    func observesWhatAppleUSDKitObserves(_ name: String) throws {
        let expected = try Self.recorded(name).filter { !Self.isPending(name, $0.key) }
        let observed = try #require(scenarios.first { $0.name == name }).run().dictionary.filter { !Self.isPending(name, $0.key) }
        #expect(Set(observed.keys) == Set(expected.keys), "\(name): observations")
        for key in expected.keys.sorted() {
            guard let ours = observed[key].map({ name == "schemas" ? Self.withoutNewerProperties($0) : $0 }) else { continue }
            #expect(ours == expected[key], "\(name) \(key): \(ours) vs \(expected[key]!)")
        }
    }

    /// Static value types are those of the same names.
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
