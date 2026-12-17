import Testing
import SceneCore
@testable import SceneQuickDraw3D

/// Cameras as Quesa computes them, and the submit loop recorded through the headless backend.
@Suite struct ViewTests {

    private func expect(_ a: SIMD3<Float>, _ b: SIMD3<Float>, tolerance: Float = 1e-5, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect((0..<3).allSatisfy { abs(a[$0] - b[$0]) <= tolerance }, "\(a) is not \(b)", sourceLocation: sourceLocation)
    }

    @Test func cameraMatrices() {
        let camera = Q3Camera.viewDefault(aspectRatio: 2)
        // World to view puts the camera at the origin looking down −z.
        expect(camera.worldToView.transform(.zero), Q3Point3D(0, 0, -5))
        expect(camera.worldToView.transform(Q3Point3D(0, 0, 5)), .zero)
        // Quesa's frustum: z 0 at hither, −1 at yon.
        let frustum = camera.viewToFrustum
        expect(frustum.transform(Q3Point3D(0, 0, -0.1)), Q3Point3D(0, 0, 0))
        expect(frustum.transform(Q3Point3D(0, 0, -60)), Q3Point3D(0, 0, -1))
        // The field of view is the smaller dimension's: here the height, 50°.
        let edge = 5 * Float(Elementary.tan(Double(25 * Float.pi / 180)))
        expect(frustum.transform(Q3Point3D(0, edge, -5)), Q3Point3D(0, 1, frustum.transform(Q3Point3D(0, edge, -5)).z))
        expect(frustum.transform(Q3Point3D(2 * edge, 0, -5)), Q3Point3D(1, 0, frustum.transform(Q3Point3D(2 * edge, 0, -5)).z))
        // OpenGL's clip space: −1 at hither, 1 at yon.
        let clip = camera.viewToClip
        #expect(abs(clip.transform(Q3Point3D(0, 0, -0.1)).z + 1) < 1e-5)
        #expect(abs(clip.transform(Q3Point3D(0, 0, -60)).z - 1) < 1e-4)

        // A viewport of the top right quarter fills the frustum with it.
        let quarter = Q3Camera(data: Q3CameraData(placement: Q3CameraPlacement(cameraLocation: Q3Point3D(0, 0, 5)),
                                                  range: Q3CameraRange(hither: 1, yon: 10),
                                                  viewPort: Q3CameraViewPort(origin: Q3Point2D(0, 1), width: 1, height: 1)),
                               projection: .orthographic(left: -1, top: 1, right: 1, bottom: -1))
        expect(quarter.viewToFrustum.transform(Q3Point3D(0.5, 0.5, -1)), Q3Point3D(0, 0, 0))
        expect(quarter.viewToFrustum.transform(Q3Point3D(1, 1, -10)), Q3Point3D(1, 1, -1))

        // A view plane camera looking off its axis: its rectangle fills the frustum.
        let offAxis = Q3Camera(data: Q3CameraData(placement: Q3CameraPlacement(cameraLocation: .zero, pointOfInterest: Q3Point3D(0, 0, -1)),
                                                  range: Q3CameraRange(hither: 0.5, yon: 100)),
                               projection: .viewPlane(viewPlane: 2, halfWidthAtViewPlane: 1, halfHeightAtViewPlane: 0.5,
                                                      centerXOnViewPlane: 3, centerYOnViewPlane: 0))
        let m = offAxis.viewToFrustum
        let left = m.transform(Q3Point3D(2, -0.5, -2)), right = m.transform(Q3Point3D(4, 0.5, -2))
        #expect(abs(left.x + 1) < 1e-5 && abs(left.y + 1) < 1e-5)
        #expect(abs(right.x - 1) < 1e-5 && abs(right.y - 1) < 1e-5)
    }

    /// What Mac OS 9.2.2's QuickDraw 3D returns for a view angle camera: `Q3Camera_GetViewToFrustum` and
    /// `Q3Point3D_To4DTransformArray` with it.
    @Test func thePerspectiveMatrixIsApples() {
        let camera = Q3Camera(data: Q3CameraData(placement: Q3CameraPlacement(cameraLocation: .zero,
                                                                              pointOfInterest: Q3Point3D(0, 0, -1)),
                                                 range: Q3CameraRange(hither: 10, yon: 1900)),
                              projection: .viewAngleAspect(fov: 1.2, aspectRatioXToY: 1.5))
        let m = camera.viewToFrustum
        #expect(abs(m[0, 0] - 0.000512) < 2e-6 && abs(m[1, 1] - 0.000769) < 2e-6)
        #expect(abs(m[2, 2] - 0.000529) < 2e-6 && abs(m[2, 3] + 0.000526) < 2e-6 && abs(m[3, 2] - 0.005291) < 2e-6)
        let point = m.transform(rational: Q3RationalPoint4D(50, 20, -100, 1))
        #expect(abs(point.x - 0.025643) < 1e-5 && abs(point.y - 0.015386) < 1e-5)
        #expect(abs(point.z + 0.047619) < 1e-5 && abs(point.w - 0.052631) < 1e-5)
    }

    /// Mac OS 9.2.2's renderer, removing backfaces, draws a TriMesh's triangle whose normal faces the camera however
    /// it winds, and by its winding only when it has no normal.
    @Test func trianglesAreCulledByTheirNormals() throws {
        // The two halves of a square, listed as a strip would be: the second winds the other way.
        let points = [Q3Point3D(-1, -1, 0), Q3Point3D(1, -1, 0), Q3Point3D(-1, 1, 0), Q3Point3D(1, 1, 0)]
        func windings(normal: Float?) throws -> [Bool] {
            let (view, _) = makeView()
            let normals = normal.map { z in
                [Q3TriMeshAttributeData(attributeType: .normal, values: [.normal(Q3Vector3D(0, 0, z)), .normal(Q3Vector3D(0, 0, z))])]
            } ?? []
            let mesh = Q3TriMesh(Q3TriMeshData(triangles: [SIMD3(0, 1, 2), SIMD3(1, 2, 3)],
                                               triangleAttributeTypes: normals, points: points))
            try view.startRendering()
            try view.submit(Q3Style(.backfacing(.remove)))
            try view.submit(mesh)
            _ = try view.endRendering()
            let calls = (view.renderer as? Q3InteractiveRenderer)?.frameDrawCalls ?? []
            let positions = try #require(calls.first).mesh.positions
            return stride(from: 0, to: positions.count, by: 3).map { i in
                let u = positions[i + 1] - positions[i], v = positions[i + 2] - positions[i]
                return u.x * v.y - u.y * v.x > 0
            }
        }
        #expect(try windings(normal: nil) == [true, false])
        #expect(try windings(normal: 1) == [true, true])
        #expect(try windings(normal: -1) == [false, false])
    }

    private func makeView() -> (Q3View, HeadlessRenderBackend) {
        let backend = HeadlessRenderBackend()
        let context = Q3BackendDrawContext(backend: backend, width: 200, height: 100)
        let view = Q3View(defaultsFor: context)
        context.dispose()
        return (view, backend)
    }

    @Test func viewsNeedACameraRendererAndContext() throws {
        let view = Q3View()
        #expect(throws: Q3Error.drawContextNotSet) { try view.startRendering() }
        view.drawContext = Q3BackendDrawContext(backend: HeadlessRenderBackend(), width: 10, height: 10)
        #expect(throws: Q3Error.rendererNotSet) { try view.startRendering() }
        view.renderer = Q3InteractiveRenderer()
        #expect(throws: Q3Error.cameraNotSet) { try view.startRendering() }
        #expect(throws: Q3Error.viewNotStarted) { try view.submit(Q3Style(.fill(.edges))) }
    }

    @Test func submitLoopDrawsThroughTheBackend() throws {
        let (view, backend) = makeView()
        let camera = try #require(view.camera)
        let box = Q3Box(Q3BoxData(origin: Q3Point3D(-0.5, -0.5, -0.5), orientation: Q3Vector3D(0, 1, 0),
                                  majorAxis: Q3Vector3D(0, 0, 1), minorAxis: Q3Vector3D(1, 0, 0)),
                        attributeSet: Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))]))
        let group = Q3DisplayGroup()
        try group.add(Q3Transform(.translate(Q3Vector3D(0, 1, 0))))
        try group.add(Q3Transform(.scale(Q3Vector3D(2, 2, 2))))
        try group.add(box)

        try view.startRendering()
        #expect(throws: Q3Error.renderingIsActive) { try view.startRendering() }
        try view.submit(group)
        // The group pushed and popped: its transforms are gone.
        #expect(try view.localToWorldMatrixState() == .identity)
        try view.submit(Q3IlluminationShader(.phong))
        try view.submit(group)
        #expect(try view.endRendering() == .done)

        let frame = try #require(backend.lastFrame)
        guard case .setCamera(let uniforms) = frame.commands.first else {
            Issue.record("The frame doesn't start with the camera")
            return
        }
        #expect(uniforms.viewMatrix == camera.worldToView.engineMatrix)
        guard case .setLights(let lights) = frame.commands[1] else {
            Issue.record("No lights")
            return
        }
        #expect(lights.count == 2)
        #expect(lights[0].light.kind == .ambient && abs(lights[0].light.intensity - 100) < 1e-3)
        expect(lights[1].direction, Q3Math.normalize(Q3Vector3D(-1, 0, -1)))
        let draws = frame.drawCalls
        #expect(draws.count == 2)
        // The scale applies first, then the translation.
        let world = draws[0].worldTransform
        expect(world.transformPoint(Q3Point3D(0.5, 0.5, 0.5)), Q3Point3D(1, 2, 1))
        // Unlit before the Phong shader, lit after; the box's red is in its vertex colours.
        #expect(draws[0].material.lightingModel == .unlit && draws[1].material.lightingModel == .blinn)
        let colors = try #require(draws[1].mesh.stream(.color))
        #expect(Array(colors[0]) == [1, 0, 0, 1])
        #expect(draws[1].mesh.vertexCount == 36)
        // QuickDraw 3D's default specular control, 4, as Quesa's exponent.
        #expect(abs(draws[1].material.shininess * 128 - (128 - 2560 / 24)) < 1e-4)
        // The second frame draws from the cache: the same meshes.
        try view.startRendering()
        try view.submit(Q3IlluminationShader(.phong))
        try view.submit(group)
        try view.endRendering()
        #expect(backend.lastFrame?.drawCalls.first?.meshKey == draws[1].meshKey)
    }

    @Test func stateStackAndStyles() throws {
        let (view, backend) = makeView()
        let triangle = Q3Triangle(Q3TriangleData(Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(0, 1, 0)))
        try view.startRendering()
        try view.submit(Q3StateOperator(.push))
        try view.submit(Q3Style(.backfacing(.remove)))
        try view.submit(Q3Style(.orientation(.clockwise)))
        try view.submit(Q3Style(.fill(.edges)))
        try view.submit(Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 0, 1)), .transparencyColor(Q3ColorRGB(0.5, 0.5, 0.5))]))
        try view.submit(triangle)
        try view.submit(Q3StateOperator(.pop))
        try view.submit(triangle)
        #expect(throws: Q3Error.stateUnavailable) { try view.pop() }
        try view.endRendering()
        let draws = try #require(backend.lastFrame).drawCalls
        #expect(draws.count == 2)
        // Opaque first; the transparent edges after.
        let opaque = draws[0], transparent = draws[1]
        #expect(opaque.material.isDoubleSided && opaque.submesh.primitive == .triangles)
        #expect(transparent.submesh.primitive == .lines && transparent.mesh.vertexCount == 6)
        #expect(transparent.material.cullMode == .back && !transparent.material.isDoubleSided)
        #expect(transparent.material.alphaMode == .blend && !transparent.material.writesToDepthBuffer)
        #expect(Array(try #require(transparent.mesh.stream(.color))[0]) == [0, 0, 1, 0.5])
        // A clockwise triangle is wound the other way for the engine.
        #expect(opaque.mesh.positions[1] == Q3Point3D(1, 0, 0))
        let clockwise = Q3DrawBuilder(state: { var s = Q3ViewState(); s.orientation = .clockwise; return s }(), geometrySet: nil)
            .build(triangle.decompose(Q3DecompositionContext()))
        #expect(clockwise[0].mesh.positions[1] == Q3Point3D(0, 1, 0))
    }

    @Test func displayGroupFlagsAndCulling() throws {
        let (view, backend) = makeView()
        let point = Q3Point(Q3PointData(point: .zero))
        let hidden = Q3DisplayGroup()
        try hidden.add(point)
        hidden.state.remove(.isDrawn)
        let culled = Q3DisplayGroup()
        try culled.add(point)
        culled.boundingBox = Q3BoundingBox(min: Q3Point3D(100, 100, 100), max: Q3Point3D(101, 101, 101))
        let inline = Q3DisplayGroup()
        inline.state.insert(.isInline)
        try inline.add(Q3Transform(.translate(Q3Vector3D(1, 0, 0))))
        try view.startRendering()
        try view.submit(hidden)
        try view.submit(culled)
        try view.submit(inline)
        // An inline group's state stays after it.
        #expect(try view.localToWorldMatrixState() == .translation(Q3Vector3D(1, 0, 0)))
        try view.endRendering()
        #expect(backend.lastFrame?.drawCalls.isEmpty == true)
    }

    @Test func boundingBoxLoop() throws {
        let (view, _) = makeView()
        let group = Q3DisplayGroup()
        try group.add(Q3Transform(.translate(Q3Vector3D(10, 0, 0))))
        try group.add(Q3Box(Q3BoxData()))
        try view.startBoundingBox()
        try view.submit(group)
        let box = try #require(try view.endBoundingBox())
        #expect(box.min == Q3Point3D(10, 0, 0) && box.max == Q3Point3D(11, 1, 1))
        #expect(throws: Q3Error.boundsNotStarted) { try view.endBoundingBox() }
    }

    @Test func texturedSurfaces() throws {
        let (view, backend) = makeView()
        // A 2×1 ARGB pixmap: opaque red, half-transparent blue.
        let pixmap = Q3StoragePixmap(image: [255, 255, 0, 0, 128, 0, 0, 255], width: 2, height: 1, rowBytes: 8, pixelType: .argb32)
        let texture = Q3PixmapTexture(pixmap)
        #expect(texture.imageBuffer.pixels == [255, 0, 0, 255, 0, 0, 255, 128])
        let shader = Q3TextureShader(texture: texture)
        shader.uBoundary = .clamp
        let vertices = [Q3Param2D(0, 0), Q3Param2D(1, 0), Q3Param2D(0, 1)].enumerated().map { i, uv in
            Q3Vertex3D(Q3Point3D(uv.x, uv.y, 0), attributeSet: Q3AttributeSet([.shadingUV(uv), .diffuseColor(Q3ColorRGB(0, 1, 0))]))
        }
        let triangle = Q3Triangle(Q3TriangleData(vertices[0], vertices[1], vertices[2]))
        try view.startRendering()
        try view.submit(Q3IlluminationShader(.lambert))
        try view.submit(shader)
        try view.submit(triangle)
        try view.endRendering()
        let draw = try #require(backend.lastFrame?.drawCalls.first)
        guard case .texture(.image(let image)) = draw.material.diffuse.contents else {
            Issue.record("No texture")
            return
        }
        #expect(image.width == 2)
        #expect(draw.material.diffuse.sampler.wrapS == .clamp && draw.material.diffuse.sampler.wrapT == .repeat)
        // The texture takes the vertex colour's place, and its alpha makes it transparent.
        #expect(Array(try #require(draw.mesh.stream(.color))[0]) == [1, 1, 1, 1])
        #expect(draw.material.alphaMode == .blend)
        // QuickDraw 3D's v runs up; the engine's down.
        #expect(Array(try #require(draw.mesh.stream(.textureCoordinate(0)))[2]) == [0, 0])
    }

    @Test func lightsAttenuateAndFallOffAsQuesa() throws {
        let spot = Q3Light(.spot(location: Q3Point3D(0, 5, 0), direction: Q3Vector3D(0, -1, 0), hotAngle: 0.2, outerAngle: 0.4,
                                 fallOff: .cosine, attenuation: .inverseDistance, castsShadows: false))
        let instance = try #require(Q3InteractiveRenderer.lightInstance(spot))
        #expect(instance.light.falloffModel == .reciprocal(constant: 0, linear: 1, quadratic: 0, spot: .cosine))
        // Half-angles in radians become whole cones in degrees.
        #expect(abs(instance.light.spotOuterAngle - 0.8 * 180 / .pi) < 1e-4)
        let point = Q3Light(.point(location: .zero, attenuation: .inverseDistanceSquared, castsShadows: false))
        #expect(Q3InteractiveRenderer.lightInstance(point)?.light.falloffModel == .reciprocal(constant: 0, linear: 0, quadratic: 1, spot: .none))
        let off = Q3Light(.point(location: .zero, attenuation: .none, castsShadows: false), data: Q3LightData(isOn: false))
        #expect(Q3InteractiveRenderer.lightInstance(off) == nil)
    }

    @Test func fogIsAFragmentModifierTheDrawsDependOn() {
        var material = MaterialDescriptor()
        Q3DrawBuilder.applyFog(Q3FogStyle(isOn: false), to: &material)
        Q3DrawBuilder.applyFog(Q3FogStyle(isOn: true, mode: .alpha), to: &material)
        #expect(material.shaderModifiers.isEmpty)
        Q3DrawBuilder.applyFog(Q3FogStyle(isOn: true, mode: .exponential, density: 0.25), to: &material)
        #expect(material.shaderModifiers[.fragment] == Q3DrawBuilder.fogModifier(.exponential))
        #expect(material.shaderUniforms["q3FogRange"] == .vector3(SIMD3(0, 1, 0.25)))
        // A fog style isn't translucent.
        #expect(!material.isTranslucent)
    }

    @Test func theWireFrameRendererDrawsLinesUnlit() throws {
        let renderer = try Q3Renderer.new(ofType: .wireFrameRenderer)
        #expect(renderer is Q3WireFrameRenderer && renderer.leafType == .wireFrameRenderer)
        #expect(try renderer.duplicate() is Q3WireFrameRenderer)

        let (view, backend) = makeView()
        view.renderer = renderer
        renderer.dispose()
        let box = Q3Box(Q3BoxData(origin: Q3Point3D(-0.5, -0.5, -0.5), orientation: Q3Vector3D(0, 1, 0),
                                  majorAxis: Q3Vector3D(0, 0, 1), minorAxis: Q3Vector3D(1, 0, 0)),
                        attributeSet: Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))]))
        let point = Q3Point(Q3PointData(point: Q3Point3D(0, 0, 2)))
        try view.startRendering()
        // The Phong shader and the lights are ignored.
        try view.submit(Q3IlluminationShader(.phong))
        try view.submit(box)
        try view.submit(point)
        try view.submit(Q3Style(.fill(.points)))
        try view.submit(box)
        try view.endRendering()

        let frame = try #require(backend.lastFrame)
        guard case .setLights(let lights) = frame.commands[1] else {
            Issue.record("No lights")
            return
        }
        #expect(lights.isEmpty)
        let draws = frame.drawCalls
        try #require(draws.count == 3)
        #expect(draws.allSatisfy { $0.material.lightingModel == .unlit })
        let primitives = draws.map { $0.mesh.submeshes[$0.submeshIndex].primitive }
        #expect(primitives == [.lines, .points, .points])
        // Each of the box's 12 triangles as three lines, in its diffuse colour.
        #expect(draws[0].mesh.vertexCount == 12 * 6)
        let colors = try #require(draws[0].mesh.stream(.color))
        #expect(Array(colors[0]) == [1, 0, 0, 1])
        #expect((view.renderer as? Q3WireFrameRenderer)?.frameDrawCalls.count == 3)
    }
}
