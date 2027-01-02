import Foundation
import Testing
import SceneSCN
import SceneCore
import SceneGraph
import SceneSDL
import SDL3Swift

/// Cameras' settings, with what Apple's SceneKit gives for them on macOS 27.
struct SCNCameraTests {

    @Test func defaultsAreSceneKits() {
        let camera = SCNCamera()
        #expect(camera.fieldOfView == 60)
        #expect(abs(camera.focalLength - 20.7846) < 1e-3)
        #expect(camera.sensorHeight == 24)
        #expect(!camera.wantsHDR && camera.wantsExposureAdaptation)
        #expect(camera.averageGray == CGFloat(Float(0.18)) && camera.whitePoint == 1 && camera.exposureOffset == 0)
        #expect(camera.minimumExposure == -15 && camera.maximumExposure == 15)
        #expect(camera.bloomThreshold == 0.5 && camera.bloomIntensity == 0 && camera.bloomBlurRadius == 4)
        #expect(camera.bloomIterationCount == 1 && camera.bloomIterationSpread == 0)
        #expect(camera.vignettingPower == 0 && camera.vignettingIntensity == 1)
        #expect(camera.colorFringeStrength == 0 && camera.colorFringeIntensity == 1)
        #expect(camera.saturation == 1 && camera.contrast == 0)
        #expect(camera.grainIntensity == 0 && camera.grainScale == 1 && !camera.grainIsColored)
        #expect(camera.whiteBalanceTemperature == 0 && camera.whiteBalanceTint == 0)
        #expect(camera.focusDistance == 2.5 && camera.fStop == 5.6 && camera.apertureBladeCount == 6)
        #expect(camera.colorGrading.contents == nil)
        #expect(!camera.sceneGraphCamera.effects.changesFrame)
    }

    @Test func focalLengthAndSensorHeightMakeTheFieldOfView() {
        let camera = SCNCamera()
        camera.focalLength = 50
        #expect(camera.focalLength == 50)
        #expect(abs(camera.fieldOfView - 26.99147) < 1e-4)
        camera.sensorHeight = 36
        #expect(camera.focalLength == 50)
        #expect(abs(camera.fieldOfView - 39.59775) < 1e-4)
        camera.fieldOfView = 40
        #expect(camera.sensorHeight == 36)
        #expect(abs(camera.focalLength - 49.45459) < 1e-3)
        camera.projectionDirection = .horizontal
        #expect(abs(camera.focalLength - 49.45459) < 1e-3)
        let projection = Matrix4x4(camera.projectionTransform(withViewportSize: CGSize(width: 200, height: 100)))
        #expect(abs(projection.columns.0.x - 2.747478) < 1e-4)
        #expect(abs(projection.columns.1.y - 5.494955) < 1e-4)
    }

    @Test func aProjectionThatsSetIsUsedUntilTheLensChanges() {
        let camera = SCNCamera()
        camera.projectionTransform = SCNMatrix4MakeScale(0.25, 0.5, -0.1)
        #expect(Matrix4x4(camera.projectionTransform(withViewportSize: CGSize(width: 200, height: 100))).columns.0.x == 0.25)
        #expect(camera.fieldOfView == 60 && !camera.usesOrthographicProjection)
        let node = SCNNode()
        node.camera = camera
        let scene = SCNScene()
        scene.rootNode.addChildNode(node)
        let uniforms = scene.sceneGraphScene.cameraUniforms(pointOfView: node.sceneGraphNode, aspectRatio: 2)
        #expect(uniforms.projectionMatrix.columns.0.x == 0.25)
        camera.zNear = 2
        #expect(abs(Matrix4x4(camera.projectionTransform).columns.0.x - 1.7320508) < 1e-5)
    }

    @Test func aCopyHasSettingsOfItsOwn() {
        let camera = SCNCamera()
        camera.focalLength = 50
        camera.wantsHDR = true
        camera.fStop = 2
        camera.colorGrading.contents = ImageBuffer(width: 4, height: 2, format: .r8, pixels: [0, 1, 2, 3, 4, 5, 6, 7])
        let copy = camera.copy() as! SCNCamera
        camera.bloomIntensity = 3
        #expect(copy.focalLength == 50 && copy.wantsHDR && copy.fStop == 2 && copy.bloomIntensity == 0)
        #expect(copy.sceneGraphCamera.effects.colorGrading?.width == 4)
        copy.colorGrading.contents = nil
        #expect(copy.sceneGraphCamera.effects.colorGrading == nil && camera.sceneGraphCamera.effects.colorGrading != nil)
    }
}

/// Whether a window can be opened here: not on a headless build machine. SDL's video starts on the main thread.
@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// What cameras do to light, against what Apple's SceneKit draws. Its values are linear, from frames of floats.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct SCNCameraEffectTests {

    /// An sRGB value that's read as some light.
    private func encoded(_ light: Float) -> Float {
        light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055
    }

    private func flat(_ light: SIMD3<Float>, width: CGFloat = 2, height: CGFloat = 2) -> SCNNode {
        let plane = SCNPlane(width: width, height: height)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = SIMD4(encoded(light.x), encoded(light.y), encoded(light.z), 1)
        plane.materials = [material]
        return SCNNode(geometry: plane)
    }

    /// Draws nodes seen by a camera 2 units high, `frames` times.
    private func draw(_ nodes: [SCNNode], size: Int = 64, frames: Int = 1, _ settings: (SCNCamera) -> Void) throws -> ImageBuffer {
        let scene = SCNScene()
        scene.background.contents = SIMD4<Float>(0, 0, 0, 1)
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = 1
        settings(camera)
        let eye = SCNNode()
        eye.camera = camera
        eye.simdPosition = SIMD3(0, 0, 5)
        scene.rootNode.addChildNode(eye)
        for node in nodes { scene.rootNode.addChildNode(node) }
        // Offscreen: a window waits for the display between frames.
        let renderer = SCNRenderer(backend: try SDLOffscreenRenderBackend())
        renderer.scene = scene
        renderer.pointOfView = eye
        for frame in 1..<max(frames, 1) {
            renderer.render(atTime: Double(frame) / 60, viewport: CGRect(x: 0, y: 0, width: size, height: size))
        }
        return try #require(renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size), antialiasingMode: .none))
    }

    private func bytes(_ image: ImageBuffer, _ x: Int, _ y: Int) -> SIMD3<Float> {
        let at = y * image.bytesPerRow + x * 4
        return SIMD3(Float(image.pixels[at]), Float(image.pixels[at + 1]), Float(image.pixels[at + 2]))
    }

    /// What light is written as.
    private func shown(_ light: SIMD3<Float>) -> SIMD3<Float> {
        func one(_ v: Float) -> Float { pow(min(max(v, 0), 1), 1 / 2.2) * 255 }
        return SIMD3(one(light.x), one(light.y), one(light.z))
    }

    private func difference(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z))
    }

    private static func exposed(_ settings: @escaping (SCNCamera) -> Void) -> (SCNCamera) -> Void {
        { camera in
            camera.wantsHDR = true
            camera.wantsExposureAdaptation = false
            settings(camera)
        }
    }

    /// A cube of colours, made from each of its corners' own.
    private static func cube(_ side: Int, _ color: (SIMD3<Float>) -> SIMD3<Float>) -> ImageBuffer {
        var pixels: [UInt8] = []
        for y in 0..<side {
            for x in 0 ..< side * side {
                let c = color(SIMD3(Float(x % side), Float(y), Float(x / side)) / Float(side - 1))
                pixels += [UInt8(c.x * 255 + 0.5), UInt8(c.y * 255 + 0.5), UInt8(c.z * 255 + 0.5), 255]
            }
        }
        return ImageBuffer(width: side * side, height: side, format: .rgba8, pixels: pixels)
    }

    private static func inverted(_ side: Int) -> ImageBuffer { cube(side) { 1 - $0 } }

    private static let swapped = cube(16) { SIMD3($0.z, $0.y, $0.x) }

    @Test func colorsAreSceneKits() throws {
        let cases: [(String, SIMD3<Float>, (SCNCamera) -> Void, SIMD3<Float>)] = [
            ("exposure", SIMD3(0.2, 0.3, 0.1), Self.exposed { $0.exposureOffset = 1 }, SIMD3(0.3999, 0.5996, 0.2)),
            ("average gray", SIMD3(0.2, 0.3, 0.1), Self.exposed { $0.averageGray = 0.36 }, SIMD3(0.3999, 0.5996, 0.2)),
            ("white point", SIMD3(2, 1, 0.5), Self.exposed { $0.whitePoint = 4 }, SIMD3(0.75, 0.5312, 0.3438)),
            ("white point, exposed", SIMD3(0.8, 0.4, 0.1), Self.exposed { $0.whitePoint = 2; $0.exposureOffset = 1 },
             SIMD3(0.8618, 0.5332, 0.1749)),
            ("warm", SIMD3(0.5, 0.4, 0.3), { $0.whiteBalanceTemperature = 1 }, SIMD3(0.5941, 0.3975, 0.2278)),
            ("cool", SIMD3(0.3, 0.4, 0.3), { $0.whiteBalanceTemperature = -1 }, SIMD3(0.1451, 0.4035, 0.483)),
            ("magenta", SIMD3(0.5, 0.4, 0.3), { $0.whiteBalanceTint = 1 }, SIMD3(0.6479, 0.3509, 0.3582)),
            ("green", SIMD3(0.5, 0.4, 0.3), { $0.whiteBalanceTint = -1 }, SIMD3(0.329, 0.4574, 0.2475)),
            ("warm and green", SIMD3(0.5, 0.4, 0.3), { $0.whiteBalanceTemperature = 0.5; $0.whiteBalanceTint = -0.5 },
             SIMD3(0.4615, 0.4264, 0.2383)),
            ("contrast", SIMD3(0.8, 0.4, 0.1), { $0.contrast = 1 }, SIMD3(0.8478, 0.3759, 0.064)),
            ("less contrast", SIMD3(0.8, 0.4, 0.1), { $0.contrast = -0.5 }, SIMD3(0.7758, 0.4119, 0.118)),
            ("no saturation", SIMD3(0.8, 0.4, 0.1), { $0.saturation = 0 }, SIMD3(repeating: 0.4634)),
            ("more saturation", SIMD3(0.6, 0.5, 0.3), { $0.saturation = 1.5 }, SIMD3(0.646, 0.4966, 0.1963)),
            ("contrast, then saturation", SIMD3(0.8, 0.4, 0.1), { $0.saturation = 0.5; $0.contrast = 1 }, SIMD3(0.6509, 0.415, 0.259)),
            ("balance, then white point", SIMD3(1, 0.5, 0.3), Self.exposed { $0.whitePoint = 2; $0.whiteBalanceTemperature = 1 },
             SIMD3(0.686, 0.3704, 0.1927)),
            ("graded", SIMD3(0.8, 0.4, 0.1), { $0.colorGrading.contents = Self.inverted(16) }, SIMD3(0.1799, 0.6069, 0.9263)),
            ("half graded", SIMD3(0.8, 0.4, 0.1), { $0.colorGrading.contents = Self.inverted(16); $0.colorGrading.intensity = 0.5 },
             SIMD3(0.4897, 0.5034, 0.5132)),
            ("graded, channels swapped", SIMD3(0.8, 0.4, 0.1), { $0.colorGrading.contents = Self.swapped }, SIMD3(0.0735, 0.3931, 0.8203)),
            ("graded by a small cube", SIMD3(0.8, 0.4, 0.1), { $0.colorGrading.contents = Self.inverted(4) }, SIMD3(0.1002, 0.6328, 1)),
            ("balance, contrast, graded, saturation", SIMD3(0.8, 0.4, 0.1), {
                $0.colorGrading.contents = Self.inverted(16)
                $0.contrast = 1
                $0.saturation = 0.5
                $0.whiteBalanceTemperature = 1
            }, SIMD3(0.2793, 0.5918, 0.7646)),
            ("bloom", SIMD3(0.6, 0.3, 0.2), Self.exposed { $0.bloomIntensity = 0.5; $0.bloomThreshold = 0.2 }, SIMD3(0.8231, 0.4115, 0.2744)),
            ("bloom, white point", SIMD3(0.5, 0.3, 0.2), Self.exposed {
                $0.bloomIntensity = 0.5
                $0.bloomThreshold = 0.2
                $0.whitePoint = 3
            }, SIMD3(0.5125, 0.3347, 0.2346)),
            ("too dark to bloom", SIMD3(repeating: 0.3), Self.exposed { $0.bloomIntensity = 1 }, SIMD3(repeating: 0.2998)),
            ("bloom twice", SIMD3(repeating: 0.3), Self.exposed {
                $0.bloomIntensity = 0.5
                $0.bloomThreshold = 0.2
                $0.bloomIterationCount = 2
            }, SIMD3(repeating: 0.4799)),
            ("bloom, exposed", SIMD3(0.3, 0.2, 0.1), Self.exposed {
                $0.bloomIntensity = 0.5
                $0.bloomThreshold = 0.2
                $0.exposureOffset = 1
            }, SIMD3(0.8511, 0.5676, 0.2838)),
            ("nothing without HDR", SIMD3(0.6, 0.3, 0.2), { $0.bloomIntensity = 0.5; $0.bloomThreshold = 0.2; $0.exposureOffset = 1 },
             SIMD3(0.6, 0.3, 0.2)),
            ("all", SIMD3(0.5, 0.3, 0.2), Self.exposed {
                $0.bloomIntensity = 0.3
                $0.bloomThreshold = 0.2
                $0.exposureOffset = 0.5
                $0.whitePoint = 2
                $0.contrast = 0.5
                $0.saturation = 0.7
                $0.whiteBalanceTemperature = 0.5
                $0.colorGrading.contents = Self.swapped
                $0.vignettingPower = 1
                $0.vignettingIntensity = 0.5
            }, SIMD3(0.2805, 0.397, 0.6055)),
        ]
        for (name, light, settings, expected) in cases {
            let drawn = bytes(try draw([flat(light)], settings), 32, 32)
            #expect(difference(drawn, shown(expected)) < 2, "\(name): \(drawn), not \(shown(expected))")
        }
    }

    @Test func exposureAdaptsToTheAverageLight() throws {
        /// Twenty times as fast as usual, to end where SceneKit's was after 900 frames.
        func adapt(_ camera: SCNCamera) {
            camera.wantsHDR = true
            camera.exposureAdaptationBrighteningSpeedFactor = 8
            camera.exposureAdaptationDarkeningSpeedFactor = 12
        }
        let cases: [(Float, (SCNCamera) -> Void, Float)] = [
            (1, { _ in }, 0.1802),
            (0.05, { _ in }, 0.1788),
            (0.5, { $0.averageGray = 0.36 }, 0.3601),
            (0.5, { $0.minimumExposure = -1 }, 0.25),
            (0.05, { $0.maximumExposure = 1; $0.exposureOffset = 1 }, 0.2),
        ]
        for (light, settings, expected) in cases {
            let image = try draw([flat(SIMD3(repeating: light))], size: 16, frames: 80) { adapt($0); settings($0) }
            #expect(difference(bytes(image, 8, 8), shown(SIMD3(repeating: expected))) < 2, "\(light): \(bytes(image, 8, 8))")
        }
        // Half a view of light: what's dark counts for more than in an even average.
        let half = flat(SIMD3(repeating: 1), width: 1)
        half.simdPosition = SIMD3(-0.5, 0, 0)
        let image = try draw([half], size: 16, frames: 80, adapt)
        #expect(difference(bytes(image, 2, 8), shown(SIMD3(repeating: 0.4312))) < 2, "\(bytes(image, 2, 8))")
        // At its own pace, SceneKit's shows white as 0.3472 after 60 frames: its first few go more slowly than these.
        let second = try draw([flat(SIMD3(repeating: 1))], size: 16, frames: 60) { $0.wantsHDR = true }
        #expect(difference(bytes(second, 8, 8), shown(SIMD3(repeating: 0.3472))) < 6, "\(bytes(second, 8, 8))")
        // A frame on its own has hardly begun to.
        let first = try draw([flat(SIMD3(repeating: 0.5))], size: 16) { $0.wantsHDR = true }
        #expect(difference(bytes(first, 8, 8), shown(SIMD3(repeating: 0.5))) < 3)
    }

    @Test func bloomSpreadsAsFarAsSceneKits() throws {
        // Two pixels square, and far brighter than white.
        let spot = { self.flat(SIMD3(repeating: 400), width: 4.0 / 64, height: 4.0 / 64) }
        let cases: [(String, (SCNCamera) -> Void, [Float])] = [
            ("once", { $0.bloomIntensity = 1 }, [0.13416, 0.10138, 0.06107, 0.02927, 0.0111, 0.00331, 0.00063, 0, 0]),
            ("twice", { $0.bloomIntensity = 1; $0.bloomIterationCount = 2 },
             [0.22046, 0.17444, 0.11334, 0.06287, 0.02901, 0.01144, 0.00398, 0.00091, 0.0003]),
            ("wider", { $0.bloomIntensity = 4; $0.bloomBlurRadius = 8 },
             [0.15259, 0.14148, 0.12335, 0.10126, 0.07819, 0.05676, 0.03876, 0.02498, 0.01514]),
        ]
        for (name, settings, expected) in cases {
            let image = try draw([spot()], Self.exposed(settings))
            for (step, light) in expected.enumerated() {
                let drawn = pow(bytes(image, 33 + step * 2, 32).x / 255, 2.2)
                #expect(abs(drawn - light) < 0.006, "\(name), \(1 + step * 2) pixels away: \(drawn), not \(light)")
            }
        }
    }

    @Test func vignettingDarkensTheEdges() throws {
        for (power, intensity) in [(1.0, 1.0), (2, 1), (1, 0.5)] {
            let image = try draw([flat(SIMD3(repeating: 1))]) { $0.vignettingPower = power; $0.vignettingIntensity = intensity }
            for x in [0, 8, 16, 32] {
                let u = (Float(x) + 0.5) / 64, v: Float = 32.5 / 64
                let dark = pow(16 * u * (1 - u) * v * (1 - v), Float(power))
                let expected = 1 + (dark - 1) * Float(intensity)
                #expect(difference(bytes(image, x, 32), shown(SIMD3(repeating: expected))) < 2)
            }
        }
    }

    @Test func fringesPartRedAndBlue() throws {
        // Light on the left half: along the top, SceneKit's red ends after 6 pixels and its blue after 58.
        let half = { () -> SCNNode in
            let node = self.flat(SIMD3(repeating: 1), width: 1)
            node.simdPosition = SIMD3(-0.5, 0, 0)
            return node
        }
        let image = try draw([half()]) { $0.colorFringeStrength = 4 }
        func lit(_ channel: Int, row: Int) -> Int { (0..<64).count { bytes(image, $0, row)[channel] > shown(SIMD3(repeating: 0.5)).x } }
        #expect(lit(1, row: 0) == 32 && lit(0, row: 32) == 32 && lit(2, row: 32) == 32)
        #expect(abs(lit(0, row: 0) - 6) <= 1, "\(lit(0, row: 0))")
        #expect(abs(lit(2, row: 0) - 58) <= 1, "\(lit(2, row: 0))")
        // A half of each.
        let faint = try draw([half()]) { $0.colorFringeStrength = 4; $0.colorFringeIntensity = 0.5 }
        #expect(difference(bytes(faint, 26, 0), shown(SIMD3(0.5, 1, 1))) < 2)
        #expect(difference(bytes(faint, 36, 0), shown(SIMD3(0, 0, 0.5))) < 2)
    }

    @Test func grainIsStrongestInTheDark() throws {
        func spread(_ light: Float, _ settings: @escaping (SCNCamera) -> Void = { _ in }) throws -> (mean: Float, deviation: Float, isGray: Bool) {
            let image = try draw([flat(SIMD3(repeating: light))]) { $0.grainIntensity = 1; settings($0) }
            let all = (0 ..< 64 * 64).map { bytes(image, $0 % 64, $0 / 64) }
            let values = all.map { pow($0.x / 255, 2.2) }
            let mean = values.reduce(0, +) / Float(values.count)
            return (mean, (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(values.count)).squareRoot(),
                    all.allSatisfy { $0.x == $0.y && $0.y == $0.z })
        }
        for (light, deviation) in [(Float(0.1), Float(0.016)), (0.25, 0.0293), (0.5, 0.0343)] {
            let grain = try spread(light)
            #expect(abs(grain.mean - light) < 0.005 && abs(grain.deviation - deviation) < deviation * 0.08 && grain.isGray, "\(grain)")
        }
        let white = try spread(1)
        #expect(white.deviation < 0.001)
        let half = try spread(0.5) { $0.grainIntensity = 0.5 }
        #expect(abs(half.deviation - 0.0172) < 0.002)
        #expect(try !spread(0.5) { $0.grainIsColored = true }.isGray)
        let large = try spread(0.5) { $0.grainScale = 4 }
        #expect(abs(large.deviation - 0.0366) < 0.006, "\(large)")
    }

    @Test func aCameraSeesItsCategories() throws {
        let node = flat(SIMD3(repeating: 1))
        node.categoryBitMask = 2
        #expect(bytes(try draw([node]) { $0.categoryBitMask = 1 }, 32, 32) == .zero)
        #expect(bytes(try draw([node]) { $0.categoryBitMask = 3 }, 32, 32) == SIMD3(repeating: 255))
    }
}
