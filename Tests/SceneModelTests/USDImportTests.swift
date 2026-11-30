import Foundation
import SceneCore
import SceneModel
import Testing

/// USD assets' timing, transform stacks over time and cameras, against Model I/O's loading of the same files.
@Suite struct USDImportTests {

    @Test(arguments: ["hierarchy.usda", "hierarchy.usdc", "hierarchy.usdz", "zup.usda"])
    func timingTransformsAndCamerasMatchModelIO(_ file: String) throws {
        let reference = try DataModelReference.named("usd")
        let asset = try ModelAsset(url: try AssetImportTests.fixture(file))
        #expect([asset.startTime, asset.endTime, asset.frameInterval, Double(asset.count)] == (try reference.values("\(file).asset")))
        #expect([asset.upAxis.x, asset.upAxis.y, asset.upAxis.z] == (try reference.floats("\(file).asset.upAxis")))
        let objects = asset.childObjects(of: ModelObject.self)
        #expect(objects.map { "\($0.path) \(AssetImportTests.className($0))" } == (try reference.text("\(file).objects")))
        for object in objects {
            let label = "\(file).\(object.path)"
            #expect(object.name == (try reference.string(label + ".name")))
            if let transform = object.transform {
                #expect(transform is ModelTransformStack, "\(label)")
                #expect(transform.keyTimes == (try reference.values(label + ".keyTimes")), "\(label)")
                #expect([transform.minimumTime, transform.maximumTime] == (try reference.values(label + ".times")), "\(label)")
                for time in [0, 1, 2] {
                    #expect(close(transform.localTransform(at: Double(time)).columnMajorElements,
                                  try reference.floats(label + ".local.\(time).0")), "\(label) at \(time)")
                }
                #expect(transform.resetsTransform == (try reference.flag(label + ".resetsTransform")), "\(label)")
            } else {
                #expect(reference.records.first { $0.label == label + ".keyTimes" } == nil, "\(label) has a transform")
            }
            for time in [0, 1] {
                #expect(close(ModelTransform.globalTransform(of: object, at: Double(time)).columnMajorElements,
                              try reference.floats(label + ".global.\(time)")), "\(label) global at \(time)")
            }
            if let camera = object as? ModelCamera {
                let values: [Float] = [
                    camera.projection == .orthographic ? 1 : 0, camera.nearVisibilityDistance, camera.farVisibilityDistance,
                    camera.focalLength, camera.focusDistance, camera.fieldOfView, camera.fStop, camera.sensorVerticalAperture,
                    camera.sensorAspect, camera.worldToMetersConversionScale,
                ]
                #expect(close(values, try reference.floats(label + ".camera"), tolerance: 1e-4), "\(label)")
            }
        }
    }
}
