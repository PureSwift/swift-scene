import SceneCore

/// Draws recorded frames with OpenGL 3.3 Core, OpenGL ES 3.0 or OpenGL ES 2.0 in whatever context is current.
///
/// Meshes with a key are kept in vertex arrays and buffers until their revision changes or they go unused for a
/// while; immediate meshes are uploaded into a scratch buffer each time they are drawn. The renderer knows nothing
/// of windows: any host that makes a context current and can look up its functions can use it.
///
/// OpenGL ES 2.0 draws what its GLSL ES 1.00 can (``GLDialect/openGLES20``): without vertex array objects, attributes
/// are set at each draw; 32-bit indices need OES_element_index_uint, or are made 16-bit, or drawn without indices;
/// textures whose sides aren't powers of two have no mipmaps and clamp at their edges, without OES_texture_npot; float
/// textures are made 8-bit. Post-processing, environment reflections and backgrounds, and shader modifiers are left
/// out.
public final class OpenGLRenderer {

    /// How much of a material's shading is drawn.
    public enum Shading: Hashable, Sendable {
        /// All that the context's OpenGL can, worked out at each pixel.
        case full
        /// What short programs without branches can, for old graphics hardware: lights worked out at the vertices,
        /// ambient, diffuse and, for Blinn and Phong, Blinn's highlights; one texture, the diffuse one; vertex colours,
        /// emission and opacity; and a fragment modifier, which can read `_output.color`, `v_worldPosition`,
        /// `u_cameraPosition` and its arguments. Physically based surfaces are matte. Eight lights, or fewer when several
        /// are spots. No shadows, environments, tone curves, projected images, clips or other modifiers.
        case simple
    }

    /// How much of a material's shading is drawn.
    public let shading: Shading

    /// Draws polygons as outlines, with an indexed-line fallback on OpenGL ES.
    public var isWireframe = false

    /// Resolves a texture that isn't already an image in memory, such as a path; nil draws it untextured.
    public var textureLoader: ((TextureSource) -> ImageBuffer?)?

    /// The context's vendor, renderer and version strings.
    public let vendor: String
    public let renderer: String
    public let version: String

    /// Which OpenGL the context is.
    public let dialect: GLDialect

    /// Whether the context is OpenGL ES.
    public var isES: Bool { dialect.isES }

    /// Whether a draw that isn't anti-aliased can go without a multisampled target's samples. OpenGL ES has no switch
    /// for it, and Apple's software renderer, which a Mac without a GPU draws with, ignores OpenGL's: there they
    /// smooth every draw.
    public var canDrawAliased: Bool { !isES && renderer != "Apple Software Renderer" }

    let gl: GLFunctions

    /// What an OpenGL ES 2.0 context has beyond its core: `dFdx` and `dFdy` in fragment shaders, 32-bit indices, and
    /// mipmaps and repeating for textures of any size. Each is part of OpenGL 3.3 and OpenGL ES 3.0.
    private let hasDerivatives: Bool
    private let hasElementIndexUint: Bool
    private let hasNonPowerOfTwoTextures: Bool

    /// A linked program and its uniform locations: the one without shader modifiers, or one per distinct set.
    private final class Program {
        let name: GLuint
        let modifiers: GLShaders.Modifiers
        let loans: [GLShaders.Loan]
        var uniformLocations: [String: GLint] = [:]
        /// The frame state its uniforms were last set from, with simple shading.
        var frameState = -1
        init(name: GLuint, modifiers: GLShaders.Modifiers, loans: [GLShaders.Loan] = []) {
            self.name = name
            self.modifiers = modifiers
            self.loans = loans
        }
    }
    private let standardProgram: Program
    /// What programs differ by: a material's modifiers, and its rarer textures.
    private struct ProgramKey: Hashable {
        var modifiers: [ShaderModifierEntryPoint: String]
        var loans: [GLShaders.Loan]
    }
    private var modifiedPrograms: [ProgramKey: Program] = [:]
    private var program: Program
    private var simplePrograms: [GLSimpleShaders.Key: Program] = [:]
    /// Which of the camera, lights and gamma there have been are the frame's, for a simple program to know it has them.
    private var frameState = 0
    /// The frame's lights, as simple programs differ by them.
    private var simpleLights: [GLSimpleShaders.Light] = []

    /// Shader modifiers that failed to compile or link, with the compiler's or linker's log. Draws whose material
    /// has them are skipped; `prepareShaderModifiers(_:)` reports the same error when it's called first.
    public private(set) var shaderModifierErrors: [[ShaderModifierEntryPoint: String]: GLError] = [:]

    /// Runs frames' post-process passes.
    private lazy var postProcessor = GLPostProcessor(gl: gl, isES: isES)
    /// Whether the last frame's light was kept, to be read back.
    private var keepsLight = false
    /// Whether what's drawn goes into the finisher's framebuffer of linear light, and now, its one of display colours.
    private var isFrameOfLight = false
    private var isBlendingAsShown = false
    private lazy var finisher = GLFrameFinisher(gl: gl, isES: isES)

    /// What the frame's colours are written with: 1 where they're finished afterwards.
    private var outputGamma: Float = 1
    /// The frame's tone curve, and how the surfaces it's for and those it isn't have it applied, as `u_toneMode`.
    private var tonePieces: ToneCurve.Pieces?
    private var toneModes: (mapped: GLint, unmapped: GLint) = (0, 0)
    /// Whether what doesn't glow is drawn black.
    private var drawsGlowingOnly = false
    private lazy var environments = GLEnvironment(gl: gl, dialect: dialect)
    private var frameEnvironment: EnvironmentLighting?
    private lazy var shadows = GLShadows(gl: gl, dialect: dialect)

    /// Why shadows aren't drawn, when they can't be: their program didn't build or their framebuffer isn't complete.
    public var shadowError: GLError? { shadows.error }

    /// Post-process passes that failed to compile or link, by their source, with the log. Their frames are drawn
    /// without them.
    public var postProcessErrors: [String: GLError] { postProcessor.errors }

    // The frame's camera, lights and gamma, sent again when a draw switches program.
    private var frameCamera = CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity)
    private var frameLights: [LightInstance] = []
    private var frameGamma: Float = 2.2
    private var meshes: [UInt64: MeshResource] = [:]
    private var scratch: MeshResource?
    private struct TextureKey: Hashable {
        var source: TextureSource
        var sampler: TextureSampler
    }
    private var textures: [TextureKey: TextureResource] = [:]
    /// Bound when a draw has no texture, so the sampler always reads a complete one.
    private var whiteTexture: GLuint = 0
    private var frameNumber = 0

    /// How many frames a mesh or texture may go undrawn before its GPU memory is freed.
    private let evictionAge = 120

    /// A renderer for the current context, OpenGL 3.3 Core or OpenGL ES 3.0.
    public convenience init(loader: GLProcedureLoader, isES: Bool) throws(GLError) {
        try self.init(loader: loader, dialect: isES ? .openGLES30 : .openGL33)
    }

    /// A renderer for the current context, of the dialect given.
    public init(loader: GLProcedureLoader, dialect: GLDialect, shading: Shading = .full) throws(GLError) {
        let gl = try GLFunctions(loader: loader, dialect: dialect)
        self.gl = gl
        self.dialect = dialect
        self.shading = shading
        self.vendor = gl.string(GLConstant.vendor) ?? ""
        self.renderer = gl.string(GLConstant.renderer) ?? ""
        self.version = gl.string(GLConstant.version) ?? ""
        if dialect == .openGLES20 {
            // Named with GL_ natively and without it under WebGL.
            let extensions = Set((gl.string(GLConstant.extensions) ?? "").split(separator: " ").map {
                $0.hasPrefix("GL_") ? String($0.dropFirst(3)) : String($0)
            })
            hasDerivatives = extensions.contains("OES_standard_derivatives")
            hasElementIndexUint = extensions.contains("OES_element_index_uint")
            hasNonPowerOfTwoTextures = extensions.contains("OES_texture_npot")
        } else {
            hasDerivatives = true
            hasElementIndexUint = true
            hasNonPowerOfTwoTextures = true
        }
        let standard = GLShaders.Modifiers([:])
        // The whole program may be more than hardware that needs simple shading can take.
        self.standardProgram = Program(
            name: shading == .simple ? try Self.makeSimpleProgram(gl, dialect: dialect, key: GLSimpleShaders.Key())
                : try Self.makeProgram(gl, dialect: dialect, derivatives: hasDerivatives, modifiers: standard), modifiers: standard)
        self.program = standardProgram
        gl.genTextures(1, &whiteTexture)
        gl.bindTexture(GLConstant.texture2D, whiteTexture)
        let white: [UInt8] = [255, 255, 255, 255]
        white.withUnsafeBytes {
            gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: dialect == .openGLES20 ? GLConstant.rgba : GLConstant.rgba8),
                          1, 1, 0, GLConstant.rgba, GLConstant.unsignedByte, $0.baseAddress)
        }
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMinFilter, GLint(bitPattern: GLConstant.nearest))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMagFilter, GLint(bitPattern: GLConstant.nearest))
    }

    /// Drops cached images after an asset or one of its texture files changes.
    public func invalidateTextures() {
        for texture in textures.values {
            withUnsafePointer(to: texture.name) { gl.deleteTextures(1, $0) }
        }
        textures.removeAll()
    }

    /// Frees the GL objects; call while the context is current, before it is destroyed.
    public func releaseResources() {
        for mesh in meshes.values { delete(mesh) }
        meshes.removeAll()
        if let scratch { delete(scratch) }
        scratch = nil
        for texture in textures.values {
            withUnsafePointer(to: texture.name) { gl.deleteTextures(1, $0) }
        }
        textures.removeAll()
        gl.deleteTextures(1, &whiteTexture)
        gl.deleteProgram(standardProgram.name)
        for modified in modifiedPrograms.values { gl.deleteProgram(modified.name) }
        modifiedPrograms.removeAll()
        for simple in simplePrograms.values { gl.deleteProgram(simple.name) }
        simplePrograms.removeAll()
        shaderModifierErrors.removeAll()
        postProcessor.releaseResources()
        finisher.releaseResources()
        environments.releaseResources()
        shadows.releaseResources()
    }

    /// Compiles and links the program for a set of shader modifiers now, rather than at its first draw, so a host can
    /// report a snippet's compiler errors. The context must be current. OpenGL ES 2.0 draws without shader modifiers, and
    /// simple shading with only a fragment one, compiled as it's first drawn, so there this compiles nothing.
    public func prepareShaderModifiers(_ modifiers: [ShaderModifierEntryPoint: String]) throws(GLError) {
        _ = try programResult(for: modifiers).get()
    }

    private func programResult(
        for modifiers: [ShaderModifierEntryPoint: String], loans: [GLShaders.Loan] = []
    ) -> Result<Program, GLError> {
        if modifiers.isEmpty && loans.isEmpty || dialect == .openGLES20 || shading == .simple { return .success(standardProgram) }
        let key = ProgramKey(modifiers: modifiers, loans: loans)
        if let known = modifiedPrograms[key] { return .success(known) }
        if let error = shaderModifierErrors[modifiers] { return .failure(error) }
        let parsed = GLShaders.Modifiers(modifiers)
        do {
            let made = Program(name: try Self.makeProgram(gl, dialect: dialect, derivatives: hasDerivatives, modifiers: parsed, loans: loans),
                               modifiers: parsed, loans: loans)
            modifiedPrograms[key] = made
            return .success(made)
        } catch {
            shaderModifierErrors[modifiers] = error
            return .failure(error)
        }
    }

    /// The simple program for a draw. One whose fragment modifier doesn't compile is drawn without it, with the error in
    /// `shaderModifierErrors`; nil when the rest doesn't.
    private func simpleProgram(for material: MaterialDescriptor) -> Program? {
        var key = GLSimpleShaders.Key()
        if material.lightingModel != .unlit {
            key.isLit = true
            key.hasHighlights = material.lightingModel == .blinn || material.lightingModel == .phong
            key.isTwoSided = material.isDoubleSided
            key.lights = simpleLights
        }
        key.hasEmission = material.emission.color.map { $0.xyz != .zero && material.emission.intensity != 0 } ?? false
            && material.emissionFactor != .zero
        // Found here, so a texture that can't be had is drawn as none.
        if case .texture(let source) = material.diffuse.contents, textureResource(for: source, sampler: material.diffuse.sampler) != nil {
            key.textureChannel = material.diffuse.mappingChannel == 1 ? 1 : 0
        }
        key.alpha = switch material.alphaMode {
        case .legacy, .blend: .blend
        case .opaque: .opaque
        case .mask: .mask
        }
        key.isLinear = frameGamma != 1
        key.fragmentModifier = material.shaderModifiers[.fragment]
        if let known = simplePrograms[key] { return known }
        if let modifier = key.fragmentModifier, shaderModifierErrors[[.fragment: modifier]] != nil { key.fragmentModifier = nil }
        while true {
            if let known = simplePrograms[key] { return known }
            do {
                let made = Program(name: try Self.makeSimpleProgram(gl, dialect: dialect, key: key), modifiers: standardProgram.modifiers)
                simplePrograms[key] = made
                return made
            } catch {
                guard let modifier = key.fragmentModifier else { return nil }
                shaderModifierErrors[[.fragment: modifier]] = error
                key.fragmentModifier = nil
            }
        }
    }

    /// Makes a simple program current, with the frame's camera and lights if they've changed since it had them.
    private func useSimple(_ next: Program) {
        if next !== program {
            program = next
            gl.useProgram(next.name)
        }
        guard next.frameState != frameState else { return }
        next.frameState = frameState
        uniform("u_diffuseTexture") { gl.uniform1i($0, 0) }
        uniform("u_outputGamma") { gl.uniform1f($0, frameGamma) }
        setMatrix("u_viewProjection", frameCamera.viewProjectionMatrix)
        setVector3("u_cameraPosition", [frameCamera.position])
        setVector3("u_viewerPosition", [frameCamera.position])
        setLightValues(Array(frameLights.prefix(simpleLights.count)))
    }

    /// Takes in a change of the frame's camera, lights or gamma, for the simple programs drawn with next.
    private func changeFrameState() {
        frameState += 1
        guard shading == .simple else { return }
        let lights = frameLights.map { GLSimpleShaders.Light($0.light) }
        simpleLights = Array(lights.prefix(GLSimpleShaders.lightCount(lights)))
    }

    /// Makes a program current, with the frame's camera and lights.
    private func use(_ next: Program) {
        guard next !== program else { return }
        program = next
        gl.useProgram(next.name)
        uniform("u_diffuseTexture") { gl.uniform1i($0, 0) }
        setFrameColors()
        setMatrix("u_viewProjection", frameCamera.viewProjectionMatrix)
        setVector3("u_cameraPosition", [frameCamera.position])
        setVector4("u_eye", frameCamera.eye)
        setLights(frameLights)
        setEnvironment(frameEnvironment)
        if !next.modifiers.isEmpty { setSceneKitFrame(frameCamera) }
    }

    private func setFrameColors() {
        uniform("u_gamma") { gl.uniform1f($0, frameGamma) }
        uniform("u_outputGamma") { gl.uniform1f($0, outputGamma) }
        guard let tonePieces else { return }
        GLShaders.setTone(tonePieces, gl) { name in
            var found: GLint = -1
            uniform(name) { found = $0 }
            return found
        }
    }

    /// SceneKit's `scn_frame` buffer, for a program with shader modifiers.
    private func setSceneKitFrame(_ camera: CameraUniforms) {
        uniform("scn_frame.time") { gl.uniform1f($0, camera.time) }
        uniform("scn_frame.sinTime") { gl.uniform1f($0, Elementary.sin(camera.time)) }
        uniform("scn_frame.cosTime") { gl.uniform1f($0, Elementary.cos(camera.time)) }
        let viewProjection = camera.viewProjectionMatrix
        setMatrix("scn_frame.viewTransform", camera.viewMatrix)
        setMatrix("scn_frame.inverseViewTransform", camera.viewMatrix.inverse ?? .identity)
        setMatrix("scn_frame.projectionTransform", camera.projectionMatrix)
        setMatrix("scn_frame.inverseProjectionTransform", camera.projectionMatrix.inverse ?? .identity)
        setMatrix("scn_frame.viewProjectionTransform", viewProjection)
        setMatrix("scn_frame.inverseViewProjectionTransform", viewProjection.inverse ?? .identity)
    }

    /// SceneKit's `scn_node` buffer for a draw, for a program with shader modifiers.
    private func setSceneKitNode(_ model: Matrix4x4, camera: CameraUniforms) {
        let modelView = camera.viewMatrix * model
        let modelViewProjection = camera.projectionMatrix * modelView
        setMatrix("scn_node.modelTransform", model)
        setMatrix("scn_node.inverseModelTransform", model.inverse ?? .identity)
        setMatrix("scn_node.modelViewTransform", modelView)
        setMatrix("scn_node.inverseModelViewTransform", modelView.inverse ?? .identity)
        setMatrix("scn_node.normalTransform", modelView.normalMatrix)
        setMatrix("scn_node.modelViewProjectionTransform", modelViewProjection)
        setMatrix("scn_node.inverseModelViewProjectionTransform", modelViewProjection.inverse ?? .identity)
    }

    // MARK: Drawing

    /// Draws a frame's commands into the current framebuffer.
    public func draw(_ frame: RecordedCommandBuffer) {
        frameNumber += 1
        let target = frame.target
        keepsLight = false
        if shading == .full {
            // The lights' shadow maps, before the frame they shade.
            shadows.render(frame) { drawGeometry($0) }
            shadows.bind()
        }
        // Linear colours are written as sRGB; display colours as they are.
        frameGamma = target.colorSpace == .linear ? 2.2 : 1
        outputGamma = frameGamma
        tonePieces = nil
        toneModes = (0, 0)
        var destination: GLuint?
        var hasGlowing = false
        if let finish = target.finish, target.colorSpace == .linear, finish.toneCurve != nil || finish.bloom != nil || finish.keepsLight {
            tonePieces = finish.toneCurve?.pieces
            destination = dialect == .openGLES20 ? nil : finisher.begin(width: target.width, height: target.height, samples: target.sampleCount)
            if destination != nil {
                outputGamma = 1
                toneModes = tonePieces == nil ? (0, 0) : (0, 1)
                if finish.bloom?.isScoped == true, finisher.beginGlowing() {
                    hasGlowing = true
                    drawsGlowingOnly = true
                    drawCommands(of: frame, clearColor: SIMD4(0, 0, 0, 1))
                    drawsGlowingOnly = false
                }
                gl.bindFramebuffer(GLConstant.framebuffer, finisher.drawn)
                isFrameOfLight = true
            } else {
                // Without room for more light than shows, each surface's is fitted as it's drawn, and nothing glows.
                toneModes = tonePieces == nil ? (0, 0) : (2, 0)
            }
        }
        var clearColor = target.clearColor
        if destination != nil, let clear = clearColor, let tonePieces {
            // A plain background is shown as its colour is.
            clearColor = SIMD4(tonePieces.undo(SIMD3(min(clear.x, 1), min(clear.y, 1), min(clear.z, 1))), clear.w)
        }
        drawCommands(of: frame, clearColor: clearColor)
        isFrameOfLight = false
        // The next frame clears every channel.
        gl.colorMask(GLConstant.true_, GLConstant.true_, GLConstant.true_, GLConstant.true_)
        if let destination, let finish = target.finish {
            finisher.end(into: destination, finish: finish, gamma: frameGamma, hasGlowing: hasGlowing)
            keepsLight = finish.keepsLight
            program = standardProgram
            gl.useProgram(standardProgram.name)
        }
        // OpenGL ES 2.0 can't copy the frame to read it from.
        if let pass = target.postProcess, dialect != .openGLES20 {
            postProcessor.run(pass, width: target.width, height: target.height, camera: frameCamera,
                              hasStencil: destination != nil || hasStencil(), depthFrom: destination == nil ? nil : finisher.drawn)
            // The pass leaves its own program current.
            program = standardProgram
            gl.useProgram(standardProgram.name)
        }
        evictUnused()
    }

    /// Starts or ends blending as display colours, in a frame of light.
    private func blendAsShown(_ isOn: Bool) {
        guard isOn != isBlendingAsShown else { return }
        if isOn {
            guard finisher.beginShown() else { return }
        } else {
            finisher.endShown(gamma: frameGamma)
            gl.useProgram(program.name)
        }
        isBlendingAsShown = isOn
        outputGamma = isOn ? frameGamma : 1
        setFrameColors()
    }

    /// Clears the framebuffer that's bound and draws a frame's commands into it.
    private func drawCommands(of frame: RecordedCommandBuffer, clearColor: SIMD4<Float>?) {
        let target = frame.target
        gl.viewport(0, 0, GLsizei(target.width), GLsizei(target.height))
        gl.depthMask(GLConstant.true_)
        gl.colorMask(GLConstant.true_, GLConstant.true_, GLConstant.true_, GLConstant.true_)
        if let clear = clearColor {
            let gamma = outputGamma
            func encode(_ c: Float) -> Float { gamma == 1 ? c : Elementary.pow(max(c, 0), 1 / gamma) }
            gl.clearColor(encode(clear.x), encode(clear.y), encode(clear.z), clear.w)
            gl.clear(GLConstant.colorBufferBit | GLConstant.depthBufferBit | GLConstant.stencilBufferBit)
        } else {
            gl.clear(GLConstant.depthBufferBit | GLConstant.stencilBufferBit)
        }
        program = standardProgram
        gl.useProgram(standardProgram.name)
        gl.frontFace(GLConstant.ccw)
        gl.depthFunc(GLConstant.lessOrEqual)
        if let polygonMode = gl.polygonMode {
            polygonMode(GLConstant.frontAndBack, isWireframe ? GLConstant.line : GLConstant.fill)
        }
        uniform("u_diffuseTexture") { gl.uniform1i($0, 0) }
        setFrameColors()

        frameCamera = CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity)
        frameLights = []
        setLights([])
        frameEnvironment = nil
        setEnvironment(nil)
        changeFrameState()
        var portals: [[DrawCall]] = []
        // How many portals deep what's skipped is, when there's no stencil to keep it to them.
        var skipped = 0
        for command in frame.commands {
            if skipped > 0 {
                if case .beginPortal = command { skipped += 1 }
                if case .endPortal = command { skipped -= 1 }
                continue
            }
            switch command {
            case .setCamera(let uniforms):
                frameCamera = uniforms
                setMatrix("u_viewProjection", uniforms.viewProjectionMatrix)
                setVector3("u_cameraPosition", [uniforms.position])
                setVector4("u_eye", uniforms.eye)
                if !program.modifiers.isEmpty { setSceneKitFrame(uniforms) }
                changeFrameState()
            case .setLights(let lights):
                frameLights = lights
                if shading == .full { setLights(lights) }
                changeFrameState()
            case .setEnvironment(let environment):
                guard shading == .full else { continue }
                frameEnvironment = environment
                setEnvironment(environment)
            case .drawBackground(let environment):
                // OpenGL ES 2.0 has no float textures to draw it from.
                guard dialect != .openGLES20, shading == .full else { continue }
                var environment = environment
                if drawsGlowingOnly { environment.intensity = 0 }
                environments.drawBackground(environment, camera: frameCamera, gamma: outputGamma, frame: frameNumber)
                // The background leaves its own program current.
                gl.useProgram(program.name)
            case .draw(let call):
                if isFrameOfLight { blendAsShown(call.material.isBlendedAsShown) }
                draw(call, camera: frameCamera)
            case .drawShadow:
                // In the shadow maps already, and nowhere else.
                continue
            case .beginPortal(let surfaces):
                blendAsShown(false)
                if portals.count < 255, hasStencil() {
                    openPortal(surfaces, depth: portals.count)
                    portals.append(surfaces)
                } else {
                    for surface in surfaces { draw(surface, camera: frameCamera) }
                    skipped = 1
                }
            case .endPortal:
                blendAsShown(false)
                if let surfaces = portals.popLast() { closePortal(surfaces, depth: portals.count) }
            }
        }
        blendAsShown(false)
        if !portals.isEmpty { gl.disable(GLConstant.stencilTest) }
        gl.bindVertexArray?(0)
    }

    /// Whether the framebuffer drawn into has a stencil. OpenGL ES 2.0 isn't asked, and makes do without.
    private func hasStencil() -> Bool {
        guard dialect != .openGLES20 else { return false }
        var framebuffer: GLint = 0, type: GLint = 0, size: GLint = 0
        gl.getIntegerv(GLConstant.drawFramebufferBinding, &framebuffer)
        let attachment = framebuffer == 0 ? GLConstant.stencil : GLConstant.stencilAttachment
        gl.getFramebufferAttachmentParameteriv(GLConstant.drawFramebuffer, attachment, GLConstant.attachmentObjectType, &type)
        guard type != 0 else { return false }
        gl.getFramebufferAttachmentParameteriv(GLConstant.drawFramebuffer, attachment, GLConstant.attachmentStencilSize, &size)
        return size > 0
    }

    /// Draws a portal's surfaces where they show, counts them in the stencil, and clears the depth there, for what's
    /// behind them to be drawn as if nothing else were there.
    private func openPortal(_ surfaces: [DrawCall], depth: Int) {
        gl.enable(GLConstant.stencilTest)
        gl.stencilFunc(GLConstant.equal, GLint(depth), 0xFF)
        gl.stencilOp(GLConstant.keep, GLConstant.keep, GLConstant.increment)
        for var surface in surfaces {
            surface.material.writesToDepthBuffer = false
            draw(surface, camera: frameCamera)
        }
        gl.stencilFunc(GLConstant.equal, GLint(depth + 1), 0xFF)
        gl.stencilOp(GLConstant.keep, GLConstant.keep, GLConstant.keep)
        gl.depthFunc(GLConstant.always)
        // As far as depth goes: their own place doesn't matter, only where they're in view.
        gl.depthRange(1, 1)
        drawDepth(of: surfaces)
        gl.depthRange(0, 1)
        gl.depthFunc(GLConstant.lessOrEqual)
    }

    /// Puts a portal's surfaces' own depth over what's behind them, so what's drawn next is in front of it or hidden.
    private func closePortal(_ surfaces: [DrawCall], depth: Int) {
        gl.stencilFunc(GLConstant.equal, GLint(depth + 1), 0xFF)
        gl.stencilOp(GLConstant.keep, GLConstant.keep, GLConstant.decrement)
        gl.depthFunc(GLConstant.always)
        drawDepth(of: surfaces)
        gl.depthFunc(GLConstant.lessOrEqual)
        gl.stencilFunc(GLConstant.equal, GLint(depth), 0xFF)
        gl.stencilOp(GLConstant.keep, GLConstant.keep, GLConstant.keep)
        if depth == 0 { gl.disable(GLConstant.stencilTest) }
    }

    private func drawDepth(of surfaces: [DrawCall]) {
        for var surface in surfaces {
            surface.material.readsFromDepthBuffer = true
            surface.material.writesToDepthBuffer = true
            surface.material.writesToColorBuffer = false
            draw(surface, camera: frameCamera)
        }
    }

    private func draw(_ call: DrawCall, camera: CameraUniforms) {
        if shading == .simple {
            guard let next = simpleProgram(for: call.material) else { return }
            useSimple(next)
        } else {
            // A material whose shader modifiers don't compile is not drawn; the error is in `shaderModifierErrors`.
            guard case .success(let next) = programResult(for: call.material.shaderModifiers, loans: GLShaders.loans(for: call.material)) else { return }
            use(next)
        }
        var call = call
        let wire = (isWireframe && call.material.readsFromDepthBuffer) || call.material.isWireframe
        if let polygonMode = gl.polygonMode {
            polygonMode(GLConstant.frontAndBack, wire ? GLConstant.line : GLConstant.fill)
        } else if wire, call.submesh.primitive == .triangles || call.submesh.primitive == .triangleStrip {
            let triangles = call.mesh.triangles(in: call.submesh)
            let edges = triangles.flatMap { [$0.x, $0.y, $0.y, $0.z, $0.z, $0.x] }
            call.mesh.indices = IndexBuffer(edges)
            call.mesh.submeshes = [Submesh(primitive: .lines, range: 0..<edges.count, materialIndex: 0)]
            call.submeshIndex = 0
            call.meshKey = nil
        }
        setMatrix("u_model", call.worldTransform)
        setMatrix("u_normalMatrix", call.worldTransform.normalMatrix)
        if !program.modifiers.isEmpty { setSceneKitNode(call.worldTransform, camera: camera) }
        var material = call.material
        if drawsGlowingOnly, !call.glows {
            // It hides what glows behind it, and gives no light itself.
            material.lightingModel = .unlit
            material.diffuse.contents = .color(SIMD4(0, 0, 0, material.diffuse.color?.w ?? 1))
            material.diffuseFactor = SIMD4(0, 0, 0, material.diffuseFactor.w)
            material.emission = MaterialProperty()
            material.emissionFactor = .zero
        }
        setDrawingState(material, opacity: call.opacity)
        if shading == .simple {
            // A mirrored model's triangles wind the other way.
            uniform("u_side") { gl.uniform1f($0, call.worldTransform.determinant < 0 ? -1 : 1) }
            setSimpleMaterial(material, opacity: call.opacity)
            drawSmoothed(call)
            return
        }
        setMaterial(material, opacity: call.opacity)
        uniform("u_hasProbe") { gl.uniform1i($0, call.probeLight == nil ? 0 : 1) }
        if let probe = call.probeLight { setVector3("u_probe", [probe.constant, probe.x, probe.y, probe.z]) }
        uniform("u_isProjected") { gl.uniform1i($0, call.projection == nil ? 0 : 1) }
        if let projection = call.projection { setMatrix("u_textureProjection", projection) }
        GLShaders.setClip(call.clip, gl) { name in
            var found: GLint = -1
            uniform(name) { found = $0 }
            return found
        }
        uniform("u_receivesShadow") { gl.uniform1i($0, call.receivesShadow ? 1 : 0) }
        drawSmoothed(call)
    }

    /// Draws a draw's mesh with or without the target's samples, as it asks.
    private func drawSmoothed(_ call: DrawCall) {
        // On already, as a context starts, for all but a draw that isn't smoothed.
        let isAliased = !call.isAntialiased && canDrawAliased
        if isAliased { gl.disable(GLConstant.multisample) }
        drawGeometry(call)
        if isAliased { gl.enable(GLConstant.multisample) }
    }

    /// Binds a draw's mesh and draws its run, with whatever program and uniforms are set.
    private func drawGeometry(_ call: DrawCall) {
        let resource = meshResource(for: call)
        bind(resource)
        // Streams the mesh lacks read as constants, which aren't part of a vertex array's state.
        if !resource.hasNormals { gl.vertexAttrib4f(GLShaders.normalLocation, 0, 0, 1, 0) }
        if !resource.hasTextureCoordinates { gl.vertexAttrib4f(GLShaders.textureCoordinateLocation, 0, 0, 0, 0) }
        if !resource.hasTextureCoordinates1 { gl.vertexAttrib4f(GLShaders.textureCoordinate1Location, 0, 0, 0, 0) }
        if !resource.hasTangents { gl.vertexAttrib4f(GLShaders.tangentLocation, 0, 0, 0, 1) }
        if !resource.hasColors { gl.vertexAttrib4f(GLShaders.colorLocation, 1, 1, 1, 1) }

        let submesh = call.submesh
        let mode = Self.mode(submesh.primitive)
        let count = GLsizei(submesh.range.count)
        guard count > 0 else { return }
        if let indexType = resource.indexType {
            let size = indexType == GLConstant.unsignedShort ? 2 : 4
            gl.drawElements(mode, count, indexType, UnsafeRawPointer(bitPattern: submesh.range.lowerBound * size))
        } else {
            gl.drawArrays(mode, GLint(submesh.range.lowerBound), count)
        }
    }

    private static func mode(_ primitive: PrimitiveType) -> GLenum {
        switch primitive {
        case .triangles: GLConstant.triangles
        case .triangleStrip: GLConstant.triangleStrip
        case .lines: GLConstant.lines
        case .lineStrip: GLConstant.lineStrip
        case .points: GLConstant.points
        }
    }

    // MARK: Materials and lights

    private func setMaterial(_ material: MaterialDescriptor, opacity: Float) {
        let model: GLint = switch material.lightingModel {
        case .physicallyBased: 0
        case .blinn: 1
        case .phong: 2
        case .lambert: 3
        case .unlit: 4
        }
        uniform("u_lightingModel") { gl.uniform1i($0, model) }

        var diffuse = SIMD4<Float>(1, 1, 1, 1)
        var texture: TextureResource?
        switch material.diffuse.contents {
        case .color, .scalar:
            diffuse = material.diffuse.color ?? diffuse
        case .texture(let source):
            texture = textureResource(for: source, sampler: material.diffuse.sampler)
        case .none:
            break
        }
        diffuse = SIMD4(diffuse.xyz * material.diffuse.intensity, diffuse.w) * material.diffuseFactor
        setVector4("u_diffuse", diffuse)
        // Floats are light; bytes are display colours.
        func textureGamma(_ property: MaterialProperty) -> Float {
            if case .texture(.image(let image)) = property.contents, image.format == .rgba32Float { return 1 }
            return frameGamma
        }
        uniform("u_diffuseGamma") { gl.uniform1f($0, textureGamma(material.diffuse)) }
        uniform("u_emissionGamma") { gl.uniform1f($0, textureGamma(material.emission)) }
        uniform("u_sheenGamma") { gl.uniform1f($0, material.layers.map { textureGamma($0.sheenTexture) } ?? frameGamma) }
        uniform("u_hasDiffuseTexture") { gl.uniform1i($0, texture == nil ? 0 : 1) }
        gl.activeTexture(GLConstant.texture0)
        gl.bindTexture(GLConstant.texture2D, texture?.name ?? whiteTexture)
        setMatrix("u_diffuseTransform", material.diffuse.contentsTransform)
        uniform("u_diffuseChannel") { gl.uniform1i($0, GLint(material.diffuse.mappingChannel)) }
        func bind(_ property: MaterialProperty, unit: GLint, name: String) {
            gl.activeTexture(GLConstant.texture0 + GLenum(unit))
            var texture: TextureResource?
            if case .texture(let source) = property.contents {
                texture = textureResource(for: source, sampler: property.sampler)
            }
            gl.bindTexture(GLConstant.texture2D, texture?.name ?? whiteTexture)
            uniform("u_has" + name + "Texture") { gl.uniform1i($0, texture == nil ? 0 : 1) }
            let lower = name.prefix(1).lowercased() + name.dropFirst()
            setMatrix("u_" + lower + "Transform", property.contentsTransform)
            uniform("u_" + lower + "Texture") { gl.uniform1i($0, unit) }
            uniform("u_" + lower + "Channel") { gl.uniform1i($0, GLint(property.mappingChannel)) }
        }
        bind(material.metalness, unit: 1, name: "MetallicRoughness")
        bind(material.normal, unit: 2, name: "Normal")
        bind(material.ambientOcclusion, unit: 3, name: "Occlusion")
        bind(material.emission, unit: 4, name: "Emission")
        if !program.modifiers.isEmpty { bind(material.custom, unit: 5, name: "Custom") }
        let layers = material.layers
        uniform("u_hasLayers") { gl.uniform1i($0, layers == nil ? 0 : 1) }
        // OpenGL ES 2.0 has too few texture units for the layers' textures.
        if let layers, dialect != .openGLES20 {
            bind(layers.opacityTexture, unit: 9, name: "Opacity")
            bind(layers.clearcoatTexture, unit: 10, name: "Clearcoat")
            bind(layers.clearcoatRoughnessTexture, unit: 11, name: "ClearcoatRoughness")
            bind(layers.clearcoatNormalTexture, unit: 12, name: "ClearcoatNormal")
            bind(layers.specularTexture, unit: 13, name: "Specular")
            bind(layers.sheenTexture, unit: 14, name: "Sheen")
            for loan in program.loans {
                let property = loan.texture.property(in: layers)
                gl.activeTexture(GLConstant.texture0 + GLenum(loan.unit))
                if case .texture(let source) = property.contents, let texture = textureResource(for: source, sampler: property.sampler) {
                    gl.bindTexture(GLConstant.texture2D, texture.name)
                }
                setMatrix("u_" + loan.texture.name + "Transform", property.contentsTransform)
                uniform("u_" + loan.texture.name + "Channel") { gl.uniform1i($0, GLint(property.mappingChannel)) }
            }
        }
        if let layers {
            uniform("u_specularLevel") { gl.uniform1f($0, layers.specular) }
            setVector3("u_sheen", [layers.sheen])
            uniform("u_anisotropy") { gl.uniform1f($0, layers.anisotropy) }
            uniform("u_anisotropyAngle") { gl.uniform1f($0, layers.anisotropyAngle) }
            uniform("u_occludesReflections") { gl.uniform1i($0, layers.occludesReflections ? 1 : 0) }
            uniform("u_subsurface") { gl.uniform1f($0, layers.subsurface) }
            if layers.subsurface > 0 {
                setVector3("u_subsurfaceColor", [layers.subsurfaceColor])
                uniform("u_subsurfaceRadius") { gl.uniform1f($0, layers.subsurfaceRadius) }
                setVector3("u_subsurfaceRadiusScale", [layers.subsurfaceRadiusScale])
                uniform("u_subsurfaceAnisotropy") { gl.uniform1f($0, layers.subsurfaceAnisotropy) }
                uniform("u_subsurfaceColorGamma") { gl.uniform1f($0, textureGamma(layers.subsurfaceColorTexture)) }
            }
        }
        uniform("u_toneMode") { gl.uniform1i($0, material.isToneMapped ? toneModes.mapped : toneModes.unmapped) }
        gl.activeTexture(GLConstant.texture0)
        uniform("u_normalScale") { gl.uniform1f($0, material.normal.intensity) }
        uniform("u_occlusionStrength") { gl.uniform1f($0, material.ambientOcclusion.intensity) }
        let alphaMode: GLint
        let cutoff: Float
        switch material.alphaMode {
        case .legacy, .blend: alphaMode = 0; cutoff = 0
        case .opaque: alphaMode = 1; cutoff = 0
        case .mask(let value): alphaMode = 2; cutoff = value
        }
        // `#pragma opaque` ignores alpha, as SceneKit does.
        uniform("u_alphaMode") { gl.uniform1i($0, program.modifiers.isOpaque ? 1 : alphaMode) }
        uniform("u_alphaCutoff") { gl.uniform1f($0, cutoff) }

        func rgb(_ property: MaterialProperty) -> SIMD3<Float> {
            (property.color?.xyz ?? .zero) * property.intensity
        }
        setVector3("u_ambient", [rgb(material.ambient)])
        setVector3("u_specular", [rgb(material.specular)])
        let emission: SIMD3<Float>
        if case .texture = material.emission.contents { emission = material.emissionFactor }
        else { emission = rgb(material.emission) * material.emissionFactor }
        setVector3("u_emission", [emission])
        uniform("u_shininess") { gl.uniform1f($0, material.shininess) }
        uniform("u_metalness") { gl.uniform1f($0, (material.metalness.color?.x ?? 1) * material.metalnessFactor) }
        uniform("u_roughness") { gl.uniform1f($0, (material.roughness.color?.x ?? 1) * material.roughnessFactor) }
        uniform("u_opacity") { gl.uniform1f($0, material.transparency * opacity) }
        uniform("u_isDoubleSided") { gl.uniform1i($0, material.isDoubleSided ? 1 : 0) }
        uniform("u_clearcoat") { gl.uniform1f($0, material.lightingModel == .physicallyBased ? material.clearcoat : 0) }
        uniform("u_clearcoatRoughness") { gl.uniform1f($0, material.clearcoatRoughness) }
        setShaderUniforms(material)
    }

    /// The uniforms a simple program has, of a material's.
    private func setSimpleMaterial(_ material: MaterialDescriptor, opacity: Float) {
        func rgb(_ property: MaterialProperty) -> SIMD3<Float> { (property.color?.xyz ?? .zero) * property.intensity }
        var diffuse = material.diffuse.color ?? SIMD4(1, 1, 1, 1)
        if case .texture(let source) = material.diffuse.contents {
            gl.activeTexture(GLConstant.texture0)
            gl.bindTexture(GLConstant.texture2D, textureResource(for: source, sampler: material.diffuse.sampler)?.name ?? whiteTexture)
            setMatrix("u_diffuseTransform", material.diffuse.contentsTransform)
            // Floats are light; bytes are display colours.
            var isLight = false
            if case .image(let image) = source { isLight = image.format == .rgba32Float }
            uniform("u_diffuseGamma") { gl.uniform1f($0, isLight ? 1 : frameGamma) }
        }
        diffuse = SIMD4(diffuse.xyz * material.diffuse.intensity, diffuse.w) * material.diffuseFactor
        setVector4("u_diffuse", diffuse)
        uniform("u_opacity") { gl.uniform1f($0, material.transparency * opacity) }
        if case .mask(let cutoff) = material.alphaMode { uniform("u_alphaCutoff") { gl.uniform1f($0, cutoff) } }
        setVector3("u_ambient", [rgb(material.ambient)])
        setVector3("u_specular", [rgb(material.specular)])
        setVector3("u_emission", [rgb(material.emission) * material.emissionFactor])
        uniform("u_shininess") { gl.uniform1f($0, material.shininess) }
        setShaderUniforms(material)
    }

    /// The arguments of a material's shader modifiers.
    private func setShaderUniforms(_ material: MaterialDescriptor) {
        for (name, value) in material.shaderUniforms {
            switch value {
            case .int(let int): uniform(name) { gl.uniform1i($0, int) }
            case .float(let float): uniform(name) { gl.uniform1f($0, float) }
            case .vector2(let vector):
                let elements = [vector.x, vector.y]
                uniform(name) { location in elements.withUnsafeBufferPointer { gl.uniform2fv(location, 1, $0.baseAddress) } }
            case .vector3(let vector): setVector3(name, [vector])
            case .vector4(let vector): setVector4(name, vector)
            case .matrix4(let matrix): setMatrix(name, matrix)
            }
        }
    }

    /// What a material says of culling, depth, what's written and blending.
    private func setDrawingState(_ material: MaterialDescriptor, opacity: Float) {
        if material.isDoubleSided {
            gl.disable(GLConstant.cullFace)
        } else {
            gl.enable(GLConstant.cullFace)
            gl.cullFace(material.cullMode == .back ? GLConstant.back : GLConstant.front)
        }
        if material.readsFromDepthBuffer {
            gl.enable(GLConstant.depthTest)
        } else {
            gl.disable(GLConstant.depthTest)
        }
        gl.depthMask(material.writesToDepthBuffer ? GLConstant.true_ : GLConstant.false_)
        let color = material.writesToColorBuffer ? GLConstant.true_ : GLConstant.false_
        gl.colorMask(color, color, color, color)
        if material.isTranslucent || opacity < 1 || material.blendMode == .add || material.blendMode == .multiply {
            gl.enable(GLConstant.blend)
            // Colour blends by the mode; alpha composites over what's there, so a frame drawn over an opaque
            // clear stays opaque. Blending alpha like colour left translucent water's pixels translucent in the
            // frame, which a compositor showing it as premultiplied draws as garbage.
            switch material.blendMode {
            case .alpha:
                gl.blendFuncSeparate(GLConstant.srcAlpha, GLConstant.oneMinusSrcAlpha, GLConstant.one, GLConstant.oneMinusSrcAlpha)
            case .add:
                gl.blendFuncSeparate(GLConstant.srcAlpha, GLConstant.one, GLConstant.zero, GLConstant.one)
            case .multiply:
                gl.blendFuncSeparate(GLConstant.dstColor, GLConstant.zero, GLConstant.zero, GLConstant.one)
            case .replace: gl.disable(GLConstant.blend)
            }
        } else {
            gl.disable(GLConstant.blend)
        }
    }

    /// The environment lighting the draws: its filtered light on its own texture unit, and its harmonics; blended, the
    /// second map's light on the next unit, and the two maps' harmonics mixed.
    private func setEnvironment(_ environment: EnvironmentLighting?) {
        guard let environment else {
            uniform("u_hasEnvironment") { gl.uniform1i($0, 0) }
            return
        }
        let entry = environments.entry(for: environment.map, frame: frameNumber)
        let blend = min(max(environment.blend, 0), 1)
        let blended = environment.blendedMap.map { environments.entry(for: $0, frame: frameNumber) }
        let weight = blended == nil ? 0 : blend
        gl.activeTexture(GLConstant.texture0 + GLenum(GLEnvironment.unit))
        gl.bindTexture(GLConstant.texture2D, entry.lighting)
        gl.activeTexture(GLConstant.texture0 + GLenum(GLEnvironment.blendedUnit))
        gl.bindTexture(GLConstant.texture2D, blended?.lighting ?? entry.lighting)
        gl.activeTexture(GLConstant.texture0)
        uniform("u_hasEnvironment") { gl.uniform1i($0, 1) }
        uniform("u_environment") { gl.uniform1i($0, GLEnvironment.unit) }
        uniform("u_environmentBlended") { gl.uniform1i($0, GLEnvironment.blendedUnit) }
        uniform("u_environmentBlend") { gl.uniform1f($0, weight) }
        let harmonics = zip(entry.harmonics, blended?.harmonics ?? entry.harmonics).map { $0 + ($1 - $0) * weight }
        setVector3("u_environmentHarmonics", harmonics)
        uniform("u_environmentIntensity") { gl.uniform1f($0, environment.intensity) }
        uniform("u_environmentLevels") { gl.uniform1f($0, Float(FilteredEnvironment.levelCount - 1)) }
        setMatrix("u_environmentRotation", GLEnvironment.lookup(environment.rotation))
    }

    /// Which of the frame's shadow maps each light reads, -1 for none, and the maps.
    private func setShadows(for lights: [LightInstance]) {
        guard shadows.isSupported else { return }
        uniform("u_shadowMap") { gl.uniform1i($0, GLShadows.unit) }
        let indices: [GLint] = (0..<GLShaders.maxLights).map { i in
            i < lights.count ? GLint(shadows.index(of: lights[i]) ?? -1) : -1
        }
        uniform("u_lightShadow") { location in
            indices.withUnsafeBufferPointer { gl.uniform1iv(location, GLsizei(indices.count), $0.baseAddress) }
        }
        let maps = shadows.shadows
        guard !maps.isEmpty else { return }
        let matrices = maps.flatMap { $0.matrix.columnMajorElements }
        uniform("u_shadowMatrix") { location in
            matrices.withUnsafeBufferPointer { gl.uniformMatrix4fv(location, GLsizei(maps.count), GLConstant.false_, $0.baseAddress) }
        }
        let tiles = maps.flatMap { [$0.tile.x, $0.tile.y, $0.tile.z, $0.tile.w] }
        uniform("u_shadowTile") { location in
            tiles.withUnsafeBufferPointer { gl.uniform4fv(location, GLsizei(maps.count), $0.baseAddress) }
        }
        let offsets = maps.flatMap { [$0.offset.x, $0.offset.y] }
        uniform("u_shadowOffset") { location in
            offsets.withUnsafeBufferPointer { gl.uniform2fv(location, GLsizei(maps.count), $0.baseAddress) }
        }
        let opacities = maps.map { min(max($0.light.light.shadowOpacity, 0), 1) }
        uniform("u_shadowOpacity") { location in
            opacities.withUnsafeBufferPointer { gl.uniform1fv(location, GLsizei(maps.count), $0.baseAddress) }
        }
        uniform("u_shadowTexel") { gl.uniform1f($0, shadows.texelSize) }
    }

    /// The unit of the images lights shine through.
    private static let lightImageUnit: GLint = 15

    /// Several lights' images in one, kept while they're the same.
    private var lightImages: GLLightImages?

    /// The images that lights shine through, where each is in what's bound, and from the world to each.
    private func setProjectedImages(of lights: [LightInstance]) {
        guard shadows.isSupported else { return }
        uniform("u_lightImage") { gl.uniform1i($0, Self.lightImageUnit) }
        var matrices = [Matrix4x4](repeating: Matrix4x4(SIMD4(0, 0, 0, 0), SIMD4(0, 0, 0, 0), SIMD4(0, 0, 0, 0), SIMD4(0, 0, 0, 0)), count: GLShaders.maxLights)
        var tiles = [SIMD4<Float>](repeating: SIMD4(0, 0, 1, 1), count: GLShaders.maxLights)
        // Which image each light shines through, and how each is read.
        var sources: [TextureSource] = [], shown: [(light: Int, source: Int)] = []
        var sampler = TextureSampler()
        for (index, light) in lights.enumerated() {
            guard let matrix = light.projectionOfImage, let image = light.light.projectedImage, case .texture(let source) = image.contents else { continue }
            if sources.isEmpty { sampler = image.sampler }
            let place = sources.firstIndex(of: source) ?? sources.count
            if place == sources.count { sources.append(source) }
            shown.append((index, place))
            // Floats are light already.
            var isLight = false
            if case .image(let buffer) = source { isLight = buffer.format == .rgba32Float }
            // Nothing needs a depth, so the gamma's where it would be: 0 for a light without an image.
            let gamma: Float = isLight ? 1 : 2.2
            var rows = matrix
            (rows.columns.0.z, rows.columns.1.z, rows.columns.2.z, rows.columns.3.z) = (0, 0, 0, gamma)
            matrices[index] = rows
        }
        if !shown.isEmpty {
            var texture: TextureResource?
            gl.activeTexture(GLConstant.texture0 + GLenum(Self.lightImageUnit))
            if sources.count == 1 {
                texture = textureResource(for: sources[0], sampler: sampler)
            } else {
                if lightImages?.sources != sources {
                    // One that can't be read is white, as it is alone.
                    let white = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 255, 255, 255])
                    lightImages = GLLightImages(sources.map { source in
                        if case .image(let image) = source { return (source, image) }
                        return (source, textureLoader?(source) ?? white)
                    })
                }
                if let lightImages {
                    texture = textureResource(for: .image(lightImages.image), sampler: TextureSampler(wrapS: .clamp, wrapT: .clamp))
                    for (light, source) in shown { tiles[light] = lightImages.tiles[source] }
                }
            }
            gl.bindTexture(GLConstant.texture2D, texture?.name ?? whiteTexture)
            gl.activeTexture(GLConstant.texture0)
        }
        let elements = matrices.flatMap { $0.columnMajorElements }
        uniform("u_lightImageMatrix") { location in
            elements.withUnsafeBufferPointer { gl.uniformMatrix4fv(location, GLsizei(matrices.count), GLConstant.false_, $0.baseAddress) }
        }
        let places = tiles.flatMap { [$0.x, $0.y, $0.z, $0.w] }
        uniform("u_lightImageTile") { location in
            places.withUnsafeBufferPointer { gl.uniform4fv(location, GLsizei(tiles.count), $0.baseAddress) }
        }
    }

    private func setLights(_ lights: [LightInstance]) {
        let lights = Array(lights.prefix(GLShaders.maxLights))
        uniform("u_lightCount") { gl.uniform1i($0, GLint(lights.count)) }
        setShadows(for: lights)
        setProjectedImages(of: lights)
        guard !lights.isEmpty else { return }
        setLightValues(lights)
        let types: [GLint] = lights.map {
            switch $0.light.kind {
            case .ambient: 0
            case .directional: 1
            case .omni: 2
            case .spot: 3
            }
        }
        uniform("u_lightType") { location in types.withUnsafeBufferPointer { gl.uniform1iv(location, GLsizei(types.count), $0.baseAddress) } }
        let falloffs: [GLint] = lights.map {
            switch $0.light.falloffModel {
            case .legacy: 0
            case .inverseSquare: 1
            case .windowed: 3
            case .reciprocal: 2
            }
        }
        uniform("u_lightFalloff") { location in
            falloffs.withUnsafeBufferPointer { gl.uniform1iv(location, GLsizei(falloffs.count), $0.baseAddress) }
        }
        let curves: [GLint] = lights.map {
            guard case .reciprocal(_, _, _, let spot) = $0.light.falloffModel else { return 0 }
            switch spot {
            case .none: return 0
            case .linear: return 1
            case .exponential: return 2
            case .cosine: return 3
            case .smoothCubic: return 4
            }
        }
        uniform("u_lightSpotCurve") { location in
            curves.withUnsafeBufferPointer { gl.uniform1iv(location, GLsizei(curves.count), $0.baseAddress) }
        }
    }

    /// The lights' values, which every program reads alike.
    private func setLightValues(_ lights: [LightInstance]) {
        guard !lights.isEmpty else { return }
        setVector3("u_lightColor", lights.map { $0.light.radiance })
        setVector3("u_lightPosition", lights.map { $0.position })
        setVector3("u_lightDirection", lights.map { $0.direction })
        setVector3("u_lightAttenuation", lights.map {
            if case .reciprocal(let constant, let linear, let quadratic, _) = $0.light.falloffModel {
                return SIMD3(constant, linear, quadratic)
            }
            return SIMD3($0.light.attenuationStartDistance, $0.light.attenuationEndDistance, $0.light.attenuationFalloffExponent)
        })
        let spots = lights.flatMap {
            [Elementary.cos(radians(degrees: $0.light.spotInnerAngle) / 2), Elementary.cos(radians(degrees: $0.light.spotOuterAngle) / 2)]
        }
        uniform("u_lightSpot") { location in spots.withUnsafeBufferPointer { gl.uniform2fv(location, GLsizei(lights.count), $0.baseAddress) } }
        // For simple programs: a spot's inner half angle, and 1 over how much wider the outer one is.
        guard shading == .simple else { return }
        let angles = lights.flatMap { light in
            let inner = radians(degrees: light.light.spotInnerAngle) / 2, outer = radians(degrees: light.light.spotOuterAngle) / 2
            return [inner, 1 / max(outer - inner, 1e-6)]
        }
        uniform("u_lightSpotAngles") { location in angles.withUnsafeBufferPointer { gl.uniform2fv(location, GLsizei(lights.count), $0.baseAddress) } }
    }

    // MARK: Uniforms

    private func uniform(_ name: String, _ set: (GLint) -> Void) {
        let location: GLint
        if let known = program.uniformLocations[name] {
            location = known
        } else {
            location = gl.getUniformLocation(program.name, name)
            program.uniformLocations[name] = location
        }
        // A uniform the compiler optimized away has no location.
        if location >= 0 { set(location) }
    }

    private func setMatrix(_ name: String, _ matrix: Matrix4x4) {
        let elements = matrix.columnMajorElements
        uniform(name) { location in elements.withUnsafeBufferPointer { gl.uniformMatrix4fv(location, 1, GLConstant.false_, $0.baseAddress) } }
    }

    private func setVector3(_ name: String, _ vectors: [SIMD3<Float>]) {
        let elements = vectors.flatMap { [$0.x, $0.y, $0.z] }
        uniform(name) { location in elements.withUnsafeBufferPointer { gl.uniform3fv(location, GLsizei(vectors.count), $0.baseAddress) } }
    }

    private func setVector4(_ name: String, _ vector: SIMD4<Float>) {
        let elements = [vector.x, vector.y, vector.z, vector.w]
        uniform(name) { location in elements.withUnsafeBufferPointer { gl.uniform4fv(location, 1, $0.baseAddress) } }
    }

    // MARK: Meshes

    private final class MeshResource {
        var revision: UInt64 = 0
        var vertexArray: GLuint = 0
        var vertexBuffer: GLuint = 0
        var indexBuffer: GLuint = 0
        var indexType: GLenum?
        /// Where each stream is in a vertex, for a context without vertex arrays to set at each draw.
        var attributes: [(location: GLuint, componentCount: GLint, offset: Int)] = []
        var stride: GLsizei = 0
        var hasNormals = false
        var hasTextureCoordinates = false
        var hasColors = false
        var hasTextureCoordinates1 = false
        var hasTangents = false
        var lastUsed = 0
    }

    private func meshResource(for call: DrawCall) -> MeshResource {
        guard let key = call.meshKey else {
            // Immediate: the scratch buffers, filled again.
            let resource = scratch ?? makeMeshResource()
            scratch = resource
            upload(call.mesh, into: resource, usage: GLConstant.streamDraw)
            return resource
        }
        if let resource = meshes[key.id], resource.revision == key.revision {
            resource.lastUsed = frameNumber
            return resource
        }
        let resource = meshes[key.id] ?? makeMeshResource()
        upload(call.mesh, into: resource, usage: GLConstant.staticDraw)
        resource.revision = key.revision
        resource.lastUsed = frameNumber
        meshes[key.id] = resource
        return resource
    }

    private func makeMeshResource() -> MeshResource {
        let resource = MeshResource()
        gl.genVertexArrays?(1, &resource.vertexArray)
        gl.genBuffers(1, &resource.vertexBuffer)
        gl.genBuffers(1, &resource.indexBuffer)
        return resource
    }

    /// The vertex locations the standard program reads.
    private static let locations = [
        GLShaders.positionLocation, GLShaders.normalLocation, GLShaders.textureCoordinateLocation, GLShaders.colorLocation,
        GLShaders.textureCoordinate1Location, GLShaders.tangentLocation,
    ]

    private func upload(_ mesh: MeshBuffer, into resource: MeshResource, usage: GLenum) {
        let vertices = mesh.interleaved()
        var data = vertices.data
        var indices = mesh.indices
        // 32-bit indices, where there are none: 16-bit ones if they fit, or else each index's vertex in turn, drawn
        // without indices, so a submesh's range of indices is its range of vertices.
        if case .uint32(let wide)? = indices, !hasElementIndexUint {
            if wide.allSatisfy({ $0 <= UInt32(UInt16.max) }) {
                indices = .uint16(wide.map { UInt16($0) })
            } else {
                let stride = vertices.stride
                var unindexed = [Float]()
                unindexed.reserveCapacity(wide.count * stride)
                for index in wide {
                    let start = Int(index) * stride
                    unindexed.append(contentsOf: data[start ..< start + stride])
                }
                data = unindexed
                indices = nil
            }
        }
        gl.bindVertexArray?(resource.vertexArray)
        gl.bindBuffer(GLConstant.arrayBuffer, resource.vertexBuffer)
        data.withUnsafeBytes { gl.bufferData(GLConstant.arrayBuffer, $0.count, $0.baseAddress, usage) }

        let stride = GLsizei(vertices.stride * MemoryLayout<Float>.size)
        resource.stride = stride
        resource.attributes = []
        var enabled: Set<GLuint> = []
        for attribute in vertices.attributes {
            let location: GLuint
            switch attribute.semantic {
            case .position: location = GLShaders.positionLocation
            case .normal: location = GLShaders.normalLocation
            case .textureCoordinate(0): location = GLShaders.textureCoordinateLocation
            case .tangent: location = GLShaders.tangentLocation
            case .color: location = GLShaders.colorLocation
            case .textureCoordinate(1): location = GLShaders.textureCoordinate1Location
            default: continue
            }
            resource.attributes.append((location, GLint(attribute.componentCount), attribute.offset * MemoryLayout<Float>.size))
            enabled.insert(location)
        }
        // A vertex array keeps the streams; without one, they're set at each draw.
        if gl.bindVertexArray != nil { setAttributes(of: resource) }
        resource.hasNormals = enabled.contains(GLShaders.normalLocation)
        resource.hasTextureCoordinates = enabled.contains(GLShaders.textureCoordinateLocation)
        resource.hasTangents = enabled.contains(GLShaders.tangentLocation)
        resource.hasColors = enabled.contains(GLShaders.colorLocation)
        resource.hasTextureCoordinates1 = enabled.contains(GLShaders.textureCoordinate1Location)

        gl.bindBuffer(GLConstant.elementArrayBuffer, resource.indexBuffer)
        switch indices {
        case .uint16(let indices)?:
            indices.withUnsafeBytes { gl.bufferData(GLConstant.elementArrayBuffer, $0.count, $0.baseAddress, usage) }
            resource.indexType = GLConstant.unsignedShort
        case .uint32(let indices)?:
            indices.withUnsafeBytes { gl.bufferData(GLConstant.elementArrayBuffer, $0.count, $0.baseAddress, usage) }
            resource.indexType = GLConstant.unsignedInt
        case nil:
            gl.bufferData(GLConstant.elementArrayBuffer, 0, nil, usage)
            resource.indexType = nil
        }
    }

    /// Points the vertex streams at the mesh's buffer, and turns off those it lacks, which then read as constants.
    private func setAttributes(of resource: MeshResource) {
        var enabled: Set<GLuint> = []
        for attribute in resource.attributes {
            gl.enableVertexAttribArray(attribute.location)
            gl.vertexAttribPointer(attribute.location, attribute.componentCount, GLConstant.float, GLConstant.false_, resource.stride,
                                   UnsafeRawPointer(bitPattern: attribute.offset))
            enabled.insert(attribute.location)
        }
        for location in Self.locations where !enabled.contains(location) {
            gl.disableVertexAttribArray(location)
        }
    }

    /// Makes the mesh's buffers the ones drawn: its vertex array, or without one, its buffers and streams.
    private func bind(_ resource: MeshResource) {
        if let bindVertexArray = gl.bindVertexArray {
            bindVertexArray(resource.vertexArray)
            return
        }
        gl.bindBuffer(GLConstant.arrayBuffer, resource.vertexBuffer)
        setAttributes(of: resource)
        gl.bindBuffer(GLConstant.elementArrayBuffer, resource.indexBuffer)
    }

    private func delete(_ resource: MeshResource) {
        gl.deleteVertexArrays?(1, &resource.vertexArray)
        gl.deleteBuffers(1, &resource.vertexBuffer)
        gl.deleteBuffers(1, &resource.indexBuffer)
    }

    // MARK: Textures

    private struct TextureResource {
        var name: GLuint
        var sampler: TextureSampler
        var lastUsed: Int
        /// Whether it has mipmaps: not one whose sides aren't powers of two, without OES_texture_npot.
        var hasMipmaps = true
    }

    private func textureResource(for source: TextureSource, sampler: TextureSampler) -> TextureResource? {
        let key = TextureKey(source: source, sampler: sampler)
        if var known = textures[key] {
            if known.sampler != sampler {
                gl.bindTexture(GLConstant.texture2D, known.name)
                applySampler(sampler, hasMipmaps: known.hasMipmaps)
                known.sampler = sampler
            }
            known.lastUsed = frameNumber
            textures[key] = known
            return known
        }
        let image: ImageBuffer
        if case .image(let inMemory) = source {
            image = inMemory
        } else if let loaded = textureLoader?(source) {
            image = loaded
        } else {
            return nil
        }
        var name: GLuint = 0
        gl.genTextures(1, &name)
        gl.bindTexture(GLConstant.texture2D, name)
        gl.pixelStorei(GLConstant.unpackAlignment, 1)
        let (internalFormat, format, type, pixels) = Self.uploadFormat(image, dialect: dialect)
        pixels.withUnsafeBytes {
            gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: internalFormat), GLsizei(image.width), GLsizei(image.height), 0, format, type, $0.baseAddress)
        }
        func isPowerOfTwo(_ n: Int) -> Bool { n > 0 && n & (n - 1) == 0 }
        let hasMipmaps = hasNonPowerOfTwoTextures || (isPowerOfTwo(image.width) && isPowerOfTwo(image.height))
        if hasMipmaps { gl.generateMipmap(GLConstant.texture2D) }
        var resource = TextureResource(name: name, sampler: sampler, lastUsed: frameNumber)
        resource.hasMipmaps = hasMipmaps
        applySampler(sampler, hasMipmaps: hasMipmaps)
        textures[key] = resource
        return resource
    }

    private func applySampler(_ sampler: TextureSampler, hasMipmaps: Bool) {
        func wrap(_ mode: TextureWrapMode) -> GLint {
            // A texture without mipmaps here is one OpenGL ES 2.0 only samples clamped to its edges.
            if !hasMipmaps { return GLint(bitPattern: GLConstant.clampToEdge) }
            let value: GLenum = switch mode {
            case .clamp: GLConstant.clampToEdge
            // ES 3.0 has no border colour; clamping to the edge is the nearest.
            case .clampToBorder: isES ? GLConstant.clampToEdge : GLConstant.clampToBorder
            case .repeat: GLConstant.repeat_
            case .mirror: GLConstant.mirroredRepeat
            }
            return GLint(bitPattern: value)
        }
        let nearest = sampler.minificationFilter == .nearest
        let minification: GLenum = switch (hasMipmaps ? sampler.mipFilter : .none) {
        case .none: nearest ? GLConstant.nearest : GLConstant.linear
        case .nearest: nearest ? GLConstant.nearestMipmapNearest : GLConstant.linearMipmapNearest
        case .linear: nearest ? GLConstant.nearestMipmapLinear : GLConstant.linearMipmapLinear
        }
        let magnification = sampler.magnificationFilter == .nearest ? GLConstant.nearest : GLConstant.linear
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapS, wrap(sampler.wrapS))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapT, wrap(sampler.wrapT))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMinFilter, GLint(bitPattern: minification))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMagFilter, GLint(bitPattern: magnification))
    }

    /// The image's pixels as GL takes them: tightly packed rows, from the top, which texture coordinates
    /// with 0, 0 at the top left then read the right way up. OpenGL ES 2.0 names each internal format as its format,
    /// has luminance for one channel, and float textures only by an extension, so floats are made bytes there.
    private static func uploadFormat(_ image: ImageBuffer, dialect: GLDialect) -> (internal: GLenum, format: GLenum, type: GLenum, pixels: [UInt8]) {
        let upload = uploadFormat(image)
        guard dialect == .openGLES20 else { return upload }
        switch upload.format {
        case GLConstant.red:
            return (GLConstant.luminance, GLConstant.luminance, upload.type, upload.pixels)
        case _ where upload.type == GLConstant.float:
            var bytes = [UInt8]()
            bytes.reserveCapacity(upload.pixels.count / 4)
            upload.pixels.withUnsafeBytes { raw in
                for value in raw.bindMemory(to: Float.self) {
                    bytes.append(UInt8(min(max(value, 0), 1) * 255 + 0.5))
                }
            }
            return (GLConstant.rgba, GLConstant.rgba, GLConstant.unsignedByte, bytes)
        default:
            return (upload.format, upload.format, upload.type, upload.pixels)
        }
    }

    private static func uploadFormat(_ image: ImageBuffer) -> (internal: GLenum, format: GLenum, type: GLenum, pixels: [UInt8]) {
        let width = image.width, height = image.height
        let bpp = image.format.bytesPerPixel
        func packed() -> [UInt8] {
            guard image.bytesPerRow != width * bpp else { return image.pixels }
            var rows = [UInt8]()
            rows.reserveCapacity(width * bpp * height)
            for row in 0..<height {
                let start = row * image.bytesPerRow
                rows.append(contentsOf: image.pixels[start ..< start + width * bpp])
            }
            return rows
        }
        func toRGBA(_ convert: (ArraySlice<UInt8>) -> [UInt8]) -> [UInt8] {
            let source = packed()
            var rgba = [UInt8]()
            rgba.reserveCapacity(width * height * 4)
            for pixel in 0..<(width * height) {
                rgba.append(contentsOf: convert(source[pixel * bpp ..< (pixel + 1) * bpp]))
            }
            return rgba
        }
        switch image.format {
        case .rgba8:
            return (GLConstant.rgba8, GLConstant.rgba, GLConstant.unsignedByte, packed())
        case .rgb8:
            return (GLConstant.rgb8, GLConstant.rgb, GLConstant.unsignedByte, packed())
        case .r8:
            return (GLConstant.r8, GLConstant.red, GLConstant.unsignedByte, packed())
        case .rgba32Float:
            return (GLConstant.rgba32f, GLConstant.rgba, GLConstant.float, packed())
        case .bgra8:
            return (GLConstant.rgba8, GLConstant.rgba, GLConstant.unsignedByte, toRGBA { p in
                [p[p.startIndex + 2], p[p.startIndex + 1], p[p.startIndex], p[p.startIndex + 3]]
            })
        case .argb8:
            return (GLConstant.rgba8, GLConstant.rgba, GLConstant.unsignedByte, toRGBA { p in
                [p[p.startIndex + 1], p[p.startIndex + 2], p[p.startIndex + 3], p[p.startIndex]]
            })
        case .rgb555:
            // Big-endian, as QuickDraw 3D's: x rrrrr ggggg bbbbb.
            return (GLConstant.rgba8, GLConstant.rgba, GLConstant.unsignedByte, toRGBA { p in
                let value = UInt16(p[p.startIndex]) << 8 | UInt16(p[p.startIndex + 1])
                func expand(_ c: UInt16) -> UInt8 { UInt8((c & 0x1F) << 3 | (c & 0x1F) >> 2) }
                return [expand(value >> 10), expand(value >> 5), expand(value), 255]
            })
        }
    }

    // MARK: Housekeeping

    private func evictUnused() {
        guard frameNumber % evictionAge == 0 else { return }
        for (id, mesh) in meshes where frameNumber - mesh.lastUsed > evictionAge {
            delete(mesh)
            meshes[id] = nil
        }
        for (source, texture) in textures where frameNumber - texture.lastUsed > evictionAge {
            withUnsafePointer(to: texture.name) { gl.deleteTextures(1, $0) }
            textures[source] = nil
        }
        environments.evict(olderThan: evictionAge, frame: frameNumber)
    }

    // MARK: Reading back

    /// The framebuffer's pixels, rows from the top: for screenshots and tests, not every frame.
    public func readPixels(width: Int, height: Int) -> ImageBuffer {
        if keepsLight, let kept = finisher.readKept(width: width, height: height) { return kept }
        var bottomUp = [UInt8](repeating: 0, count: width * height * 4)
        gl.pixelStorei(GLConstant.packAlignment, 1)
        bottomUp.withUnsafeMutableBytes {
            gl.readPixels(0, 0, GLsizei(width), GLsizei(height), GLConstant.rgba, GLConstant.unsignedByte, $0.baseAddress)
        }
        var pixels = [UInt8]()
        pixels.reserveCapacity(bottomUp.count)
        let rowBytes = width * 4
        for row in (0..<height).reversed() {
            pixels.append(contentsOf: bottomUp[row * rowBytes ..< (row + 1) * rowBytes])
        }
        return ImageBuffer(width: width, height: height, format: .rgba8, pixels: pixels)
    }

    // MARK: Program

    private static func makeProgram(
        _ gl: GLFunctions, dialect: GLDialect, derivatives: Bool, modifiers: GLShaders.Modifiers, loans: [GLShaders.Loan] = []
    ) throws(GLError) -> GLuint {
        try makeProgram(gl, vertex: GLShaders.header(dialect, stage: .vertex) + GLShaders.vertex(modifiers),
                        fragment: GLShaders.header(dialect, stage: .fragment, derivatives: derivatives) + GLShaders.fragment(modifiers, loans: loans))
    }

    private static func makeSimpleProgram(_ gl: GLFunctions, dialect: GLDialect, key: GLSimpleShaders.Key) throws(GLError) -> GLuint {
        try makeProgram(gl, vertex: GLSimpleShaders.header(dialect, stage: .vertex) + GLSimpleShaders.vertex(key),
                        fragment: GLSimpleShaders.header(dialect, stage: .fragment) + GLSimpleShaders.fragment(key))
    }

    private static func makeProgram(_ gl: GLFunctions, vertex vertexSource: String, fragment fragmentSource: String) throws(GLError) -> GLuint {
        let vertex = try compile(gl, GLConstant.vertexShader, vertexSource)
        let fragment: GLuint
        do {
            fragment = try compile(gl, GLConstant.fragmentShader, fragmentSource)
        } catch {
            gl.deleteShader(vertex)
            throw error
        }
        let program = gl.createProgram()
        gl.attachShader(program, vertex)
        gl.attachShader(program, fragment)
        gl.bindAttribLocation(program, GLShaders.positionLocation, "a_position")
        gl.bindAttribLocation(program, GLShaders.normalLocation, "a_normal")
        gl.bindAttribLocation(program, GLShaders.textureCoordinateLocation, "a_textureCoordinate")
        gl.bindAttribLocation(program, GLShaders.tangentLocation, "a_tangent")
        gl.bindAttribLocation(program, GLShaders.colorLocation, "a_color")
        gl.bindAttribLocation(program, GLShaders.textureCoordinate1Location, "a_textureCoordinate1")
        gl.linkProgram(program)
        gl.deleteShader(vertex)
        gl.deleteShader(fragment)
        var status: GLint = 0
        gl.getProgramiv(program, GLConstant.linkStatus, &status)
        guard status != 0 else {
            let log = infoLog { gl.getProgramiv(program, GLConstant.infoLogLength, $0) } read: { gl.getProgramInfoLog(program, $0, nil, $1) }
            gl.deleteProgram(program)
            throw .programLink(log)
        }
        return program
    }

    static func compile(_ gl: GLFunctions, _ type: GLenum, _ source: String) throws(GLError) -> GLuint {
        let shader = gl.createShader(type)
        source.withCString { pointer in
            var string: UnsafePointer<CChar>? = pointer
            gl.shaderSource(shader, 1, &string, nil)
        }
        gl.compileShader(shader)
        var status: GLint = 0
        gl.getShaderiv(shader, GLConstant.compileStatus, &status)
        guard status != 0 else {
            let log = infoLog { gl.getShaderiv(shader, GLConstant.infoLogLength, $0) } read: { gl.getShaderInfoLog(shader, $0, nil, $1) }
            gl.deleteShader(shader)
            throw .shaderCompilation(log)
        }
        return shader
    }

    static func infoLog(
        length: (UnsafeMutablePointer<GLint>) -> Void,
        read: (GLsizei, UnsafeMutablePointer<CChar>) -> Void
    ) -> String {
        var count: GLint = 0
        length(&count)
        guard count > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: Int(count))
        buffer.withUnsafeMutableBufferPointer { read(count, $0.baseAddress!) }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
