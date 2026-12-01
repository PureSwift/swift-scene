import Foundation
@testable import SceneUSD
import Testing

/// What files from other tools hold, from `hardening/` (`generate-hardening.py`), against what OpenUSD 26.11 draws
/// from it (`hardening-reference.json`), compared as the sample assets are (`USDSampleAssetTests`): purposes,
/// preview, collection and stronger-than-descendants bindings with list-edited collection includes, face subsets,
/// node graph materials, implicit surfaces and a point instancer.
@Suite struct USDHardeningTests {
    @Test func drawsWhatOpenUSDDraws() throws {
        let url = try #require(Bundle.module.url(forResource: "hardening-reference", withExtension: "json", subdirectory: "Fixtures"))
        let reference = try JSONDecoder().decode(USDSampleAssetTests.Reference.self, from: Data(contentsOf: url))
        let path = "hardening/root.usda"
        let expected = try #require(reference.files[path]?.gprims)
        let file = try #require(Bundle.module.url(forResource: "root", withExtension: "usda", subdirectory: "Fixtures/hardening"))
        try USDSampleAssetTests.compare(try USDSampleAssetTests.load(file), with: expected, path)
    }
}
