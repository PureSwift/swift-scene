#if canImport(Metal)
import Metal
import Testing
@testable import SceneMetal

/// GLSL made Metal's language, compiled by Metal, and run for what it gives.
@Suite("GLSL translation", .enabled("Needs a GPU") { MTLCreateSystemDefaultDevice() != nil })
struct GLSLTranslatorTests {

    /// Compiles a fragment shader and gives the colour it draws.
    private func color(_ body: String, functions: String = "") throws -> SIMD4<Float> {
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        let context = MetalGL(device: device, queue: queue)
        let vertex = try context.compile("""
            #version 330 core
            out vec2 v_uv;
            void main() {
                vec2 corner = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
                v_uv = corner;
                gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
            }
            """, stage: .vertex).get()
        let fragment = try context.compile("#version 330 core\nin vec2 v_uv;\nout vec4 o_color;\n\(functions)\nvoid main() {\n\(body)\n}", stage: .fragment).get()
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex.function
        descriptor.fragmentFunction = fragment.function
        descriptor.colorAttachments[0].pixelFormat = .rgba32Float
        let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let target = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 1, height: 1, mipmapped: false)
        target.usage = .renderTarget
        target.storageMode = .private
        let texture = try #require(device.makeTexture(descriptor: target)), buffer = try #require(device.makeBuffer(length: 256))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0.5, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        let commands = try #require(queue.makeCommandBuffer()), encoder = try #require(commands.makeRenderCommandEncoder(descriptor: pass))
        encoder.setRenderPipelineState(pipeline)
        var frame = SIMD4<Float>(1, 1, 0, 0)
        encoder.setVertexBytes(&frame, length: 16, index: MetalShaderSource.frameBuffer)
        encoder.setFragmentBytes(&frame, length: 16, index: MetalShaderSource.frameBuffer)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        let blit = try #require(commands.makeBlitCommandEncoder())
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: 1, height: 1, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: 256, destinationBytesPerImage: 256)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return buffer.contents().load(as: SIMD4<Float>.self)
    }

    @Test func preprocesses() throws {
        #expect(try color("""
            #if defined(TWO) && VALUE * 2 == 6
            o_color = vec4(ADD(1.0, max(2.0, 0.5)), TWO, 0.0, 1.0);
            #elif defined TWO
            o_color = vec4(1.0);
            #else
            nonsense
            #endif
            """, functions: "#define TWO 2.0\n#define VALUE 3\n#define ADD(a, b) \\\n ((a) + (b))\n#ifndef TWO\n#error no\n#endif") == SIMD4(3, 2, 0, 1))
    }

    @Test func changesParametersAndArrays() throws {
        #expect(try color("""
            float a = 1.0;
            vec3 b;
            change(a, b);
            float list[3] = float[3](1.0, 2.0, 3.0);
            o_color = vec4(a, b.y, sum(list) + sum(K), pick(Pair(7.0, vec2(1.0, 2.0))));
            """, functions: """
            struct Pair { float half; vec2 rest; };
            const float K[3] = float[](10.0, 20.0, 30.0);
            const int N = 3;
            float sum(float values[N]);
            void change(inout float a, out vec3 b) { a += 4.0; b = vec3(0.0, 9.0, 0.0); }
            float sum(float values[N]) { float s = 0.0; for (int i = 0; i < N; ++i) s += values[i]; return s; }
            float pick(const in Pair p) { return p.half + p.rest.t; }
            """) == SIMD4(5, 9, 66, 9))
    }

    @Test func hasGLSLsFunctions() throws {
        #expect(try color("o_color = vec4(mod(-1.0, 3.0), mod(vec2(5.5), 2.0).x, float(all(lessThan(vec2(1.0), vec2(2.0)))), vec2(vec3(4.0)).y);")
            == SIMD4(2, 1.5, 1, 4))
        // Metal's matrices are as GLSL's, by columns.
        #expect(try color("mat2 m = mat2(1.0, 2.0, 3.0, 4.0); o_color = vec4(m * vec2(1.0, 0.0), vec2(1.0, 0.0) * m);") == SIMD4(1, 2, 1, 3))
        let turned = try color("""
            mat4 m = mat4(2.0, 0.0, 1.0, 0.0,  0.0, 3.0, 0.0, 0.25,  1.0, 0.0, 4.0, 0.0,  5.0, 6.0, 7.0, 1.0);
            vec4 v = inverse(m) * (m * vec4(1.0, 2.0, 3.0, 4.0));
            mat3 n = mat3(m);
            o_color = v + vec4(inverse(n) * (n * vec3(1.0)) - 1.0, 0.0);
            """)
        for (a, b) in zip([turned.x, turned.y, turned.z, turned.w], [1, 2, 3, 4] as [Float]) { #expect(abs(a - b) < 1e-4) }
        let angles = try color("o_color = vec4(atan(1.0, -1.0), radians(180.0), fract(1.25), isnan(sqrt(-v_uv.x)) ? 1.0 : 0.0);")
        #expect(abs(angles.x - 2.3561945) < 1e-5 && abs(angles.y - 3.1415927) < 1e-5 && angles.z == 0.25 && angles.w == 1)
    }

    /// What's discarded isn't drawn, though more follows it.
    @Test func discards() throws {
        #expect(try color("float a = 0.25; if (a < 0.5) discard; a = 1.0; o_color = vec4(a);") == SIMD4(0, 0, 0.5, 0))
        #expect(try color("if (v_uv.x > 9.0) discard; else o_color = vec4(1.0); o_color.x = least(0.25);",
                          functions: "float least(float a) { if (a < 0.5) discard; return a; }") == SIMD4(0, 0, 0.5, 0))
        #expect(try color("float a = 0.75; if (a < 0.5) discard; a = 1.0; o_color = vec4(a);") == SIMD4(repeating: 1))
    }

    @Test func namesWhereItsWrong() throws {
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        let context = MetalGL(device: device, queue: queue)
        func error(_ source: String) -> String {
            guard case .failure(let error) = context.compile(source, stage: .fragment) else { return "" }
            return error.description
        }
        #expect(error("out vec4 c;\nvoid main() {\n  c = missing;\n}").hasPrefix("ERROR: 0:3: "))
        #expect(error("out vec4 c;\nwrong x;\nvoid main() {}").contains("0:2"))
        #expect(error("#if 1\nvoid main() {}").contains("#endif"))
    }

    @Test func takesSamplersFromStructs() throws {
        let shader = try GLSLTranslator.translate("""
            struct Textures { sampler2D base; sampler2D other; sampler2D last; };
            uniform Textures textures;
            uniform sampler2D u_plain;
            uniform sampler2D u_unreached;
            out vec4 c;
            vec4 unreached() { return texture(u_unreached, vec2(0.0)); }
            vec4 reached() { return texture(textures.last, vec2(0.0)); }
            void main() { c = texture(u_plain, vec2(0.0)) + texture(textures.base, vec2(0.0)) + reached(); }
            """, stage: .fragment)
        #expect(shader.samplers == ["u_plain", "textures.base", "textures.last"])
        let device = try #require(MTLCreateSystemDefaultDevice())
        #expect(throws: Never.self) { try device.makeLibrary(source: shader.source, options: nil) }
    }

    @Test func mixesNumbersInConstructors() throws {
        #expect(try color("o_color = vec4(ivec2(1, 2), 3, 4.5);") == SIMD4(1, 2, 3, 4.5))
        #expect(try color("o_color = vec4(vec3(ivec2(1, 2), 3.0), true);") == SIMD4(1, 2, 3, 1))
    }

    @Test func comparesVectorsWhole() throws {
        #expect(try color("""
            vec3 a = vec3(1.0, 2.0, 3.0);
            bool isSame = a == vec3(1.0, 2.0, 3.0), isOther = vec3(a.xy, 4.0) != a && 1 != 2;
            o_color = vec4(isSame, isOther, a.xy == vec2(1.0, 3.0) ? 1.0 : 0.0, (a == a) == (a.x == 2.0) ? 1.0 : 0.5);
            """) == SIMD4(1, 1, 0, 0.5))
    }

    @Test func laysOutUniforms() throws {
        let shader = try GLSLTranslator.translate("""
            struct S { float a; vec3 b; };
            uniform float u_x;
            uniform vec3 u_y;
            uniform float u_unread;
            uniform S u_s;
            uniform mat4 u_m[2];
            out vec4 c;
            void main() { c = u_m[1] * vec4(u_s.b * u_x, u_s.a) + vec4(u_y, 1.0); }
            """, stage: .fragment)
        #expect(shader.uniforms.map(\.name) == ["u_x", "u_y", "u_s.a", "u_s.b", "u_m"])
        #expect(shader.uniforms.map(\.offset) == [0, 16, 32, 48, 64])
        #expect(shader.uniformSize == 192)
    }

    @Test func callsCompiledFunctions() throws {
        let source = """
            #pragma scene_metal surface f7 appSurface
            #ifndef SCENE_METAL
            #define realitykit_metal_surface_f7(a, b)
            #endif
            struct P { float x; };
            uniform sampler2D u_a;
            uniform sampler2D u_b;
            out vec4 c;
            void main() {
                P p;
                p.x = texture(u_a, vec2(0.5)).r + texture(u_b, vec2(0.5)).r;
                realitykit_metal_surface_f7(p, scene_metal_half(u_b));
                c = vec4(p.x);
            }
            """
        let shader = try GLSLTranslator.translate(source, stage: .fragment)
        #expect(shader.functions == ["f7"] && shader.halves == ["u_b"] && shader.samplers == ["u_a", "u_b"])
        // The function's declared for the linker to find, and it's given the texture again as halves, after the samplers' own.
        #expect(shader.source.contains("[[visible]] void appSurface(realitykit::surface_parameters);"))
        #expect(shader.source.contains("realitykit_metal_surface_f7 ( p , _h_u_b )") && shader.source.contains("texture2d<half> _t2 [[texture(2)]]"))
        // Its own samplers share places, which leaves the function's their room.
        #expect(shader.sharesSamplers && shader.source.contains("array<sampler, 8> _s [[sampler(0)]]") && !shader.source.contains("sampler _s0"))
        // Without the line that names one, the call's to nothing, as on OpenGL.
        let plain = try GLSLTranslator.translate(source.replacing("#pragma scene_metal surface f7 appSurface", with: "").replacing("#ifndef SCENE_METAL", with: "#ifndef NOTHING"), stage: .fragment)
        #expect(plain.functions.isEmpty && plain.halves.isEmpty && !plain.sharesSamplers && plain.source.contains("sampler _s0"))
    }
}
#endif
