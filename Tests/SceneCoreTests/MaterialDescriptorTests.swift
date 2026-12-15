import Testing
import SceneCore

@Suite struct MaterialDescriptorTests {

    @Test("A surface's layers are kept, compared and taken away, and change only the material they're changed on")
    func layers() {
        var material = MaterialDescriptor()
        #expect(material.layers == nil)
        material.layers = SurfaceLayers()
        let plain = material
        material.layers?.subsurface = 0.5
        #expect(material.layers?.subsurface == 0.5 && plain.layers?.subsurface == 0 && material != plain)
        material.layers?.subsurface = 0
        #expect(material == plain && material.hashValue == plain.hashValue)
        material.layers = nil
        #expect(material.layers == nil && material == MaterialDescriptor())
    }

    @Test("A material doesn't grow by its layers, which readers would pass about on threads with small stacks")
    func size() {
        #expect(MemoryLayout<MaterialDescriptor>.size < 1800, "\(MemoryLayout<MaterialDescriptor>.size), and \(MemoryLayout<SurfaceLayers>.size) of layers")
    }
}
