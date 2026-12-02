#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Testing
import SceneCore
import SceneFormats
import SceneGraph
@testable import SceneQuickDraw3D

/// Apple's QuickDraw 3D sample code models, in `QUICKDRAW3D_ASSETS` (Tools/fetch-quickdraw3d-assets.sh fetches them
/// there), or when the July 2009 ADC Reference Library sits beside this package or a folder above it. They aren't
/// copied here.
private let adcSampleCode: String? = {
    if let assets = getenv("QUICKDRAW3D_ASSETS") {
        let path = String(cString: assets) + "/ADC-reference-library-2009-july/samplecode"
        return access(path, R_OK) == 0 ? path : nil
    }
    var root = "/" + String(#filePath).split(separator: "/").dropLast(3).joined(separator: "/")
    for _ in 0..<5 {
        let path = root + "/../ADC-reference-library-2009-july/samplecode"
        if access(path, R_OK) == 0 { return path }
        root += "/.."
    }
    return nil
}()

/// The sample projects' models, one of each where several projects ship the same file. The DistanceProxyGroup
/// plug-in's models are left out: everything in them is in a group of the plug-in's own class.
private let adcModels = [
    "BackGround/BackGround/BullClip.b3D",
    "qt3dtween/qt3dtween/RedChair.3dmf",
    "SimpleViewer/SimpleViewer/Banana.b3D",
    "ViewerFrameWorkSample/ViewerFrameWorkSample/Teapot.3dmf",
    "DroneZoneOld/DroneZoneOld/DZAutoDroneExpl.3DMF",
    "DroneZoneOld/DroneZoneOld/DZAutoDroneBurn.3DMF",
    "DroneZoneOld/DroneZoneOld/DZAutoDrone.3DMF",
    "ViewerCallbackSample/ViewerCallbackSample/A Jet.3DMF",
    "CullGroupSample/CullGroupSample/Data/tree.3dmf",
]

private func readFile(_ path: String) -> [UInt8]? {
    guard let file = fopen(path, "rb") else { return nil }
    defer { fclose(file) }
    var bytes: [UInt8] = []
    var buffer = [UInt8](repeating: 0, count: 65536)
    while true {
        let count = fread(&buffer, 1, buffer.count, file)
        if count <= 0 { break }
        bytes += buffer[0..<count]
    }
    return bytes
}

/// With `SCENE_REQUIRE_QUICKDRAW3D_ASSETS=1`, as in CI, missing models fail rather than skip.
@Test(.enabled(if: getenv("SCENE_REQUIRE_QUICKDRAW3D_ASSETS").map { String(cString: $0) } == "1"))
func adcSampleModelsAreThere() {
    #expect(adcSampleCode != nil, "No ADC sample code; Tools/fetch-quickdraw3d-assets.sh fetches it into QUICKDRAW3D_ASSETS")
}

@Suite(.enabled(if: adcSampleCode != nil, "Needs the ADC Reference Library beside this package"))
struct ADCSampleModelTests {

    /// Each model reads as objects, writes back in its encoding and reads the same again, draws through a view, and
    /// decodes as a scene.
    @Test(arguments: adcModels) func readsWritesAndDraws(_ model: String) throws {
        let bytes = try #require(readFile(adcSampleCode! + "/" + model))
        let metafile = try Metafile3D(bytes)
        let objects = try Q3Metafile.read(metafile)
        let written = try Q3Metafile.write(objects, encoding: metafile.encoding)
        #expect(try Q3Metafile.read(written).map(\.leafType) == objects.map(\.leafType))

        let backend = HeadlessRenderBackend()
        let context = Q3BackendDrawContext(backend: backend, width: 64, height: 64)
        let view = Q3View(defaultsFor: context)
        context.dispose()
        try view.startRendering()
        for object in objects where object.isDrawable { try view.submit(object) }
        _ = try view.endRendering()
        let calls = (view.renderer as? Q3InteractiveRenderer)?.frameDrawCalls ?? []
        #expect(!calls.isEmpty)

        let scene = try ThreeDMFDecoder(isStrict: true).decodeScene(bytes)
        var nodes = 0
        scene.rootNode.enumerateHierarchy { _, _ in nodes += 1 }
        print("ADC \(model): \(metafile.encoding), \(objects.count) objects, \(calls.count) draw calls, \(nodes) scene nodes")
    }
}
