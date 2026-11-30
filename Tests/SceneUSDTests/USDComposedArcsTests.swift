import Foundation
@testable import SceneUSD
import Testing

/// Inherits (local and implied), specializes, instancing, layer offsets on sublayers and references, and value clips,
/// against the stage OpenUSD 26.11 composes from the same layers (`generate-composition.py` writes them as USDA and as
/// Crate, and `composition-reference.json`).
@Suite struct USDComposedArcsTests {

    struct Reference: Decodable {
        struct Prim: Decodable {
            struct Attribute: Decodable {
                var `default`: [Value]?
                var times: [String: [Value]?]
            }
            var type: String
            var attributes: [String: Attribute]
        }
        enum Value: Decodable, Equatable {
            case number(Double)
            case text(String)
            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let number = try? container.decode(Double.self) { self = .number(number) } else { self = .text(try container.decode(String.self)) }
            }
        }
        var times: [Double]
        var prims: [String: Prim]
    }

    static let reference = Result { () throws -> Reference in
        let url = try #require(Bundle.module.url(forResource: "composition-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }

    static func stage(_ folder: String) throws -> USDStage {
        let directory = try #require(Bundle.module.url(forResource: folder, withExtension: nil, subdirectory: "Fixtures"))
        return try USDStage(bytes: [UInt8](try Data(contentsOf: directory.appendingPathComponent("root.usd")))) { path in
            [UInt8](try Data(contentsOf: directory.appendingPathComponent(path)))
        }
    }

    static func flat(_ value: USDValue?) -> [Reference.Value]? {
        guard let value else { return nil }
        switch value {
        case .number(let spelling): return Double(spelling).map { [.number($0)] } ?? [.text(spelling)]
        case .string(let text), .asset(let text), .path(let text): return [.text(text)]
        case .boolean(let flag): return [.number(flag ? 1 : 0)]
        case .array(let items), .tuple(let items): return items.flatMap { flat($0) ?? [] }
        case .dictionary, .blocked: return nil
        }
    }

    static func same(_ a: [Reference.Value]?, _ b: [Reference.Value]?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return a.count == b.count && zip(a, b).allSatisfy {
            switch ($0, $1) {
            case (.number(let x), .number(let y)): abs(x - y) <= 1e-9 * max(1, abs(y))
            default: $0 == $1
            }
        }
    }

    @Test(arguments: ["composition-text", "composition-crate"])
    func composedStageMatchesOpenUSD(_ folder: String) throws {
        let reference = try Self.reference.get()
        let stage = try Self.stage(folder)
        var prims: [String: USDPrim] = [:]
        var pending = stage.rootPrims
        while let prim = pending.popLast() {
            prims[prim.path] = prim
            pending += prim.children
        }
        #expect(Set(prims.keys) == Set(reference.prims.keys), "\(folder) prims")
        for (path, expected) in reference.prims {
            let prim = try #require(prims[path], "\(folder) \(path)")
            #expect((prim.typeName ?? "") == expected.type, "\(folder) \(path) type")
            let authored = prim.properties.filter { $0.kind == .attribute && ($0.value != nil || !$0.timeSamples.isEmpty) }
            #expect(Set(authored.map(\.name)) == Set(expected.attributes.keys), "\(folder) \(path) attributes")
            for (name, attribute) in expected.attributes {
                let property = try #require(prim[property: name], "\(folder) \(path).\(name)")
                #expect(Self.same(Self.flat(property.value), attribute.default), "\(folder) \(path).\(name) default")
                for time in reference.times {
                    let ours = Self.flat(USDComposer.value(of: property, at: time))
                    let theirs = attribute.times[String(time)] ?? nil
                    #expect(Self.same(ours, theirs), "\(folder) \(path).\(name) at \(time): \(String(describing: ours)) vs \(String(describing: theirs))")
                }
            }
        }
    }
}
