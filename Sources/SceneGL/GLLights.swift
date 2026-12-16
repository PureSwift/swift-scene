import SceneCore

/// The lights of what's drawn, as the standard program reads them: vectors of four floats, in uniform buffers, whose
/// size doesn't count against what a shader may have of plain uniforms. OpenGL ES 2.0 has none, and reads the lights
/// from plain uniforms, and no images.
final class GLLights {

    /// The most lights with uniform buffers: 1000 vectors of the 1024 that OpenGL 3.3 and OpenGL ES 3.0 all have.
    static let maxLights = 200
    /// The most on OpenGL ES 2.0.
    static let maxPlainLights = 8
    /// Vectors a light takes in each buffer.
    static let vectorsPerLight = 5

    static func maxLights(_ dialect: GLDialect) -> Int { dialect == .openGLES20 ? maxPlainLights : maxLights }

    /// The blocks, by where their buffers are bound.
    private static let blocks = ["Lights", "LightImages"]

    private let gl: GLFunctions
    private var buffers: [GLuint] = []
    /// What the buffers hold.
    private var contents: [[Float]?] = [nil, nil]

    init(gl: GLFunctions) {
        self.gl = gl
    }

    /// Points a program's blocks at the buffers.
    static func connect(_ program: GLuint, _ gl: GLFunctions) {
        guard let blockIndex = gl.getUniformBlockIndex, let bind = gl.uniformBlockBinding else { return }
        for (place, name) in blocks.enumerated() {
            let index = blockIndex(program, name)
            if index != GLConstant.invalidIndex { bind(program, index, GLuint(place)) }
        }
    }

    /// Fills the buffers, where they hold something else, and binds them.
    func set(lights: [Float], images: [Float]) {
        guard let bindBufferBase = gl.bindBufferBase else { return }
        if buffers.isEmpty {
            buffers = [0, 0]
            gl.genBuffers(2, &buffers)
        }
        for (place, values) in [lights, images].enumerated() {
            gl.bindBuffer(GLConstant.uniformBuffer, buffers[place])
            if contents[place] != values {
                // As large as the block, however few the lights.
                let whole = values + [Float](repeating: 0, count: Self.maxLights * Self.vectorsPerLight * 4 - values.count)
                whole.withUnsafeBytes { gl.bufferData(GLConstant.uniformBuffer, $0.count, $0.baseAddress, GLConstant.streamDraw) }
                contents[place] = values
            }
            bindBufferBase(GLConstant.uniformBuffer, GLuint(place), buffers[place])
        }
        gl.bindBuffer(GLConstant.uniformBuffer, 0)
    }

    /// Each light's vectors: its colour and kind; position and falloff; direction and spot curve; attenuation and
    /// shadow map, -1 for none; and the cosines of a spot's inner and outer half angles.
    static func vectors(of lights: [LightInstance], shadow: (LightInstance) -> Int?) -> [Float] {
        var result: [Float] = []
        result.reserveCapacity(lights.count * vectorsPerLight * 4)
        func append(_ v: SIMD3<Float>, _ w: Float) { result += [v.x, v.y, v.z, w] }
        for instance in lights {
            let light = instance.light
            let kind: Float = switch light.kind {
            case .ambient: 0
            case .directional: 1
            case .omni: 2
            case .spot: 3
            }
            var falloff: Float, curve: Float = 0
            var attenuation = SIMD3(light.attenuationStartDistance, light.attenuationEndDistance, light.attenuationFalloffExponent)
            switch light.falloffModel {
            case .legacy: falloff = 0
            case .inverseSquare: falloff = 1
            case .windowed: falloff = 3
            case .reciprocal(let constant, let linear, let quadratic, let spot):
                falloff = 2
                attenuation = SIMD3(constant, linear, quadratic)
                curve = switch spot {
                case .none: 0
                case .linear: 1
                case .exponential: 2
                case .cosine: 3
                case .smoothCubic: 4
                }
            }
            append(light.radiance, kind)
            append(instance.position, falloff)
            append(instance.direction, curve)
            append(attenuation, Float(shadow(instance) ?? -1))
            result += [Elementary.cos(radians(degrees: light.spotInnerAngle) / 2),
                       Elementary.cos(radians(degrees: light.spotOuterAngle) / 2), 0, 0]
        }
        return result
    }

    func releaseResources() {
        if !buffers.isEmpty { gl.deleteBuffers(GLsizei(buffers.count), &buffers) }
        buffers = []
        contents = [nil, nil]
    }
}
