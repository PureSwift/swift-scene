import SceneCore
import Testing
@testable import SceneQuickDraw3D

/// The object system's contract, as Apple's "Object Concepts", "Attribute Objects" and "Group Objects" state it.
@Suite struct ObjectTests {

    @Test func typesWalkTheClassTree() {
        let triangle = Q3Triangle(Q3TriangleData(Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(0, 1, 0)))
        #expect(triangle.leafType == .triangle)
        #expect(triangle.type == .shared)
        #expect(triangle.isType(.geometry) && triangle.isType(.shape) && !triangle.isType(.group))
        #expect(triangle.isDrawable)
        #expect(Q3Style(.fill(.edges)).leafType == .fillStyle)
        #expect(Q3Transform(.reset).leafType == .resetTransform)
        #expect(Q3IlluminationShader(.phong).isType(.phongIllumination))
        #expect(Q3Light(.ambient).leafType == .ambientLight)
        #expect(Q3ObjectType.triMesh.description == "'tmsh'")
        #expect(Q3ObjectType.triMesh.rawValue == 0x746D_7368)
    }

    @Test func referenceCounts() throws {
        let set = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        #expect(set.referenceCount == 1 && !set.isReferenced)
        let box = Q3Box(Q3BoxData(), attributeSet: set)
        #expect(set.referenceCount == 2)
        let group = Q3DisplayGroup()
        try group.add(box)
        try group.add(box)
        // Each insertion holds a reference.
        #expect(box.referenceCount == 3)
        box.dispose()
        #expect(box.referenceCount == 2)
        // Disposing the group releases what it holds, and then the box its set.
        #expect(group.dispose())
        #expect(box.referenceCount == 0)
        #expect(set.referenceCount == 1)
        // Replacing a held object releases the old one.
        let view = Q3View()
        let first = Q3InteractiveRenderer(), second = Q3GenericRenderer()
        view.renderer = first
        #expect(first.referenceCount == 2)
        view.renderer = second
        #expect(first.referenceCount == 1 && second.referenceCount == 2)
    }

    @Test func editIndexChangesWithTheObject() {
        let light = Q3Light(.ambient)
        let before = light.editIndex
        light.data.brightness = 0.5
        #expect(light.editIndex != before)
        let set = Q3AttributeSet()
        let index = set.editIndex
        set.add(.specularControl(10))
        #expect(set.editIndex != index)
    }

    @Test func attributeSetsInherit() {
        let parent = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0)), .specularControl(8)])
        let child = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 1, 0)), .normal(Q3Vector3D(0, 0, 1))])
        let result = child.inheriting(from: parent)
        #expect(result.diffuseColor == Q3ColorRGB(0, 1, 0))
        #expect(result.contains(.specularControl) && result.contains(.normal))
        #expect(result.types == [.normal, .diffuseColor, .specularControl])
        // Adding replaces, clearing removes.
        child.add(.diffuseColor(Q3ColorRGB(0, 0, 1)))
        #expect(child.diffuseColor == Q3ColorRGB(0, 0, 1))
        child.clear(.diffuseColor)
        #expect(!child.contains(.diffuseColor))
        // A surface shader attribute holds its shader.
        let shader = Q3TextureShader(texture: Q3PixmapTexture(Q3StoragePixmap(image: [0, 0, 0, 0], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)))
        child.add(.surfaceShader(shader))
        #expect(shader.referenceCount == 2)
        child.empty()
        #expect(shader.referenceCount == 1)
    }

    @Test func duplicatesAreDeep() throws {
        let vertexSet = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        let triangle = Q3Triangle(Q3TriangleData(Q3Vertex3D(.zero, attributeSet: vertexSet), Q3Vertex3D(Q3Point3D(1, 0, 0)),
                                                 Q3Vertex3D(Q3Point3D(0, 1, 0))))
        let copy = try #require(try triangle.duplicate() as? Q3Triangle)
        #expect(copy.referenceCount == 1)
        #expect(copy.data.vertices[0].attributeSet !== vertexSet)
        #expect(copy.data.vertices[0].attributeSet?.diffuseColor == Q3ColorRGB(1, 0, 0))
        #expect(copy.data.vertices[0].attributeSet?.referenceCount == 1)
        #expect(vertexSet.referenceCount == 2)
        // Views and draw contexts can't be.
        #expect(throws: Q3Error.invalidObjectClass) { try Q3View().duplicate() }
    }

    @Test func orderedDisplayGroupsSortByType() throws {
        let group = Q3OrderedDisplayGroup()
        let geometry = Q3Point(Q3PointData(point: .zero))
        let style = Q3Style(.backfacing(.remove))
        let transform = Q3Transform(.translate(Q3Vector3D(1, 0, 0)))
        let set = Q3AttributeSet()
        let shader = Q3IlluminationShader(.lambert)
        for object: Q3SharedObject in [geometry, style, shader, set, transform] { try group.add(object) }
        #expect(group.objects.map { ObjectIdentifier($0) } == [transform, style, set, shader, geometry].map { ObjectIdentifier($0) })
        #expect(group.count(ofType: .style) == 1)
        group.empty(ofType: .geometry)
        #expect(group.objects.count == 4)
        // A light group takes only lights.
        #expect(throws: Q3Error.invalidObjectType) { try Q3LightGroup().add(geometry) }
    }

    @Test func transformMatrices() {
        let rotate = Q3Transform(.rotateAboutPoint(axis: .z, radians: .pi / 2, about: Q3Point3D(1, 0, 0)))
        let p = rotate.matrix.transform(Q3Point3D(2, 0, 0))
        #expect(abs(p.x - 1) < 1e-6 && abs(p.y - 1) < 1e-6)
        let axis = Q3Transform(.rotateAboutAxis(origin: .zero, orientation: Q3Vector3D(0, 0, 2), radians: .pi / 2))
        let q = axis.matrix.transform(Q3Point3D(1, 0, 0))
        #expect(abs(q.x) < 1e-6 && abs(q.y - 1) < 1e-6)
        #expect(Q3Transform(.reset).matrix == .identity)
    }

    /// A mipmap texture over a storage reads the storage's bytes, so a change to the storage shows in the texture.
    @Test func mipmapTexturesReadTheirStorage() {
        let storage = Q3MemoryStorage([1, 2, 3, 4])
        let texture = Q3MipmapTexture(storage: storage, useMipmapping: false, pixelType: .argb32,
                                      mipmaps: [.init(width: 1, height: 1, rowBytes: 4, offset: 0)])
        #expect(storage.isReferenced && texture.image == [1, 2, 3, 4])
        let edit = texture.imageEditIndex
        storage.set([5, 6, 7, 8])
        #expect(texture.image == [5, 6, 7, 8] && texture.imageEditIndex != edit)

        // A texture made from bytes hands out a storage over them, and reads from it after.
        let own = Q3MipmapTexture(image: [9, 9, 9, 9], useMipmapping: false, pixelType: .argb32,
                                  mipmaps: [.init(width: 1, height: 1, rowBytes: 4, offset: 0)])
        let made = own.imageStorage()
        #expect(own.storage === made && own.imageStorage() === made)
        (made as? Q3MemoryStorage)?.set([0, 0, 0, 0])
        #expect(own.image == [0, 0, 0, 0])

        // Its copy keeps the bytes, not the storage; setting its image lets the storage go.
        let copy = (try? own.duplicate()) as? Q3MipmapTexture
        #expect(copy?.storage == nil && copy?.image == [0, 0, 0, 0])
        texture.image = [1, 1, 1, 1]
        #expect(texture.storage == nil && !storage.isReferenced)
    }

    /// A pixmap texture over a storage reads the storage's bytes, as a mipmap texture does.
    @Test func pixmapTexturesReadTheirStorage() {
        let layout = Q3StoragePixmap(image: [], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)
        let storage = Q3MemoryStorage([255, 10, 20, 30])
        let texture = Q3PixmapTexture(layout, storage: storage)
        #expect(storage.isReferenced && texture.pixmap.image == [255, 10, 20, 30])
        #expect(texture.imageBuffer.pixels == [10, 20, 30, 255])
        let edit = texture.imageEditIndex
        storage.set([255, 40, 50, 60])
        #expect(texture.imageEditIndex != edit && texture.imageBuffer.pixels == [40, 50, 60, 255])

        // Setting the storage it has, after its other holder lets go, keeps it.
        storage.dispose()
        texture.setPixmap(layout, storage: storage)
        #expect(texture.storage === storage && texture.pixmap.image == [255, 40, 50, 60])

        // Its copy keeps the bytes; setting its pixmap keeps the bytes it's given and lets the storage go.
        let copy = (try? texture.duplicate()) as? Q3PixmapTexture
        #expect(copy?.storage == nil && copy?.pixmap.image == [255, 40, 50, 60])
        storage.addReference()
        texture.pixmap = Q3StoragePixmap(image: [255, 0, 0, 0], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)
        #expect(texture.storage == nil && !storage.isReferenced)

        // A texture made from bytes hands out a storage over them, and reads from it after.
        let made = texture.imageStorage()
        #expect(texture.storage === made && texture.imageStorage() === made && texture.pixmap.image == [255, 0, 0, 0])
    }

    /// A pixmap marker over a storage holds a reference to it and reads its bytes; a copy holds the bytes.
    @Test func pixmapMarkersHoldTheirStorage() throws {
        let layout = Q3StoragePixmap(image: [], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)
        let storage = Q3MemoryStorage([255, 1, 2, 3])
        let marker = Q3PixmapMarker(Q3PixmapMarkerData(position: .zero, pixmap: layout, storage: storage))
        #expect(storage.isReferenced && marker.data.pixmap.image == [255, 1, 2, 3])
        storage.set([255, 4, 5, 6])
        #expect(marker.data.pixmap.image == [255, 4, 5, 6])

        let copy = try #require(try marker.duplicate() as? Q3PixmapMarker)
        #expect(copy.data.storage == nil && copy.data.pixmap.image == [255, 4, 5, 6])
        copy.dispose()
        #expect(storage.isReferenced)

        marker.data.pixmap = Q3StoragePixmap(image: [255, 7, 8, 9], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)
        #expect(!storage.isReferenced && marker.data.pixmap.image == [255, 7, 8, 9])
        let made = marker.imageStorage()
        #expect(marker.data.storage === made && made.isReferenced == false && marker.data.pixmap.image == [255, 7, 8, 9])
        marker.dispose()
    }
}
