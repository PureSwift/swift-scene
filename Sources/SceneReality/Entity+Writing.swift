import Foundation
import SceneCore
import SceneFormats
import SceneGraph
import SceneUSD
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// Writing entities to files, and entities with more than one form.
extension Entity {

    /// How entities are written, as RealityKit's `Entity.WriteOptions`.
    public struct WriteOptions: ExpressibleByArrayLiteral, Hashable, Sendable {

        private var isFast = false
        private var textureQuality: TextureQuality?

        /// How much of textures' detail to keep for smaller files.
        public struct TextureQuality: Hashable, Sendable {
            private let level: Int
            public static var low: TextureQuality { TextureQuality(level: 0) }
            public static var medium: TextureQuality { TextureQuality(level: 1) }
            public static var standard: TextureQuality { TextureQuality(level: 2) }
        }

        /// Writes smaller textures. Kept: they're written as PNGs, which lose nothing.
        public static func preferSmallTextureFiles(quality: TextureQuality) -> WriteOptions {
            var options = WriteOptions()
            options.textureQuality = quality
            return options
        }

        public init(arrayLiteral elements: WriteOptions...) {
            isFast = elements.contains(where: \.isFast)
            textureQuality = elements.compactMap(\.textureQuality).last
        }

        /// Writes sooner, if larger. Kept: there's one way to write here.
        public static var preferFastExport: WriteOptions {
            var options = WriteOptions()
            options.isFast = true
            return options
        }
    }

    /// Writes the entity and those below it as they are now, to `.usdz` or `.usda`: their models, materials, lights
    /// and cameras. RealityKit writes `.reality` files, whose format isn't published, so here that throws. A `.usda`
    /// file's textures are written in a folder beside it. USD puts a light or camera below the entity it's on.
    public func write(to url: URL) async throws {
        try await Self.write([self], to: url)
    }

    public func write(to url: URL, options: WriteOptions) async throws {
        try await Self.write([self], to: url, options: options)
    }

    public static func write(_ entities: [Entity], to url: URL, options: WriteOptions = WriteOptions()) async throws {
        let encoding: USDSceneEncoder.Encoding
        switch url.pathExtension.lowercased() {
        case "usdz": encoding = .usdz
        case "usda", "usd": encoding = .usda
        default: throw RealityKitError.unsupported("writing .\(url.pathExtension): .usdz and .usda can be written")
        }
        let scene = SceneGraph.Scene()
        for entity in entities { scene.rootNode.addChild(entity.makeNode(placed: entity.parent == nil ? nil : entity.worldMatrix)) }
        let folder = url.deletingPathExtension().lastPathComponent + "-textures"
        let encoder = USDSceneEncoder(encoding: encoding, approximating: true, textureDirectory: folder)
        do {
            let (bytes, resources) = try encoder.encodeFiles(scene)
            for resource in resources {
                let file = url.deletingLastPathComponent().appendingPathComponent(resource.path)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(resource.data).write(to: file)
            }
            try Data(bytes).write(to: url)
        } catch let error as SceneFormatError {
            throw RealityKitError.unsupported("\(url.lastPathComponent): \(error)")
        }
    }

    /// A SceneGraph node like it and those below it.
    private func makeNode(placed: Matrix4x4?) -> Node {
        let node = Node(name: name.isEmpty ? nil : name)
        node.transform = placed ?? transformMatrix
        node.isHidden = !isEnabled
        if let model = components[ModelComponent.self] {
            let count = max(model.mesh.expectedMaterialCount, 1)
            let materials = (0..<count).compactMap {
                // Files hold no stripes: a part without a material is plain.
                model.materials.indices.contains($0) ? RealityFrameEncoder.material(model.materials, $0) : RealityFrameEncoder.defaultMaterial
            }
            node.geometry = Geometry(mesh: model.mesh.mesh, materials: materials.map { SceneGraph.Material($0) })
        }
        if let light = components[DirectionalLightComponent.self] {
            node.light = Light(light.descriptor)
        } else if let light = components[PointLightComponent.self] {
            node.light = Light(light.descriptor)
        } else if let light = components[SpotLightComponent.self] {
            node.light = Light(light.descriptor)
        }
        if let camera = components[PerspectiveCameraComponent.self] { node.camera = Camera(camera.descriptor) }
        if let opacity = components[OpacityComponent.self] { node.opacity = opacity.opacity }
        for child in childList { node.addChild(child.makeNode(placed: nil)) }
        return node
    }

    // MARK: Anchors and data

    /// Reads a file below an anchor at the origin.
    public static func loadAnchor(contentsOf url: URL, withName resourceName: String? = nil) throws -> AnchorEntity {
        let anchor = AnchorEntity()
        try read(url, into: anchor, name: resourceName)
        return anchor
    }

    public static func loadAnchor(named name: String, in bundle: Bundle? = nil) throws -> AnchorEntity {
        let anchor = AnchorEntity()
        try read(url(named: name, in: bundle), into: anchor, name: name)
        return anchor
    }

    #if canImport(UniformTypeIdentifiers)
    /// Reads a file's contents, of a type `Entity(contentsOf:)` reads.
    public convenience init(from data: Data, named name: String? = nil, contentType: UTType) async throws {
        self.init()
        guard let ending = contentType.preferredFilenameExtension else {
            throw RealityKitError.unsupported("reading \(contentType.identifier)")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("entity").appendingPathExtension(ending)
        try data.write(to: file)
        try Self.read(file, into: self, name: name ?? "")
    }
    #endif

    // MARK: Configurations

    /// An entity's forms, chosen by name from sets such as colours or sizes, as RealityKit's
    /// `Entity.ConfigurationCatalog`.
    @MainActor
    public struct ConfigurationCatalog: Equatable {

        /// Whether their sets are the same, whatever entities the choices give, as RealityKit has it.
        public nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.configurationSets == rhs.configurationSets }

        /// One choice of a set.
        public struct Configuration: Identifiable, Hashable, Sendable {
            public typealias ID = String
            public let id: String

            public init(id: String) {
                self.id = id
            }
        }

        /// Choices of which one is made.
        public struct ConfigurationSet: Identifiable, Equatable, Sendable {

            /// Whether they've the same choices, whichever is the default, as RealityKit has it.
            public static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.id == rhs.id && lhs.configurations == rhs.configurations
            }

            public typealias ID = String
            public let id: String
            public let configurations: [String: Configuration]
            public let defaultConfiguration: Configuration

            /// The first is the default, without one named.
            public init(id: String, configurations: [Configuration], defaultConfigurationId: String? = nil) throws {
                guard let chosen = defaultConfigurationId.map({ id in configurations.first { $0.id == id } })
                    ?? configurations.first else {
                    throw RealityKitError.resourceNotFound("\(defaultConfigurationId ?? "a configuration") in \(id)")
                }
                self.id = id
                self.configurations = Dictionary(configurations.map { ($0.id, $0) }) { first, _ in first }
                defaultConfiguration = chosen
            }

            /// Of configurations by their identifiers; the default's the first by identifier, unless one's named.
            public init(id: String, configurations: [String: Configuration], defaultConfigurationId: String? = nil) throws {
                let chosen = defaultConfigurationId ?? configurations.keys.min()
                guard let chosen, let configuration = configurations[chosen] else {
                    throw RealityKitError.resourceNotFound("\(chosen ?? "a configuration") in \(id)")
                }
                self.id = id
                self.configurations = configurations
                defaultConfiguration = configuration
            }
        }

        /// The entity for a choice from each set.
        @MainActor
        public struct ConfigurationCombination {
            public let entity: Entity
            /// The choice's name by its set's.
            public let configurationSpecifications: [String: String]

            public init(entity: Entity, configurationSpecifications: [String: String]) {
                self.entity = entity
                self.configurationSpecifications = configurationSpecifications
            }
        }

        public let configurationSets: [String: ConfigurationSet]

        private let combinations: [ConfigurationCombination]

        public init(configurationSets: [ConfigurationSet], combinations: [ConfigurationCombination]) throws {
            try self.init(configurationSets: Dictionary(configurationSets.map { ($0.id, $0) }) { first, _ in first }, combinations: combinations)
        }

        public init(configurationSets: [String: ConfigurationSet], combinations: [ConfigurationCombination]) throws {
            self.configurationSets = configurationSets
            self.combinations = combinations
            for combination in combinations {
                for (set, choice) in combination.configurationSpecifications
                where self.configurationSets[set]?.configurations[choice] == nil {
                    throw RealityKitError.resourceNotFound("configuration \(choice) in \(set)")
                }
            }
        }

        /// The entity for choices, each set's default where none is made.
        func entity(for choices: [String: String]) throws -> Entity {
            for (set, choice) in choices where configurationSets[set]?.configurations[choice] == nil {
                throw RealityKitError.resourceNotFound("configuration \(choice) in \(set)")
            }
            let wanted = configurationSets.mapValues { choices[$0.id] ?? $0.defaultConfiguration.id }
            guard let found = combinations.first(where: { combination in
                wanted.allSatisfy { set, choice in
                    (combination.configurationSpecifications[set] ?? configurationSets[set]!.defaultConfiguration.id) == choice
                }
            }) else { throw RealityKitError.resourceNotFound("an entity for \(wanted)") }
            return found.entity
        }

        /// Throws: RealityKit writes `.reality` files, whose format isn't published, and USD is written without
        /// variants.
        public func write(to url: URL) async throws {
            try await write(to: url, options: WriteOptions())
        }

        public func write(to url: URL, options: WriteOptions) async throws {
            throw RealityKitError.unsupported("writing configurations to \(url.lastPathComponent)")
        }
    }

    /// A copy of the catalog's entity for choices, by set, each set's default where none is made.
    public convenience init(from catalog: ConfigurationCatalog, configurations: [String: String]? = nil) async throws {
        self.init()
        let source = try catalog.entity(for: configurations ?? [:])
        name = source.name
        isEnabled = source.isEnabled
        for component in source.components { setComponent(component) }
        for animation in source.storedAnimations { animation.store(in: self) }
        for child in source.childList { addChild(child.clone(recursive: true)) }
    }

    /// Runs the behaviours a tap starts in a Reality Composer file: none, as those aren't read.
    @discardableResult
    public func applyTapForBehaviors() -> Bool { false }
}
