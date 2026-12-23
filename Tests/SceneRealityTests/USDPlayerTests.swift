#if canImport(Metal)
import Foundation
import Metal
import SceneCore
import SceneFormats
import SceneReality
import SceneRealityUSD
import SceneUSDKit
import Testing

/// `USDPlayer`, against what Apple's was measured to give on a Mac.
@Suite struct USDPlayerTests {

    /// Every kind of thing a frame gave, taken out of it.
    struct Taken {
        var meshes: [USDPlayer.MeshData] = [], meshUpdates: [USDPlayer.MeshData.Update] = []
        var materials: [USDPlayer.MaterialData] = [], textures: [USDPlayer.TextureData] = []
        var deformations: [USDPlayer.DeformationData] = [], deformationUpdates: [USDPlayer.DeformationData.Update] = []
        var meshRemovals: [USDPlayer.MeshID] = [], materialRemovals: [USDPlayer.MaterialID] = [], textureRemovals: [USDPlayer.TextureID] = []
        var errors: [String] = []

        func mesh(_ path: String) -> USDPlayer.MeshData? { meshes.first { $0.primPath == path } }
        func material(_ path: String) -> USDPlayer.MaterialData? { materials.first { $0.primPath == path } }
    }

    func take(_ player: USDPlayer, _ time: USDStage.TimeCode = 0.0) -> Taken? {
        guard var frame = player.update(timeCode: time) else { return nil }
        var taken = Taken()
        for id in frame.meshAdditions { if let data = frame.takeMeshAddition(id: id) { taken.meshes.append(data) } }
        for id in frame.meshUpdates { if let data = frame.takeMeshUpdate(id: id) { taken.meshUpdates.append(data) } }
        for id in frame.materialAdditions { if let data = frame.takeMaterialAddition(id: id) { taken.materials.append(data) } }
        for id in frame.textureAdditions { if let data = frame.takeTextureAddition(id: id) { taken.textures.append(data) } }
        for id in frame.deformationAdditions { if let data = frame.takeDeformationAddition(id: id) { taken.deformations.append(data) } }
        for id in frame.deformationUpdates { if let data = frame.takeDeformationUpdate(id: id) { taken.deformationUpdates.append(data) } }
        (taken.meshRemovals, taken.materialRemovals, taken.textureRemovals) = (frame.meshRemovals, frame.materialRemovals, frame.textureRemovals)
        taken.errors = frame.errors.map(\.localizedDescription)
        // Each is there once.
        for id in frame.meshAdditions { #expect(frame.takeMeshAddition(id: id) == nil) }
        return taken
    }

    static func stage(_ body: String, up: String = "Y", metres: String = "1") throws -> USDStage {
        try USDStage(string: "#usda 1.0\n(\n upAxis = \"\(up)\"\n metersPerUnit = \(metres)\n)\n\(body)")
    }

    static let quad = """
        int[] faceVertexCounts = [4]
        int[] faceVertexIndices = [0, 1, 2, 3]
        point3f[] points = [(0,0,0), (1,0,0), (1,1,0), (0,1,0)]
        """

    func indices(_ mesh: USDPlayer.MeshData) -> [UInt32] {
        mesh.indexData.withUnsafeBytes { bytes in stride(from: 0, to: bytes.count, by: 4).map { bytes.loadUnaligned(fromByteOffset: $0, as: UInt32.self) } }
    }

    func floats(_ data: Data) -> [Float] {
        data.withUnsafeBytes { bytes in stride(from: 0, to: bytes.count, by: 4).map { bytes.loadUnaligned(fromByteOffset: $0, as: Float.self) } }
    }

    @Test func laysMeshesOut() throws {
        let player = USDPlayer(stage: try Self.stage("""
            def Xform "World"
            {
             double3 xformOp:translate = (1,2,3)
             uniform token[] xformOpOrder = ["xformOp:translate"]
             def Mesh "Q"
             {
            \(Self.quad)
             }
            }
            """, up: "Z", metres: "0.01"))
        let first = try #require(take(player)), mesh = try #require(first.mesh("/World/Q"))
        #expect(indices(mesh) == [0, 1, 2, 0, 2, 3])
        #expect(mesh.descriptor.vertexCapacity == 4 && mesh.descriptor.indexType == .uint32)
        #expect(mesh.descriptor.vertexAttributes == [.init(semantic: .normal, format: .float3, layoutIndex: 0, offset: 0),
                                                     .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 16)])
        #expect(mesh.descriptor.vertexLayouts == [.init(bufferIndex: 0, bufferOffset: 0, bufferStride: 32)])
        #expect(floats(mesh.vertexData[0]).suffix(8) == [0, 0, 1, 0, 0, 1, 0, 0])
        let place = mesh.instanceTransforms[0].columns.3
        #expect(mesh.instanceTransforms.count == 1 && length(SIMD3(place.x, place.y, place.z) - SIMD3(0.01, 0.03, -0.02)) < 1e-6)
        #expect(mesh.parts.map(\.indexCount) == [6] && mesh.parts[0].bounds.max == SIMD3(1, 1, 0))
        #expect(mesh.assignedMaterials == first.materials.map(\.id))
        #expect(first.material("/__HdRKit__/defaultSurface/__noVertexColors__")?.shaderGraph.nodes.keys.sorted()
            == ["Arguments", "Result", "diffuseColor_3", "node_0", "specularColor_2", "useSpecularWorkflow_1"])
        // Nothing changes by itself, nor for the default time, when nothing's animated.
        #expect(take(player) == nil && take(player, 24.0) == nil && take(player, .default) == nil)
    }

    private func length(_ v: SIMD3<Float>) -> Float { (v * v).sum().squareRoot() }

    @Test func splitsPointsWhereTheirFacesDiffer() throws {
        let stage = try Self.stage("""
            def Cube "Cube"
            {
            }
            def Mesh "Left"
            {
             int[] faceVertexCounts = [3]
             int[] faceVertexIndices = [0, 1, 2]
             point3f[] points = [(0,0,0), (0,1,0), (1,0,0)]
             uniform token orientation = "leftHanded"
            }
            def Mesh "Bent"
            {
             int[] faceVertexCounts = [4, 4]
             int[] faceVertexIndices = [0, 1, 2, 3, 1, 4, 5, 2]
             point3f[] points = [(0,0,0), (1,0,0), (1,1,0), (0,1,0), (1,0,1), (1,1,1)]
            }
            """)
        let taken = try #require(take(USDPlayer(stage: stage)))
        #expect(taken.mesh("/Cube")?.descriptor.vertexCapacity == 24 && taken.mesh("/Cube")?.descriptor.indexCapacity == 36)
        let left = try #require(taken.mesh("/Left"))
        #expect(indices(left) == [2, 1, 0] && floats(left.vertexData[0])[2] == 1)
        let bent = try #require(taken.mesh("/Bent"))
        #expect(bent.descriptor.vertexCapacity == 8 && indices(bent) == [0, 1, 2, 0, 2, 3, 6, 4, 5, 6, 5, 7])
    }

    @Test func putsColorsInTheirPlace() throws {
        let taken = try #require(take(USDPlayer(stage: try Self.stage("""
            def Cube "One"
            {
             color3f[] primvars:displayColor = [(1,0,0)]
            }
            def Mesh "Each"
            {
            int[] faceVertexCounts = [3]
            int[] faceVertexIndices = [0, 1, 2]
            point3f[] points = [(0,0,0), (1,0,0), (1,1,0)]
             color3f[] primvars:displayColor = [(1,0,0),(0,1,0),(0,0,1)] (
              interpolation = "vertex"
             )
             texCoord2f[] primvars:st = [(0.1,0.2),(0.3,0.4),(0.5,0.9)] (
              interpolation = "vertex"
             )
            }
            """))))
        let one = try #require(taken.mesh("/One")), each = try #require(taken.mesh("/Each"))
        #expect(one.descriptor.vertexLayouts == [.init(bufferIndex: 0, bufferOffset: 0, bufferStride: 32),
                                                 .init(bufferIndex: 0, bufferOffset: 768, bufferStride: 16, stepFunction: .constant, stepRate: 0)])
        #expect(one.vertexData.map(\.count) == [784] && floats(one.vertexData[0]).suffix(4) == [1, 0, 0, 1])
        #expect(each.descriptor.vertexAttributes.map(\.semantic) == [.bitangent, .color, .normal, .position, .tangent, .uv0])
        #expect(each.descriptor.vertexAttributes.map(\.offset) == [0, 16, 32, 48, 64, 80] && each.vertexData[0].count == 288)
        let last = Array(floats(each.vertexData[0]).suffix(24))
        let expected: [Float] = [-0.7071067, 0.7071068, 0, 0, 0, 0, 1, 1, 0, 0, 1, 0, 1, 1, 0, 0, 0.92847675, -0.37139073, 0, 0, 0.5, 0.9, 0, 0]
        for (value, wanted) in zip(last, expected) { #expect(abs(value - wanted) < 1e-5) }
        #expect(taken.materials.map(\.primPath).sorted() == ["/__HdRKit__/defaultSurface/__useVertexColors__"])
    }

    @Test func sharesInstances() throws {
        let taken = try #require(take(USDPlayer(stage: try Self.stage("""
            def Xform "World"
            {
             def PointInstancer "PI"
             {
              int[] protoIndices = [0,0,0]
              point3f[] positions = [(0,0,0),(1,0,0),(2,0,0)]
              rel prototypes = </World/PI/Proto>
              def Mesh "Proto"
              {
            \(Self.quad)
              }
             }
             def "I1" (
              instanceable = true
              references = </Src>
             )
             {
              double3 xformOp:translate = (5,0,0)
              uniform token[] xformOpOrder = ["xformOp:translate"]
             }
             def "I2" (
              instanceable = true
              references = </Src>
             )
             {
              double3 xformOp:translate = (6,0,0)
              uniform token[] xformOpOrder = ["xformOp:translate"]
             }
            }
            def Xform "Src"
            {
             def Mesh "M"
             {
            \(Self.quad)
             }
            }
            """))))
        func across(_ path: String) -> [Float]? { taken.mesh(path)?.instanceTransforms.map(\.columns.3.x) }
        #expect(taken.meshes.count == 3 && across("/Src/M") == [0])
        #expect(across("/World/PI/proto0_Proto_id0") == [0, 1, 2])
        #expect(across("/World/I1/proto_M_id0") == [5, 6])
    }

    static func textured(_ file: String) -> String {
        """
        def Mesh "Q" (
         prepend apiSchemas = ["MaterialBindingAPI"]
        )
        {
        \(quad)
         rel material:binding = </M>
        }
        def Material "Unused"
        {
        }
        def Material "M"
        {
         token outputs:surface.connect = </M/S.outputs:surface>
         def Shader "S"
         {
          uniform token info:id = "UsdPreviewSurface"
          normal3f inputs:normal.connect = </M/T.outputs:rgb>
          float inputs:roughness = 0.25
          token outputs:surface
         }
         def Shader "T"
         {
          uniform token info:id = "UsdUVTexture"
          asset inputs:file = @\(file)@
          float2 inputs:st.connect = </M/R.outputs:result>
          token inputs:wrapS = "repeat"
          float3 outputs:rgb
         }
         def Shader "R"
         {
          uniform token info:id = "UsdPrimvarReader_float2"
          string inputs:varname = "st"
          float2 outputs:result
         }
        }
        """
    }

    @Test func givesMaterialsWithTheirTextures() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "USDPlayerTests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pixels: [UInt8] = [0, 0, 128, 255, 60, 0, 128, 255, 120, 0, 128, 255, 180, 0, 128, 255,
                               0, 80, 128, 255, 60, 80, 128, 255, 120, 80, 128, 255, 180, 80, 128, 255]
        let file = folder.appending(path: "t.png")
        try Data(PNGEncoder.encode(ImageBuffer(width: 4, height: 2, format: .rgba8, pixels: pixels))).write(to: file)
        let stage = try Self.stage(Self.textured(file.path)), player = USDPlayer(stage: stage)
        let taken = try #require(take(player)), material = try #require(taken.material("/M")), texture = try #require(taken.textures.first)
        // Only what's bound is given.
        #expect(taken.materials.count == 1 && taken.errors == [])
        #expect(texture.assetPath == file.path && texture.descriptor.pixelFormat == .rgba8Unorm_srgb && texture.descriptor.textureUsage == .shaderRead)
        #expect(texture.layout.map(\.dataOffset) == [0, 32, 40] && texture.layout.map(\.byteCountPerRow) == [16, 8, 4])
        #expect(texture.layout.map(\.byteCountPerImage) == [32, 8, 4] && Array(texture.data.prefix(32)) == pixels)
        let name = try #require(material.assignedTextures.keys.first)
        #expect(name.hasPrefix("normal_") && material.assignedTextures == [name: texture.id])
        // The graph reads coordinates by RealityKit's name, and wraps as MaterialX says it.
        let graph = material.shaderGraph
        func definition(_ node: String) -> String? { if case .definition(let found)? = graph.nodes[node]?.data { found.name } else { nil } }
        #expect(["S", "T", "R", "convert"].map(definition)
            == ["ND_UsdPreviewSurface_surfaceshader", "ND_UsdUVTexture", "ND_geompropvalue_vector2", "ND_convert_color3_vector3"])
        func constant(_ node: String, _ port: String) -> ShaderGraph.Value? {
            guard let edge = graph.edges.first(where: { $0.inputNode == node && $0.inputPort == port }),
                  case .constant(let value)? = graph.nodes[edge.outputNode]?.data else { return nil }
            return value
        }
        #expect(constant("R", "geomprop") == .string("UV0") && constant("T", "wrapS") == .string("periodic") && constant("S", "roughness") == .float(0.25))
        #expect(graph.edges.contains { $0.outputNode == "Arguments" && $0.outputPort == name && $0.inputNode == "T" && $0.inputPort == "file" })
        #expect(graph.edges.contains { $0.outputNode == "S" && $0.inputNode == "Result" && $0.inputPort == "surface" })

        // An edited material is another one, which its mesh is told of, with the texture it had.
        try #require(stage.prim(at: "/M/S").attribute(named: "inputs:roughness")).setValue(Float(0.5))
        let edited = try #require(take(player)), changed = try #require(edited.material("/M"))
        #expect(edited.materialRemovals == [material.id] && changed.id != material.id && changed.assignedTextures == material.assignedTextures)
        #expect(edited.meshUpdates.map(\.assignedMaterials) == [[changed.id]] && edited.textures.isEmpty && edited.meshes.isEmpty)
        // Without the material there's no use for its texture.
        try stage.prim(at: "/M").setMetadata("active", value: false)
        let removed = try #require(take(player))
        #expect(removed.materialRemovals == [changed.id] && removed.textureRemovals == [texture.id])
        #expect(removed.materials.map(\.primPath) == ["/__HdRKit__/defaultSurface/__noVertexColors__"])
    }

    @Test func saysWhatIsMissing() throws {
        let taken = try #require(take(USDPlayer(stage: try Self.stage(Self.textured("/nowhere/gone.png")))))
        #expect(taken.errors.count == 1 && taken.errors[0].contains("gone.png") && taken.material("/M")?.assignedTextures == [:])
        #expect(taken.meshes.count == 1)
    }

    @Test func followsEditsAndTime() throws {
        let stage = try Self.stage("""
            def Cube "C"
            {
             double size = 2
             double3 xformOp:translate = (0, 0, 0)
             double3 xformOp:translate.timeSamples = { 0: (0, 0, 0), 24: (4, 0, 0) }
             uniform token[] xformOpOrder = ["xformOp:translate"]
            }
            """)
        let player = USDPlayer(stage: stage, gpuFamily: .apple7), first = try #require(take(player)?.meshes.first)
        let moved = try #require(take(player, 12.0)?.meshUpdates.first)
        #expect(moved.id == first.id && moved.instanceTransforms?.first?.columns.3.x == 2 && moved.vertexData == nil && moved.assignedMaterials == nil)
        try #require(stage.prim(at: "/C").attribute(named: "size")).setValue(4.0)
        let resized = try #require(take(player, 12.0)?.meshUpdates.first)
        #expect(resized.vertexData?.map(\.count) == [768] && resized.instanceTransforms == nil)
        try stage.prim(at: "/C").setMetadata("active", value: false)
        let off = try #require(take(player, 12.0))
        // The default material stays.
        #expect(off.meshRemovals == [first.id] && off.materialRemovals.isEmpty)
        try stage.prim(at: "/C").setMetadata("active", value: true)
        let on = try #require(take(player, 12.0))
        #expect(on.meshes.count == 1 && on.meshes[0].id != first.id && on.materials.isEmpty)
    }

    @Test func bendsMeshes() throws {
        let player = USDPlayer(stage: try Self.stage("""
            def SkelRoot "World"
            {
             def Skeleton "Skel" (
              prepend apiSchemas = ["SkelBindingAPI"]
             )
             {
              double3 xformOp:translate = (10,0,0)
              uniform token[] xformOpOrder = ["xformOp:translate"]
              uniform token[] joints = ["A", "A/B"]
              uniform matrix4d[] bindTransforms = [((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,0,0,1)), ((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,1,0,1))]
              uniform matrix4d[] restTransforms = [((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,0,0,1)), ((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,1,0,1))]
              rel skel:animationSource = </World/Skel/Anim>
              def SkelAnimation "Anim"
              {
               uniform token[] joints = ["A", "A/B"]
               float3[] translations.timeSamples = { 0: [(0,0,0),(0,1,0)], 24: [(0,0,0),(0,2,0)] }
               quatf[] rotations = [(1,0,0,0),(1,0,0,0)]
               half3[] scales = [(1,1,1),(1,1,1)]
               uniform token[] blendShapes = ["Up"]
               float[] blendShapeWeights.timeSamples = { 0: [0], 24: [0.75] }
              }
             }
             def Mesh "Q" (
              prepend apiSchemas = ["SkelBindingAPI"]
             )
             {
            \(Self.quad)
              double3 xformOp:translate = (0,5,0)
              uniform token[] xformOpOrder = ["xformOp:translate"]
              matrix4d primvars:skel:geomBindTransform = ((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,0,7,1))
              int[] primvars:skel:jointIndices = [0,0,1,1] (
               elementSize = 1
               interpolation = "vertex"
              )
              float[] primvars:skel:jointWeights = [1,1,1,1] (
               elementSize = 1
               interpolation = "vertex"
              )
              uniform token[] skel:blendShapes = ["Up"]
              rel skel:blendShapeTargets = </World/Q/Up>
              rel skel:skeleton = </World/Skel>
              def BlendShape "Up"
              {
               uniform vector3f[] offsets = [(0,0,1)]
               uniform int[] pointIndices = [2]
               uniform vector3f[] inbetweens:half = [(0,4,0)] (
                weight = 0.5
               )
              }
             }
            }
            """))
        let first = try #require(take(player))
        let mesh = try #require(first.meshes.first), bend = try #require(first.deformations.first)
        guard case .deformable(bend.id) = mesh.meshType else { Issue.record("\(mesh.meshType)"); return }
        let skin = try #require(bend.skinning), shapes = try #require(bend.blendShapes)
        #expect(skin.influencePerVertexCount == 1 && skin.influenceJointIndices == [0, 0, 1, 1] && skin.influenceWeights == [1, 1, 1, 1])
        // Joints are where they take the mesh in its own space, their inverses done already.
        #expect(skin.jointTransforms.map(\.columns.3) == [SIMD4(10, -5, 0, 1), SIMD4(10, -5, 0, 1)])
        #expect(skin.inverseBindPoses == [matrix_identity_float4x4, matrix_identity_float4x4] && skin.geometryBindTransform.columns.3.z == 7)
        #expect(shapes.weights == [0, 0] && shapes.positionOffsets == [[.zero, .zero, SIMD3(0, 4, 0), .zero], [.zero, .zero, SIMD3(0, 0, 1), .zero]])
        #expect(bend.renormalization == nil)
        let later = try #require(take(player, 24.0)), update = try #require(later.deformationUpdates.first)
        #expect(later.meshUpdates.isEmpty && update.id == bend.id && update.skinning?.influenceWeights == nil && update.blendShapes?.positionOffsets == nil)
        #expect(update.skinning?.jointTransforms?.map(\.columns.3) == [SIMD4(10, -5, 0, 1), SIMD4(10, -4, 0, 1)])
        #expect(update.blendShapes?.weights == [0.5, 0.5])
        #expect(take(player, 36.0) == nil)
    }

    @Test func leavesOutWhatIsNotSeen() throws {
        let taken = try #require(take(USDPlayer(stage: try Self.stage("""
            def Cube "Hidden"
            {
             token visibility = "invisible"
            }
            def Cube "Guide"
            {
             uniform token purpose = "guide"
            }
            def Cube "Shown"
            {
             uniform token purpose = "render"
            }
            """))))
        #expect(taken.meshes.map(\.primPath) == ["/Shown"] && taken.errors.count == 1 && taken.errors[0].contains("/Hidden"))
    }

    @Test func importsEnvironments() throws {
        let player = USDPlayer(stage: try Self.stage(""))
        let image = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [0, 0, 128, 255, 180, 80, 128, 255])
        let texture = try player.importCustomIBLTexture(data: Data(PNGEncoder.encode(image)))
        #expect(texture.descriptor.pixelFormat == .rgba16Float && texture.layout.map(\.byteCountPerRow) == [16] && texture.assetPath == "")
        // As Apple's: 0, 0, 0.457, 1 and 0.636, 0.3267, 0.4917, 1.
        let expected: [Float] = [0, 0, 0.457, 1, 0.636, 0.3267, 0.4917, 1]
        for (index, wanted) in expected.enumerated() {
            let bits = UInt32(texture.data[index * 2]) | UInt32(texture.data[index * 2 + 1]) << 8
            let exponent = (bits >> 10) + 112, fraction = (bits & 0x3FF) << 13
            let value = bits == 0 ? 0 : Float(bitPattern: exponent << 23 | fraction)
            #expect(abs(value - wanted) < 0.001)
        }
        #expect(throws: USDRenderError.self) { try player.importCustomIBLTexture(data: Data([1, 2, 3])) }
    }
}
#endif
