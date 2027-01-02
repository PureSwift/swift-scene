import SceneRAVE

/// What draws `OpenGLRAVEContext`s: an OpenGL context, its shaders and its textures. Contexts that start frames from
/// one another are of one device.
public final class RAVEGLDevice {
    let gl: RAVEGLFunctions
    /// Runs its argument with the OpenGL context current, and answers whether it could.
    let withCurrent: (() -> Void) -> Bool

    /// What OpenGL calls what it draws with, such as a GPU's name.
    public let renderer: String
    /// Whether that is a processor's work and not a GPU's, by the names such drivers have.
    public var isSoftware: Bool {
        let name = renderer.lowercased()
        return ["llvmpipe", "softpipe", "swrast", "swiftshader", "software"].contains { name.contains($0) }
    }

    struct Program {
        var name: UInt32
        var scale: Int32, interpolates: Int32
        var image: Int32, decal: Int32, modulate: Int32, highlight: Int32
    }
    private(set) var plain: Program
    private(set) var textured: Program
    private var vertexArray: UInt32 = 0
    private var buffer: UInt32 = 0

    private struct Uploaded {
        var name: UInt32
        weak var identity: RAVETexture.Identity?
    }
    private var textures: [ObjectIdentifier: Uploaded] = [:]

    /// A device that draws with a context of the caller's. `withCurrent` runs its argument with that context current,
    /// and answers whether it could; the default is for a context that always is.
    public init(loader: RAVEGLLoader, dialect: RAVEGLDialect = .openGLES2,
                withCurrent: @escaping (() -> Void) -> Bool = { $0(); return true }) throws(RAVEGLError) {
        let gl = try RAVEGLFunctions(loader, dialect)
        var made: Result<(Program, Program), RAVEGLError> = .failure(.noContext("it can't be made current"))
        var (array, buffer): (UInt32, UInt32) = (0, 0)
        var renderer = ""
        _ = withCurrent {
            do throws(RAVEGLError) {
                made = .success((try Self.program(gl, dialect, isTextured: false), try Self.program(gl, dialect, isTextured: true)))
            } catch {
                made = .failure(error)
                return
            }
            if let name = gl.getString(GL.renderer) { renderer = String(cString: name) }
            gl.genVertexArrays?(1, &array)
            gl.genBuffers(1, &buffer)
        }
        (plain, textured) = try made.get()
        (self.gl, self.withCurrent) = (gl, withCurrent)
        (vertexArray, self.buffer) = (array, buffer)
        self.renderer = renderer
    }

    deinit {
        _ = withCurrent {
            for texture in textures.values {
                var name = texture.name
                gl.deleteTextures(1, &name)
            }
            gl.deleteBuffers(1, &buffer)
            if vertexArray != 0 { gl.deleteVertexArrays?(1, &vertexArray) }
            gl.deleteProgram(plain.name)
            gl.deleteProgram(textured.name)
        }
    }

    // MARK: Shaders

    private static let attributes = ["position", "color", "coordinate", "diffuse", "specular"]

    private static func program(_ gl: RAVEGLFunctions, _ dialect: RAVEGLDialect, isTextured: Bool) throws(RAVEGLError) -> Program {
        let isES = dialect == .openGLES2
        let vertexHead = isES ? "#version 100\n" : "#version 330 core\n#define attribute in\n#define varying out\n"
        let fragmentHead = isES
            ? "#version 100\n#ifdef GL_FRAGMENT_PRECISION_HIGH\nprecision highp float;\n#else\nprecision mediump float;\n#endif\n#define result gl_FragColor\n"
            : "#version 330 core\n#define varying in\n#define texture2D texture\nout vec4 result;\n"
        let define = isTextured ? "#define TEXTURED\n" : ""
        let vertex = try shader(gl, GL.vertexShader, vertexHead + define + vertexSource)
        defer { gl.deleteShader(vertex) }
        let fragment = try shader(gl, GL.fragmentShader, fragmentHead + define + fragmentSource)
        defer { gl.deleteShader(fragment) }
        let name = gl.createProgram()
        gl.attachShader(name, vertex)
        gl.attachShader(name, fragment)
        for (index, attribute) in attributes.enumerated() { gl.bindAttribute(name, UInt32(index), attribute) }
        gl.linkProgram(name)
        var status: Int32 = 0
        gl.programQuery(name, GL.linkStatus, &status)
        guard status != 0 else {
            let log = Self.log { gl.programLog(name, $0, nil, $1) }
            gl.deleteProgram(name)
            throw .shader(log)
        }
        return Program(name: name, scale: gl.uniformLocation(name, "scale"), interpolates: gl.uniformLocation(name, "interpolates"),
                       image: gl.uniformLocation(name, "image"), decal: gl.uniformLocation(name, "decal"),
                       modulate: gl.uniformLocation(name, "modulate"), highlight: gl.uniformLocation(name, "highlight"))
    }

    private static func shader(_ gl: RAVEGLFunctions, _ kind: UInt32, _ source: String) throws(RAVEGLError) -> UInt32 {
        let name = gl.createShader(kind)
        source.withCString { text in
            var pointer: UnsafePointer<CChar>? = text
            gl.shaderSource(name, 1, &pointer, nil)
        }
        gl.compileShader(name)
        var status: Int32 = 0
        gl.shaderQuery(name, GL.compileStatus, &status)
        guard status != 0 else {
            let log = Self.log { gl.shaderLog(name, $0, nil, $1) }
            gl.deleteShader(name)
            throw .shader(log)
        }
        return name
    }

    private static func log(_ read: (Int32, UnsafeMutablePointer<CChar>?) -> Void) -> String {
        var text = [CChar](repeating: 0, count: 1024)
        text.withUnsafeMutableBufferPointer { read(Int32($0.count), $0.baseAddress) }
        return String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Positions are in pixels from the top left, and the top row is drawn as OpenGL's bottom one, so that it's read
    /// first. The farthest depth stays nearer than what a frame is cleared to.
    private static let vertexSource = """
        attribute vec3 position;
        attribute vec4 color;
        uniform vec2 scale;
        varying vec4 mixedColor;
        #ifdef TEXTURED
        attribute vec3 coordinate;
        attribute vec3 diffuse;
        attribute vec3 specular;
        varying vec3 mixedCoordinate;
        varying vec3 mixedDiffuse;
        varying vec3 mixedSpecular;
        #endif
        void main() {
            gl_Position = vec4(position.xy * scale - 1.0, clamp(position.z, 0.0, 1.0) * 1.9999 - 1.0, 1.0);
            mixedColor = color;
        #ifdef TEXTURED
            mixedCoordinate = coordinate;
            mixedDiffuse = diffuse;
            mixedSpecular = specular;
        #endif
        }
        """

    /// What `RAVEContext` does to a pixel, in the same order.
    private static let fragmentSource = """
        varying vec4 mixedColor;
        uniform float interpolates;
        #ifdef TEXTURED
        varying vec3 mixedCoordinate;
        varying vec3 mixedDiffuse;
        varying vec3 mixedSpecular;
        uniform sampler2D image;
        uniform float decal;
        uniform float modulate;
        uniform float highlight;
        #endif
        void main() {
            vec4 shade = mixedColor;
        #ifdef TEXTURED
            float w = mixedCoordinate.z == 0.0 ? 1.0 : 1.0 / mixedCoordinate.z;
            vec4 texel = texture2D(image, fract(mixedCoordinate.xy * w));
            vec4 over = vec4(texel.rgb * texel.a + shade.rgb * (1.0 - texel.a), shade.a);
            shade = mix(vec4(texel.rgb, texel.a * shade.a), over, decal);
            shade.rgb *= mix(vec3(1.0), mixedDiffuse, modulate);
            shade.rgb += mixedSpecular * highlight;
        #endif
            shade = clamp(shade, 0.0, 1.0);
            if (shade.a <= 0.0 && (interpolates > 0.5 || shade.r + shade.g + shade.b <= 0.0)) discard;
            result = shade;
        }
        """

    // MARK: Drawing

    /// Draws batches into the framebuffer that is bound, the context being current.
    func draw(_ batches: ArraySlice<RAVEGLBatch>, width: Int, height: Int) {
        guard !batches.isEmpty else { return }
        gl.bindVertexArray?(vertexArray)
        gl.bindBuffer(GL.arrayBuffer, buffer)
        for capability in [GL.cullFace, GL.scissorTest, GL.stencilTest] { gl.disable(capability) }
        gl.enable(GL.blend)
        gl.activeTexture(GL.texture0)
        for batch in batches {
            let texture = batch.key.texture
            let program = texture == nil ? plain : textured
            gl.useProgram(program.name)
            gl.uniform2f(program.scale, 2 / Float(width), 2 / Float(height))
            let interpolates = batch.key.blend == .interpolated
            gl.uniform1f(program.interpolates, interpolates ? 1 : 0)
            gl.blendFuncSeparate(interpolates ? GL.sourceAlpha : GL.one, GL.oneMinusSourceAlpha, GL.one, GL.oneMinusSourceAlpha)
            if let depth = batch.key.depth {
                gl.enable(GL.depthTest)
                gl.depthMask(1)
                // OpenGL's functions are RAVE's, in order: none is as always.
                gl.depthFunc(depth == .none ? GL.always : GL.never + depth.rawValue)
            } else {
                gl.disable(GL.depthTest)
            }
            if let texture {
                gl.bindTexture(GL.texture2D, name(of: texture))
                gl.uniform1i(program.image, 0)
                let operation = batch.key.operation
                gl.uniform1f(program.decal, operation.contains(.decal) ? 1 : 0)
                gl.uniform1f(program.modulate, operation.contains(.modulate) ? 1 : 0)
                gl.uniform1f(program.highlight, operation.contains(.highlight) ? 1 : 0)
            }
            let sizes: [Int32] = texture == nil ? [3, 4] : [3, 4, 3, 3, 3]
            let stride = sizes.reduce(0, +)
            var offset: Int32 = 0
            for (index, size) in sizes.enumerated() {
                gl.enableAttribute(UInt32(index))
                gl.attributePointer(UInt32(index), size, GL.float, 0, stride * 4, UnsafeRawPointer(bitPattern: Int(offset) * 4))
                offset += size
            }
            batch.vertices.withUnsafeBytes { gl.bufferData(GL.arrayBuffer, $0.count, $0.baseAddress, GL.streamDraw) }
            gl.drawArrays(GL.triangles, 0, Int32(batch.vertices.count) / stride)
            for index in sizes.indices { gl.disableAttribute(UInt32(index)) }
        }
        gl.bindTexture(GL.texture2D, 0)
        gl.bindBuffer(GL.arrayBuffer, 0)
        gl.bindVertexArray?(0)
        gl.useProgram(0)
    }

    /// A texture's name, uploading it the first time. Those no one has any more go.
    private func name(of texture: RAVETexture) -> UInt32 {
        let key = ObjectIdentifier(texture.identity)
        if let known = textures[key], known.identity === texture.identity { return known.name }
        for (old, uploaded) in textures where uploaded.identity == nil {
            var name = uploaded.name
            gl.deleteTextures(1, &name)
            textures[old] = nil
        }
        var name: UInt32 = 0
        gl.genTextures(1, &name)
        gl.bindTexture(GL.texture2D, name)
        // The shader repeats it: OpenGL ES 2.0 repeats only sizes that are powers of two.
        for (parameter, value) in [(GL.minFilter, GL.nearest), (GL.magFilter, GL.nearest), (GL.wrapS, GL.clampToEdge), (GL.wrapT, GL.clampToEdge)] {
            gl.texParameter(GL.texture2D, parameter, value)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(texture.pixels.count * 4)
        // v goes up from the bottom row, which OpenGL takes first.
        for row in stride(from: texture.height - 1, through: 0, by: -1) {
            for pixel in texture.pixels[row * texture.width ..< (row + 1) * texture.width] {
                bytes.append(UInt8(truncatingIfNeeded: pixel >> 16))
                bytes.append(UInt8(truncatingIfNeeded: pixel >> 8))
                bytes.append(UInt8(truncatingIfNeeded: pixel))
                bytes.append(UInt8(truncatingIfNeeded: pixel >> 24))
            }
        }
        gl.pixelStore(GL.unpackAlignment, 4)
        gl.texImage(GL.texture2D, 0, Int32(GL.rgba), Int32(texture.width), Int32(texture.height), 0, GL.rgba, GL.unsignedByte, bytes)
        textures[key] = Uploaded(name: name, identity: texture.identity)
        return name
    }
}

/// Triangles drawn with one state: each vertex's position in pixels and depth from 0 to 1, its color and, with a
/// texture, where it is in it, divided by w, with 1 / w, and its diffuse and specular colors.
struct RAVEGLBatch {
    struct Key {
        /// Nil to compare no depths and keep none.
        var depth: RAVEDepthFunction?
        var blend: RAVEBlend
        var operation: RAVETextureOperation
        var texture: RAVETexture?

        func isSame(as other: Key) -> Bool {
            depth == other.depth && blend == other.blend && operation == other.operation
                && texture?.identity === other.texture?.identity
        }
    }

    var key: Key
    var vertices: [Float] = []
}
