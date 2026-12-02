import SceneCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Ambient occlusion and light maps baked by tracing rays against the objects considered, as Model I/O's
// `generateAmbientOcclusion…` and `generateLightMap…` methods do.
//
// What follows Model I/O, as recorded (`Tests/SceneModelTests/Fixtures/oracle/operation-bake.json`):
// - the mesh's vertices are made unique first, so every corner of every triangle gets its own value;
// - the value goes into a float3 attribute (in a buffer of its own unless the mesh has the attribute), its three
//   components equal for occlusion;
// - `raysPerSample` rounds down to a square, `n × n` rays, and a quality `q` means `n = 8 + ⌊8q⌋`;
// - the rays are a uniform grid over the sphere, folded onto the hemisphere above the surface, so with an even `n`
//   every ray is traced twice and the occluded fraction moves in steps of `2 / n²`;
// - an attenuation factor `a` gives `1 − f^(1 + 2a)` for occluded fraction `f`, and leaves everything unoccluded
//   from `a = 1` up; below 0 it counts as 0;
// - only the fronts of triangles occlude, so a point inside a closed mesh is unoccluded;
// - the mesh doesn't occlude itself unless it's among the objects considered, and every object is placed by its
//   global transform.
// The ray directions are this implementation's own, so values differ from Model I/O's by a few steps; the recorded
// comparisons bound the difference.
//
// Light maps match Model I/O's exactly: each vertex sums its lights (a physically plausible light's irradiance times
// the cosine of incidence, unless the objects considered shadow it; an ambient light's color; any other light's
// irradiance, unshaded), clamped to 1, and is 1 with no lights. Baked textures are named `$ao-0` and set with the
// ambient occlusion semantic, light maps included, and a quality `q` makes them `128 × 2^round(4q)` texels a side.

/// The triangles of the objects considered, in world space, with a hierarchy for tracing rays against them.
struct BakeScene {
    let bvh: TriangleBVH
    /// The size of the scene, for offsetting ray origins off the surfaces they leave.
    let scale: Float

    init(objects: [ModelObject]) {
        var triangles: [Triangle] = []
        func add(_ object: ModelObject) {
            if let mesh = object as? ModelMesh { triangles += mesh.worldTriangles().map(\.triangle) }
            for child in object.childList { add(child) }
        }
        for object in objects { add(object) }
        bvh = TriangleBVH(triangles: triangles)
        scale = max(bvh.boundingBox.isEmpty ? 1 : bvh.boundingBox.extents.max(), 1e-3)
    }
}

extension ModelMesh {
    /// Each triangle of the mesh in world space, with the vertex index of each corner.
    func worldTriangles() -> [(triangle: Triangle, corners: SIMD3<Int>)] {
        guard let positions = attributeValues(named: VertexAttributeName.position)?.map(\.xyz) else { return [] }
        let world = ModelTransform.globalTransform(of: self, at: 0)
        let placed = positions.map { world.transformPoint($0) }
        return faces.flatMap { face -> [(triangle: Triangle, corners: SIMD3<Int>)] in
            guard face.count >= 3, face.allSatisfy({ $0 < placed.count }) else { return [] }
            return (1..<face.count - 1).map { i in
                (Triangle(placed[face[0]], placed[face[i]], placed[face[i + 1]]), SIMD3(face[0], face[i], face[i + 1]))
            }
        }
    }
}

/// How ambient occlusion is sampled at a point.
struct OcclusionSampler {
    /// Rays per side of the grid.
    let side: Int
    /// The exponent the occluded fraction is raised to, or nil when attenuation leaves everything unoccluded.
    let exponent: Float?

    init(raysPerSample: Int, attenuationFactor: Float) {
        side = max(1, Int(Double(max(raysPerSample, 1)).squareRoot()))
        let attenuation = max(attenuationFactor, 0)
        exponent = attenuation >= 1 ? nil : 1 + 2 * attenuation
    }

    init(quality: Float, attenuationFactor: Float) {
        let side = 8 + Int((8 * min(max(quality, 0), 1)).rounded(.down))
        self.init(raysPerSample: side * side, attenuationFactor: attenuationFactor)
    }

    /// The directions, around the z axis: a uniform grid over the sphere, folded onto the upper hemisphere.
    var directions: [SIMD3<Float>] {
        var result: [SIMD3<Float>] = []
        result.reserveCapacity(side * side)
        for i in 0..<side {
            let z = abs(1 - 2 * (Float(i) + 0.5) / Float(side))
            let radius = max(0, 1 - z * z).squareRoot()
            for j in 0..<side {
                let angle = 2 * Float.pi * Float(j) / Float(side)
                result.append(SIMD3(radius * cos(angle), radius * sin(angle), z))
            }
        }
        return result
    }

    /// The unoccluded fraction at `point` on a surface facing `normal`, after attenuation.
    func visibility(at point: SIMD3<Float>, normal: SIMD3<Float>, directions: [SIMD3<Float>], scene: BakeScene) -> Float {
        guard let exponent, !scene.bvh.isEmpty else { return 1 }
        let (tangent, bitangent) = Self.basis(normal)
        let origin = point + normal * (scene.scale * 1e-4)
        var occluded = 0
        for local in directions {
            let direction = tangent * local.x + bitangent * local.y + normal * local.z
            if scene.bvh.anyHit(Ray(origin: origin, direction: direction), minimum: scene.scale * 1e-5, frontOnly: true) { occluded += 1 }
        }
        let fraction = Float(occluded) / Float(directions.count)
        return 1 - pow(fraction, exponent)
    }

    /// Two unit vectors perpendicular to `normal` and to each other (Frisvad's construction, made branch-safe).
    static func basis(_ normal: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let sign: Float = normal.z >= 0 ? 1 : -1
        let a = -1 / (sign + normal.z)
        let b = normal.x * normal.y * a
        return (SIMD3(1 + sign * normal.x * normal.x * a, sign * b, -sign * normal.x),
                SIMD3(b, sign + normal.y * normal.y * a, -normal.y))
    }
}

extension ModelMesh {
    // MARK: Ambient occlusion to vertex colors

    /// Bakes ambient occlusion from `objects` into each vertex's float3 attribute named `name`
    /// (`generateAmbientOcclusionVertexColorsWithRaysPerSample:attenuationFactor:objectsToConsider:vertexAttributeNamed:`).
    /// Returns false when the mesh has no positions.
    @discardableResult
    public func generateAmbientOcclusionVertexColors(raysPerSample: Int, attenuationFactor: Float,
                                                     objectsToConsider objects: [ModelObject],
                                                     vertexAttributeNamed name: String) -> Bool {
        bakeOcclusion(OcclusionSampler(raysPerSample: raysPerSample, attenuationFactor: attenuationFactor), objects, name)
    }

    /// The same at a quality from 0 to 1 (`generateAmbientOcclusionVertexColorsWithQuality:…`): 64 rays at 0, up to
    /// 256 at 1.
    @discardableResult
    public func generateAmbientOcclusionVertexColors(quality: Float, attenuationFactor: Float,
                                                     objectsToConsider objects: [ModelObject],
                                                     vertexAttributeNamed name: String) -> Bool {
        bakeOcclusion(OcclusionSampler(quality: quality, attenuationFactor: attenuationFactor), objects, name)
    }

    private func bakeOcclusion(_ sampler: OcclusionSampler, _ objects: [ModelObject], _ name: String) -> Bool {
        guard vertexDescriptor.attribute(named: VertexAttributeName.position) != nil else { return false }
        makeVerticesUnique()
        let scene = BakeScene(objects: objects)
        let directions = sampler.directions
        var values = Array(repeating: SIMD4<Float>(1, 1, 1, 1), count: vertexCount)
        for (triangle, corners) in worldTriangles() {
            let cross = triangle.crossProduct
            let length = (cross * cross).sum().squareRoot()
            guard length > 0 else { continue }
            let normal = cross / length
            let centroid = triangle.centroid
            for (corner, point) in [(corners.x, triangle.a), (corners.y, triangle.b), (corners.z, triangle.c)] {
                // A corner shared by triangles at an angle would see the next face along a ray in its plane, so the
                // sample is pulled a little into its own triangle.
                let inside = point + (centroid - point) * 1e-3
                let value = sampler.visibility(at: inside, normal: normal, directions: directions, scene: scene)
                values[corner] = SIMD4(value, value, value, 1)
            }
        }
        writeBaked(values, named: name)
        return true
    }

    /// Writes per-vertex values to the attribute `name`, adding a float3 attribute in a buffer of its own if needed.
    func writeBaked(_ values: [SIMD4<Float>], named name: String) {
        if let attribute = vertexDescriptor.attribute(named: name), attribute.format.isValid {
            write(values, to: attribute)
        } else {
            appendBuffer(for: VertexAttribute(name: name, format: .float3, offset: 0, bufferIndex: vertexBuffers.count),
                         values: values)
        }
    }

    // MARK: Ambient occlusion to a texture

    /// Bakes ambient occlusion from `objects` into a one-channel texture of `size`, laid out by texture coordinates
    /// this unwraps into the attribute named `name`, and sets it on each submesh's material as the property
    /// `propertyName` (`generateAmbientOcclusionTextureWithSize:raysPerSample:attenuationFactor:objectsToConsider:
    /// vertexAttributeNamed:materialPropertyNamed:`). Texels no triangle covers stay 0.
    @discardableResult
    public func generateAmbientOcclusionTexture(size: SIMD2<Int32>, raysPerSample: Int, attenuationFactor: Float,
                                                objectsToConsider objects: [ModelObject], vertexAttributeNamed name: String,
                                                materialPropertyNamed propertyName: String) -> Bool {
        bakeOcclusionTexture(size, OcclusionSampler(raysPerSample: raysPerSample, attenuationFactor: attenuationFactor),
                             objects, name, propertyName)
    }

    /// The same at a quality from 0 to 1, at a size that doubles with every quarter: 128 texels a side at 0, then
    /// 256, 512, 1024 and 2048 at 1 (`128 × 2^round(4q)`, `generateAmbientOcclusionTextureWithQuality:…`).
    @discardableResult
    public func generateAmbientOcclusionTexture(quality: Float, attenuationFactor: Float,
                                                objectsToConsider objects: [ModelObject], vertexAttributeNamed name: String,
                                                materialPropertyNamed propertyName: String) -> Bool {
        bakeOcclusionTexture(Self.bakedTextureSize(quality: quality),
                             OcclusionSampler(quality: quality, attenuationFactor: attenuationFactor), objects, name, propertyName)
    }

    /// Model I/O's texture size for a bake at `quality`.
    static func bakedTextureSize(quality: Float) -> SIMD2<Int32> {
        let side = Int32(128) << Int32((4 * min(max(quality, 0), 1)).rounded())
        return SIMD2(side, side)
    }

    private func bakeOcclusionTexture(_ size: SIMD2<Int32>, _ sampler: OcclusionSampler, _ objects: [ModelObject],
                                      _ name: String, _ propertyName: String) -> Bool {
        guard size.x > 0, size.y > 0, vertexDescriptor.attribute(named: VertexAttributeName.position) != nil else { return false }
        addUnwrappedTextureCoordinates(named: name)
        let scene = BakeScene(objects: objects)
        let directions = sampler.directions
        let texels = rasterize(size: size, coordinates: name) { point, normal in
            SIMD3(repeating: sampler.visibility(at: point, normal: normal, directions: directions, scene: scene))
        }.map { UInt8((min(max($0.x, 0), 1) * 255).rounded()) }
        let texture = ModelTexture(data: texels, topLeftOrigin: true, name: "$ao-0", dimensions: size,
                                   rowStride: Int(size.x), channelCount: 1, channelEncoding: .uInt8, isCube: false)
        attachBaked(texture, propertyName: propertyName, semantic: .ambientOcclusion)
        return true
    }

    /// The value `sample` gives at each texel center the mesh's triangles cover in the texture coordinates named
    /// `coordinates`, row by row from the top (texture coordinate v = 1), with a w of 1; zero elsewhere.
    func rasterize(size: SIMD2<Int32>, coordinates: String,
                   sample: (_ point: SIMD3<Float>, _ normal: SIMD3<Float>) -> SIMD3<Float>) -> [SIMD4<Float>] {
        let width = Int(size.x), height = Int(size.y)
        var result = Array(repeating: SIMD4<Float>.zero, count: width * height)
        guard let uv = attributeValues(named: coordinates).map({ $0.map { SIMD2($0.x, $0.y) } }) else { return result }
        for (triangle, corners) in worldTriangles() {
            let cross = triangle.crossProduct
            let length = (cross * cross).sum().squareRoot()
            guard length > 0, corners.max() < uv.count else { continue }
            let normal = cross / length
            // Texel space, y down from the top row.
            let p = [corners.x, corners.y, corners.z].map { SIMD2(uv[$0].x * Float(width), (1 - uv[$0].y) * Float(height)) }
            let area = (p[1].x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (p[1].y - p[0].y)
            guard abs(area) > 0 else { continue }
            let low = pointwiseMin(p[0], pointwiseMin(p[1], p[2])), high = pointwiseMax(p[0], pointwiseMax(p[1], p[2]))
            for y in max(0, Int(low.y.rounded(.down)))...min(height - 1, Int(high.y.rounded(.up))) {
                for x in max(0, Int(low.x.rounded(.down)))...min(width - 1, Int(high.x.rounded(.up))) {
                    let c = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
                    let w1 = ((c.x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (c.y - p[0].y)) / area
                    let w2 = ((p[1].x - p[0].x) * (c.y - p[0].y) - (c.x - p[0].x) * (p[1].y - p[0].y)) / area
                    guard w1 >= 0, w2 >= 0, w1 + w2 <= 1 else { continue }
                    result[y * width + x] = SIMD4(sample(triangle.point(at: SIMD2(w1, w2)), normal), 1)
                }
            }
        }
        return result
    }

    /// Sets `texture` as the property `propertyName` of each submesh's material, making a physically plausible
    /// material named after the mesh for submeshes without one.
    func attachBaked(_ texture: ModelTexture, propertyName: String, semantic: MaterialSemantic) {
        for submesh in submeshes {
            let material = submesh.material ?? {
                let material = ModelMaterial(name: name + "-Material", scatteringFunction: PhysicallyPlausibleScatteringFunction())
                submesh.material = material
                return material
            }()
            material.setProperty(ModelMaterialProperty(name: propertyName, semantic: semantic,
                                                       textureSampler: ModelTextureSampler(texture: texture)))
        }
    }
}

/// How the lights considered light a point, as Model I/O's light maps add them up.
struct LightGatherer {
    enum Source {
        /// Its color, everywhere.
        case ambient(SIMD3<Float>)
        /// A light that isn't physically plausible: its irradiance, everywhere, with no shading or shadow.
        case constant(SIMD3<Float>)
        /// A physically plausible light at `position`, or a directional one whose light travels along `direction`.
        case placed(PhysicallyPlausibleLight, position: SIMD3<Float>?, direction: SIMD3<Float>)
    }

    let sources: [Source]
    let scene: BakeScene

    init(lights: [ModelLight], objects: [ModelObject]) {
        sources = lights.map { light in
            guard let light = light as? PhysicallyPlausibleLight else { return .constant(light.irradiance(at: .zero).xyz) }
            if light.lightType == .ambient { return .ambient(light.color.xyz) }
            let world = ModelTransform.globalTransform(of: light, at: 0)
            var direction = world.transformDirection(SIMD3(0, 0, -1))
            direction /= max((direction * direction).sum().squareRoot(), .leastNonzeroMagnitude)
            return .placed(light, position: light.lightType == .directional ? nil : world.transformPoint(.zero),
                           direction: direction)
        }
        scene = BakeScene(objects: objects)
    }

    /// The light arriving at `point` on a surface facing `normal`: each light's irradiance times the cosine of its
    /// angle of incidence, unless the objects considered shadow it, summed and clamped to 1. With no lights, 1.
    func light(at point: SIMD3<Float>, normal: SIMD3<Float>) -> SIMD3<Float> {
        guard !sources.isEmpty else { return SIMD3(repeating: 1) }
        var total = SIMD3<Float>.zero
        let origin = point + normal * (scene.scale * 1e-4)
        for source in sources {
            switch source {
            case let .ambient(color), let .constant(color):
                total += color
            case let .placed(light, position, direction):
                let toLight: SIMD3<Float>, distance: Float
                if let position {
                    let offset = position - point
                    distance = (offset * offset).sum().squareRoot()
                    guard distance > 0 else { continue }
                    toLight = offset / distance
                } else {
                    toLight = -direction
                    distance = .infinity
                }
                let cosine = (toLight * normal).sum()
                guard cosine > 0 else { continue }
                if !scene.bvh.isEmpty, scene.bvh.anyHit(Ray(origin: origin, direction: toLight), minimum: scene.scale * 1e-5,
                                                       maximum: distance, frontOnly: true) { continue }
                total += light.irradiance(at: point).xyz * cosine
            }
        }
        return pointwiseMin(pointwiseMax(total, .zero), SIMD3(repeating: 1))
    }
}

extension ModelMesh {
    // MARK: Light maps

    /// Bakes the light from `lights` into each vertex's float3 attribute named `name`, with `objects` casting
    /// shadows (`generateLightMapVertexColorsWithLightsToConsider:objectsToConsider:vertexAttributeNamed:`).
    ///
    /// As Model I/O does, a physically plausible light adds its irradiance times the cosine of its angle to the
    /// surface, where nothing considered stands between them; an ambient one adds its color; any other light adds its
    /// irradiance, unshaded. The sum is clamped to 1, and with no lights every vertex is 1. Returns false when the
    /// mesh has no positions.
    @discardableResult
    public func generateLightMapVertexColors(lightsToConsider lights: [ModelLight], objectsToConsider objects: [ModelObject],
                                             vertexAttributeNamed name: String) -> Bool {
        guard vertexDescriptor.attribute(named: VertexAttributeName.position) != nil else { return false }
        makeVerticesUnique()
        let gatherer = LightGatherer(lights: lights, objects: objects)
        var values = Array(repeating: SIMD4<Float>(1, 1, 1, 1), count: vertexCount)
        for (triangle, corners) in worldTriangles() {
            let cross = triangle.crossProduct
            let length = (cross * cross).sum().squareRoot()
            guard length > 0 else { continue }
            let normal = cross / length
            for (corner, point) in [(corners.x, triangle.a), (corners.y, triangle.b), (corners.z, triangle.c)] {
                values[corner] = SIMD4(gatherer.light(at: point, normal: normal), 1)
            }
        }
        writeBaked(values, named: name)
        return true
    }

    /// Bakes the light from `lights` into an RGBA texture of `size`, laid out by texture coordinates this unwraps
    /// into the attribute named `name`, and sets it on each submesh's material as the property `propertyName`
    /// (`generateLightMapTextureWithTextureSize:lightsToConsider:objectsToConsider:vertexAttributeNamed:
    /// materialPropertyNamed:`). Model I/O names the texture `$ao-0` and gives the property the ambient occlusion
    /// semantic, and so does this. Texels no triangle covers stay 0.
    @discardableResult
    public func generateLightMapTexture(size: SIMD2<Int32>, lightsToConsider lights: [ModelLight],
                                        objectsToConsider objects: [ModelObject], vertexAttributeNamed name: String,
                                        materialPropertyNamed propertyName: String) -> Bool {
        guard size.x > 0, size.y > 0, vertexDescriptor.attribute(named: VertexAttributeName.position) != nil else { return false }
        addUnwrappedTextureCoordinates(named: name)
        let gatherer = LightGatherer(lights: lights, objects: objects)
        var data: [UInt8] = []
        data.reserveCapacity(Int(size.x) * Int(size.y) * 4)
        for texel in rasterize(size: size, coordinates: name, sample: gatherer.light(at:normal:)) {
            let rgb = pointwiseMin(pointwiseMax(texel.xyz, .zero), SIMD3(repeating: 1)) * 255
            data += [UInt8(rgb.x.rounded()), UInt8(rgb.y.rounded()), UInt8(rgb.z.rounded()), texel.w > 0 ? 255 : 0]
        }
        let texture = ModelTexture(data: data, topLeftOrigin: true, name: "$ao-0", dimensions: size,
                                   rowStride: 4 * Int(size.x), channelCount: 4, channelEncoding: .uInt8, isCube: false)
        attachBaked(texture, propertyName: propertyName, semantic: .ambientOcclusion)
        return true
    }

    /// The same at a quality from 0 to 1, at the size Model I/O picks for it: 128 texels a side at 0, doubling
    /// every quarter to 2048 at 1 (`generateLightMapTextureWithQuality:…`).
    @discardableResult
    public func generateLightMapTexture(quality: Float, lightsToConsider lights: [ModelLight],
                                        objectsToConsider objects: [ModelObject], vertexAttributeNamed name: String,
                                        materialPropertyNamed propertyName: String) -> Bool {
        generateLightMapTexture(size: Self.bakedTextureSize(quality: quality), lightsToConsider: lights,
                                objectsToConsider: objects, vertexAttributeNamed: name, materialPropertyNamed: propertyName)
    }
}
