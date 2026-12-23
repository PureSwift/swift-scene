#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneUSD

/// Names for the files a flattened stage's asset paths are of, each relative and safe to give any reader.
final class UsdAssetNames {
    private(set) var places: [String: String] = [:]
    /// Each asset's path as the stage first has it.
    private(set) var authored: [String: String] = [:]
    private var names: [String: String] = [:]

    func name(_ place: String, authored path: String) -> String {
        if let known = names[place] { return known }
        let name = "asset\(names.count)"
        names[place] = name
        places[name] = place
        authored[name] = path
        return name
    }
}

/// A stage as one USDA document, for a reader that doesn't compose stages, with the files its asset paths are of.
@_spi(SceneRealityEngine)
public struct USDStageSource: Sendable {
    public let usda: [UInt8]
    /// Where each asset path in it is: a file's path, or `package.usdz[entry]`.
    public let assets: [String: String]
    /// Each asset path in it, as the stage has it.
    public let authored: [String: String]

    public init(_ stage: USDStage) {
        let names = UsdAssetNames()
        usda = Array(SdfTextWriter.write(stage.data.flattened(sourceComment: false, assets: names)).utf8)
        assets = names.places
        authored = names.authored
    }

    /// The bytes of a file an asset path in it is of.
    public func read(_ asset: String) throws -> [UInt8] {
        let place = assets[asset] ?? asset
        guard let open = place.firstIndex(of: "["), place.hasSuffix("]") else {
            return [UInt8](try Data(contentsOf: URL(fileURLWithPath: place)))
        }
        let entry = String(place[place.index(after: open)..<place.index(before: place.endIndex)])
        let archive = try USDZArchive([UInt8](Data(contentsOf: URL(fileURLWithPath: String(place[..<open])))))
        guard let file = archive[entry] else { throw USDLayerError(errorDescription: "Failed to find '\(place)'.") }
        return Array(file.data)
    }
}

extension USDStage {
    /// Whether they're handles of one stage.
    @_spi(SceneRealityEngine)
    public func isSame(as other: USDStage) -> Bool { data === other.data }
}
