import SceneCore
#if canImport(Metal)
import Metal
#endif

/// Shows another world through its entity's model, where that's made of `PortalMaterial`, as RealityKit's
/// `PortalComponent`. The world is what's below an entity with a `WorldComponent`: it's seen where it is, lit by its own
/// lights alone. Under OpenGL ES 2.0 only the portal's surface is drawn.
public struct PortalComponent: Component {

    /// A plane in the portal's space. The world's kept behind it, away from its normal.
    public struct Plane: Hashable, Sendable {
        public var position: SIMD3<Float>
        public var normal: SIMD3<Float>

        public init(position: SIMD3<Float>, normal: SIMD3<Float>) {
            self.position = position
            self.normal = normal
        }

        public static let positiveX = Plane(position: .zero, normal: SIMD3(1, 0, 0))
        public static let positiveY = Plane(position: .zero, normal: SIMD3(0, 1, 0))
        public static let positiveZ = Plane(position: .zero, normal: SIMD3(0, 0, 1))
        public static let negativeX = Plane(position: .zero, normal: SIMD3(-1, 0, 0))
        public static let negativeY = Plane(position: .zero, normal: SIMD3(0, -1, 0))
        public static let negativeZ = Plane(position: .zero, normal: SIMD3(0, 0, -1))
    }

    /// A box in the portal's space. The world's kept inside.
    public struct Volume: Hashable, Sendable {
        public var position: SIMD3<Float>
        public var extents: SIMD3<Float>

        public init(position: SIMD3<Float> = .zero, extents: SIMD3<Float>) {
            self.position = position
            self.extents = extents
        }
    }

    /// What of the world shows through the portal.
    public enum ClippingMode: Hashable, Sendable {
        case disabled
        case plane(Plane)
        case volume(Volume)
    }

    /// Where what has a `PortalCrossingComponent` comes out of the world, into the portal's own.
    public enum CrossingMode: Hashable, Sendable {
        case disabled
        case plane(Plane)
        case volume(Volume)
    }

    /// The older way to say where the world's kept: in front of this plane, toward its normal.
    public struct ClippingPlane: Hashable, Sendable {
        public var position: SIMD3<Float>
        public var normal: SIMD3<Float>

        public init(position: SIMD3<Float>, normal: SIMD3<Float>) {
            self.position = position
            self.normal = normal
        }
    }

    public struct Options: OptionSet, Hashable, Sendable {
        public let rawValue: UInt

        public init(rawValue: UInt) {
            self.rawValue = rawValue
        }

        public static let clipContents = Options(rawValue: 1)
        public static let allowCrossing = Options(rawValue: 2)
    }

    /// What's below it is what the portal shows.
    public var targetEntity: Entity?

    public var clippingMode: ClippingMode
    public var crossingMode: CrossingMode

    /// Over what distance a crossing thing's light goes from one world's to the other's. Kept: it changes at the portal.
    public var lightingBlendDistance: Float = 0

    public init(target: Entity, clippingMode: ClippingMode, crossingMode: CrossingMode) {
        targetEntity = target
        self.clippingMode = clippingMode
        self.crossingMode = crossingMode
    }

    public init(target: Entity, plane: Plane, options: Options) {
        self.init(target: target, clippingMode: options.contains(.clipContents) ? .plane(plane) : .disabled,
                  crossingMode: options.contains(.allowCrossing) ? .plane(plane) : .disabled)
    }

    public init(target: Entity, clippingPlane: ClippingPlane? = nil) {
        self.init(target: target, clippingMode: .disabled, crossingMode: .disabled)
        self.clippingPlane = clippingPlane
    }

    /// `clippingMode`'s plane, facing the other way; nil when there's none.
    public var clippingPlane: ClippingPlane? {
        get {
            guard case .plane(let plane) = clippingMode else { return nil }
            return ClippingPlane(position: plane.position, normal: -plane.normal)
        }
        set {
            clippingMode = newValue.map { .plane(Plane(position: $0.position, normal: -$0.normal)) } ?? .disabled
        }
    }

    // MARK: Making portals

    /// The portal's rectangle, facing +z.
    public struct SurfaceStyle: Hashable, Sendable {
        public var width: Float
        public var height: Float

        public init(width: Float, height: Float) {
            self.width = width
            self.height = height
        }
    }

    /// The region the world's kept to, and crossed out of.
    public struct BoundaryStyle: Hashable, Sendable {
        let depth: Float?

        /// Everything behind the portal.
        public static func infinitePlane() -> BoundaryStyle { BoundaryStyle(depth: nil) }

        /// A box as wide and high as the portal, so deep around it.
        public static func enclosingBox(depth: Float) -> BoundaryStyle { BoundaryStyle(depth: depth) }
    }

    public enum BoundaryMode: Hashable, Sendable {
        case none
        case clippingOnly
        case crossingOnly
        case clippingAndCrossing
    }

    public struct Portal {
        public let portalEntity: Entity
        public let worldEntity: Entity
    }

    /// Makes a portal and the world it shows, neither in a scene or the other.
    @MainActor
    public static func makePortal(surfaceStyle: SurfaceStyle, boundaryStyle: BoundaryStyle = .infinitePlane(),
                                  boundaryMode: BoundaryMode = .none) -> Portal {
        let portal = Portal(portalEntity: Entity(), worldEntity: Entity())
        configure(world: portal.worldEntity, portalEntity: portal.portalEntity, surfaceStyle: surfaceStyle,
                  boundaryStyle: boundaryStyle, boundaryMode: boundaryMode)
        return portal
    }

    /// Makes entities a portal and the world it shows.
    @MainActor
    public static func configure(world: Entity, portalEntity: Entity, surfaceStyle: SurfaceStyle,
                                 boundaryStyle: BoundaryStyle = .infinitePlane(), boundaryMode: BoundaryMode = .none) {
        world.components.set(WorldComponent())
        let mesh = MeshResource.generatePlane(width: surfaceStyle.width, height: surfaceStyle.height)
        portalEntity.components.set(ModelComponent(mesh: mesh, materials: [PortalMaterial()]))
        var portal = PortalComponent(target: world)
        let volume = boundaryStyle.depth.map {
            Volume(extents: SIMD3(surfaceStyle.width, surfaceStyle.height, $0))
        }
        if boundaryMode == .clippingOnly || boundaryMode == .clippingAndCrossing {
            portal.clippingMode = volume.map { .volume($0) } ?? .plane(.positiveZ)
        }
        if boundaryMode == .crossingOnly || boundaryMode == .clippingAndCrossing {
            portal.crossingMode = volume.map { .volume($0) } ?? .plane(.positiveZ)
        }
        portalEntity.components.set(portal)
    }
}

extension PortalComponent.Plane {

    /// The plane the world's in front of, in the world's space.
    func planes(placed place: Matrix4x4) -> [SIMD4<Float>] {
        [ClipVolume.place(SIMD4(-normal, normal.dot(position)), place)]
    }
}

extension PortalComponent.Volume {

    func planes(placed place: Matrix4x4) -> [SIMD4<Float>] {
        ClipVolume.planes(around: BoundingBox(min: position - extents / 2, max: position + extents / 2), placed: place)
    }
}

extension PortalComponent.ClippingMode {

    /// Planes the world's in front of all of, in the world's space; nil for anywhere.
    func planes(placed place: Matrix4x4) -> [SIMD4<Float>]? {
        switch self {
        case .disabled: nil
        case .plane(let plane): plane.planes(placed: place)
        case .volume(let volume): volume.planes(placed: place)
        }
    }
}

extension PortalComponent.CrossingMode {

    func planes(placed place: Matrix4x4) -> [SIMD4<Float>]? {
        switch self {
        case .disabled: nil
        case .plane(let plane): plane.planes(placed: place)
        case .volume(let volume): volume.planes(placed: place)
        }
    }
}

/// Lets an entity in a portal's world, and what's below it, come out through the portal, as RealityKit's
/// `PortalCrossingComponent`.
public struct PortalCrossingComponent: Component, Hashable, Sendable {
    public init() {}
}

extension Entity {

    /// The entity whose world it's in, itself or above; nil for the scene's own.
    var worldRoot: Entity? {
        var entity: Entity? = self
        while let current = entity {
            if current.hasComponent(WorldComponent.self) { return current }
            entity = current.parent
        }
        return nil
    }
}

/// What a portal's surface is made of, as RealityKit's `PortalMaterial`: the world its entity's `PortalComponent` shows,
/// over black.
public struct PortalMaterial: DescribedMaterial, @unchecked Sendable {

    public typealias FaceCulling = MaterialParameterTypes.FaceCulling
    public typealias TriangleFillMode = MaterialParameterTypes.TriangleFillMode

    /// A graph for a portal's surface. Kept, but for how it moves the surface: the world behind shows all through it.
    public struct Program: Hashable, Sendable {

        /// Whether they draw the same graph the same way.
        public static func == (lhs: Program, rhs: Program) -> Bool { lhs.descriptor == rhs.descriptor }

        public func hash(into hasher: inout Hasher) { hasher.combine(descriptor.shaderGraph.name) }

        public struct Descriptor: Equatable, @unchecked Sendable {

            /// Whether they're the same but for functions' constants, which can't be compared.
            public static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.shaderGraph == rhs.shaderGraph && lhs.inputValues == rhs.inputValues
            }

            public var shaderGraph: ShaderGraph
            public var inputValues: [String: MaterialParameters.Value]

            #if canImport(Metal)
            public var constantValues: MTLFunctionConstantValues

            public init(shaderGraph: ShaderGraph, inputValues: [String: MaterialParameters.Value] = [:],
                        constantValues: MTLFunctionConstantValues = .init()) {
                self.shaderGraph = shaderGraph
                self.inputValues = inputValues
                self.constantValues = constantValues
            }
            #else
            public init(shaderGraph: ShaderGraph, inputValues: [String: MaterialParameters.Value] = [:]) {
                self.shaderGraph = shaderGraph
                self.inputValues = inputValues
            }
            #endif
        }

        public let descriptor: Descriptor
        let compiled: ShaderGraphCompiler.Program

        /// Throws for a graph with nodes that can't be drawn.
        public init(descriptor: Descriptor) async throws {
            self.init(drawing: descriptor)
            guard compiled.unsupported.isEmpty else { throw ShaderGraphError.unsupported(compiled.unsupported) }
        }

        init(drawing descriptor: Descriptor) {
            self.descriptor = descriptor
            compiled = ShaderGraphCompiler.compile(descriptor.shaderGraph)
        }

        /// A surface as it is.
        static let plain: Program = {
            do {
                let graph = try ShaderGraph(named: "Portal", inputs: [], outputs: [.init(name: "out", type: .surfaceShader)])
                let name = "ND_realitykit_portal_surface_shader"
                guard let definition = graph.library.definition(named: name) else { throw ShaderGraphError.unsupported([name]) }
                let node = try graph.addNode(.init(name: "Surface", data: .definition(definition)))
                try graph.connect(node, to: graph.results.name, inputPort: "out")
                return Program(drawing: .init(shaderGraph: graph))
            } catch {
                preconditionFailure("A portal's own graph: \(error)")
            }
        }()
    }

    public var program: Program {
        didSet { parameters = ShaderGraphParameters(program.descriptor.shaderGraph, program.descriptor.inputValues) }
    }

    public var faceCulling: FaceCulling = .back
    public var triangleFillMode: TriangleFillMode = .fill

    private var parameters: ShaderGraphParameters

    public init() {
        self.init(program: .plain)
    }

    public init(program: Program) {
        self.program = program
        parameters = ShaderGraphParameters(program.descriptor.shaderGraph, program.descriptor.inputValues)
    }

    public static func parameterHandle(name: String) -> MaterialParameters.Handle {
        MaterialParameters.Handle(name: name)
    }

    public func getParameter(name: String) -> MaterialParameters.Value? { parameters[name] }

    public func getParameter(handle: MaterialParameters.Handle) -> MaterialParameters.Value? { parameters[handle.name] }

    public mutating func setParameter(name: String, value newValue: MaterialParameters.Value) throws {
        try parameters.set(name, newValue)
    }

    public mutating func setParameter(handle: MaterialParameters.Handle, value newValue: MaterialParameters.Value) throws {
        try parameters.set(handle.name, newValue)
    }

    var descriptor: MaterialDescriptor {
        var descriptor = MaterialDescriptor.unlit(color: SIMD4(0, 0, 0, 1))
        MaterialDrawing(faceCulling: faceCulling, triangleFillMode: triangleFillMode).apply(to: &descriptor)
        parameters.draw(program.compiled, into: &descriptor)
        return descriptor
    }
}
