import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

/// Balls under RealityKit 27's default lighting on a Mac, seen from +z, +x, -z, -x, above and below: the linear light
/// before its tones are mapped, at the ball's middle, then about half its radius right, left, up and down.
private let measured: [(name: String, colour: Float, roughness: Float, isMetal: Bool, light: [[Float]])] = [
    ("matte", 0.5, 1, false, [
        [0.515, 0.404, 0.524, 0.597, 0.330],
        [0.178, 0.180, 0.239, 0.229, 0.171],
        [0.226, 0.227, 0.200, 0.242, 0.190],
        [0.317, 0.448, 0.224, 0.448, 0.202],
        [0.502, 0.373, 0.525, 0.301, 0.584],
        [0.194, 0.185, 0.184, 0.176, 0.190],
    ]),
    ("rough metal", 1, 0.6, true, [
        [1.064, 0.500, 0.893, 2.000, 0.518],
        [0.396, 0.350, 0.502, 0.496, 0.419],
        [0.414, 0.502, 0.369, 0.703, 0.414],
        [0.508, 1.097, 0.501, 0.883, 0.438],
        [0.821, 0.508, 0.838, 0.742, 2.310],
        [0.457, 0.403, 0.396, 0.377, 0.467],
    ]),
    ("plain", 0.5, 0.4, false, [
        [0.560, 0.441, 0.572, 0.651, 0.360],
        [0.193, 0.196, 0.261, 0.250, 0.187],
        [0.245, 0.248, 0.219, 0.264, 0.207],
        [0.345, 0.488, 0.244, 0.489, 0.220],
        [0.545, 0.407, 0.573, 0.329, 0.637],
        [0.211, 0.202, 0.201, 0.193, 0.208],
    ]),
]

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

@Suite("The studio lighting views without an environment", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct StudioEnvironmentTests {

    @Test("Balls are lit much as RealityKit lights them, from every side", arguments: measured.indices)
    func balls(_ index: Int) throws {
        let ball = measured[index], size = 129
        let view = ARView(frame: CGRect(x: 0, y: 0, width: size, height: size), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.mapsTones = false
        view.environment.background = .color(.black)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: Material.Color(white: ball.colour == 1 ? 1 : 0.7354, alpha: 1))
        material.roughness = .init(floatLiteral: ball.roughness)
        material.metallic = .init(floatLiteral: ball.isMetal ? 1 : 0)
        if ball.name == "matte" { material.specular = 0.0 }
        let anchor = AnchorEntity(), camera = PerspectiveCamera()
        anchor.addChild(ModelEntity(mesh: .generateSphere(radius: 1), materials: [material]))
        camera.camera.fieldOfViewInDegrees = 2.5
        anchor.addChild(camera)
        view.scene.addAnchor(anchor)
        var errors: [Float] = []
        for (side, from) in [SIMD3<Float>(0, 0, 1), [1, 0, 0], [0, 0, -1], [-1, 0, 0], [0, 1, 0], [0, -1, 0]].enumerated() {
            camera.look(at: .zero, from: from * 50, upVector: abs(from.y) > 0.9 ? [0, 0, -1] : [0, 1, 0], relativeTo: nil)
            let image = try #require(view.renderFrame(atTime: Double(side)))
            for (place, (x, y)) in [(64, 64), (94, 64), (34, 64), (64, 34), (64, 94)].enumerated() {
                let byte = Float(image.pixels[y * image.bytesPerRow + x * 4]) / 255
                let light = byte <= 0.04045 ? byte / 12.92 : pow((byte + 0.055) / 1.055, 2.4)
                // Past white, all that can be told is that it's past.
                errors.append(light / min(ball.light[side][place], 1) - 1)
            }
        }
        #expect(errors.allSatisfy { abs($0) < 0.3 })
        #expect(errors.map(abs).reduce(0, +) / Float(errors.count) < 0.12)
    }

    /// Measured on macOS 27 in views of 400 × 300, 600 × 200 and 200 × 400 points, at two pixels a point, by what a
    /// post-process is given: where a ball starts and ends, and its shade left to right through the middle.
    @Test("A RealityView without a camera sees and lights balls as RealityKit's does", arguments: [
        (width: 800, height: 600, radius: Float(0.5), columns: 266...533, rows: 165...434),
        (800, 600, 0.1, 374...425, 274...325), (1200, 400, 0.5, 510...689, 110...289), (400, 800, 0.5, 21...378, 221...578),
    ])
    func realityView(width: Int, height: Int, radius: Float, columns: ClosedRange<Int>, rows: ClosedRange<Int>) throws {
        func picture(_ material: any SceneReality.Material) throws -> (Int, Int) -> SIMD3<Float> {
            let view = ARView(frame: CGRect(x: 0, y: 0, width: width, height: height), backend: try SDLOffscreenRenderBackend(profile: .core))
            view.environment.background = .color(.black)
            let anchor = AnchorEntity()
            anchor.addChild(ModelEntity(mesh: .generateSphere(radius: radius), materials: [material]))
            view.scene.addAnchor(anchor)
            let image = try #require(view.renderFrame(atTime: 0))
            return { x, y in
                let start = y * image.bytesPerRow + x * 4
                return SIMD3(Float(image.pixels[start]), Float(image.pixels[start + 1]), Float(image.pixels[start + 2]))
            }
        }
        let red = try picture(UnlitMaterial(color: .red)), middle = (x: (columns.lowerBound + columns.upperBound) / 2, y: (rows.lowerBound + rows.upperBound) / 2)
        let across = (0..<width).filter { red($0, middle.y).x > 100 }, down = (0..<height).filter { red(middle.x, $0).x > 100 }
        #expect(abs(across[0] - columns.lowerBound) <= 1 && abs(across[across.count - 1] - columns.upperBound) <= 1, "\(across[0])...\(across[across.count - 1])")
        #expect(abs(down[0] - rows.lowerBound) <= 1 && abs(down[down.count - 1] - rows.upperBound) <= 1, "\(down[0])...\(down[down.count - 1])")
        let shade = red(middle.x, middle.y)
        // It was 200, 35, 20 in Display P3, which is this in sRGB.
        #expect(abs(shade.x - 218) <= 3 && shade.y <= 3 && shade.z <= 3, "\(shade)")
        guard radius == 0.5 else { return }
        let white = try picture(SimpleMaterial(color: .white, roughness: 1.0, isMetallic: false)), reach = Float(columns.upperBound - columns.lowerBound) / 2
        let shades = [-0.9, -0.6, -0.3, 0, 0.3, 0.6, 0.9].map { white(middle.x + Int(reach * $0), middle.y).x }
        #expect(zip(shades, [224, 228, 229, 227, 222, 213, 191]).allSatisfy { abs($0 - $1) <= 12 }, "\(shades)")
    }
}
