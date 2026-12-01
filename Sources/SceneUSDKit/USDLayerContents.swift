extension USDLayer: Equatable {
    public static func == (lhs: USDLayer, rhs: USDLayer) -> Bool { lhs.data === rhs.data }
}

extension USDLayer: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(data)) }
}

extension USDLayer: CustomStringConvertible {
    public var description: String { "USDLayer(\(data.identifier))" }
}

extension USDLayer {
    /// A layer that is open, by identifier, without reading anything.
    public static func find(identifier: String) -> USDLayer? { SdfLayerData.find(identifier).map(USDLayer.init(data:)) }

    /// Options for opening a layer.
    public struct OpenOptions: Sendable, ExpressibleByArrayLiteral {
        internal var createsNew = false

        /// Creates a new, empty layer at the path, replacing any file there.
        public static var createNew: OpenOptions {
            var options = OpenOptions()
            options.createsNew = true
            return options
        }

        public init() {}
        public init(arrayLiteral elements: OpenOptions...) {
            createsNew = elements.contains { $0.createsNew }
        }
    }

    /// What a spec at a path is.
    public enum SpecType: Sendable, Hashable {
        case attribute
        case connection
        case prim
        case pseudoRoot
        case relationship
        case relationshipTarget
        case variant
        case variantSet
    }

    /// Who may see a spec.
    public enum Permission: Sendable, Hashable {
        case `public`
        case `private`
    }

    // MARK: State

    public var isDirty: Bool { data.isDirty }
    public var isAnonymous: Bool { data.isAnonymous }
    public var isMuted: Bool {
        get { data.isMuted }
        nonmutating set { data.isMuted = newValue }
    }
    public var identifier: String { data.identifier }
    public var displayName: String { data.displayName }
    public var isValid: Bool { true }

    public func clear() {
        let root = data.specs["/"]
        data.specs = ["/": SdfLayerData.SpecData(type: .pseudoRoot, fields: root.map { _ in [] } ?? [])]
        data.isDirty = true
    }

    // MARK: Layer metadata

    /// The sublayers' asset paths, strongest first.
    public var subLayerPaths: [AssetPath] {
        get { (data.field(.absoluteRoot, "subLayers")?.stringList ?? []).map { AssetPath($0) } }
        nonmutating set {
            let paths = newValue.map(\.authoredPath)
            var offsets = data.field(.absoluteRoot, "subLayerOffsets")?.offsetList ?? []
            offsets = Array(offsets.prefix(paths.count)) + Array(repeating: TimeOffset(), count: max(0, paths.count - offsets.count))
            data.setField(.absoluteRoot, "subLayers", .strings(paths))
            data.setField(.absoluteRoot, "subLayerOffsets", .offsets(offsets))
        }
    }

    public var startTimeCode: TimeCode? {
        get { data.field(.absoluteRoot, "startTimeCode")?.value(as: Double.self).map { TimeCode($0) } }
        nonmutating set { setRoot("startTimeCode", newValue.map { USDValue($0.value) }) }
    }

    public var endTimeCode: TimeCode? {
        get { data.field(.absoluteRoot, "endTimeCode")?.value(as: Double.self).map { TimeCode($0) } }
        nonmutating set { setRoot("endTimeCode", newValue.map { USDValue($0.value) }) }
    }

    public var timeCodesPerSecond: Double? {
        get { data.field(.absoluteRoot, "timeCodesPerSecond")?.value(as: Double.self) }
        nonmutating set { setRoot("timeCodesPerSecond", newValue.map { USDValue($0) }) }
    }

    /// The prim a reference to the layer without a prim path targets.
    public var defaultPrim: USDToken? {
        get { data.field(.absoluteRoot, "defaultPrim")?.value(as: USDToken.self) }
        nonmutating set { setRoot("defaultPrim", newValue.map { USDValue($0) }) }
    }

    private func setRoot(_ name: String, _ value: USDValue?) {
        if let value { data.setField(.absoluteRoot, name, value) } else { data.clearField(.absoluteRoot, name) }
    }

    // MARK: Specs and fields

    public func specType(at path: Path) -> SpecType? { data.spec(path)?.type }

    /// The names of the fields the spec at `path` authors.
    public func fields(at path: Path) -> [USDToken] { data.spec(path)?.fields.map { USDToken($0.name) } ?? [] }

    public func field(at path: Path, name: USDToken) -> USDValue? { data.field(path, name.string) }

    public func setField(at path: Path, name: USDToken, value: USDValue) { data.setField(path, name.string, value) }

    public func setField<T: USDValueProtocol>(at path: Path, name: USDToken, value: T) {
        data.setField(path, name.string, USDValue(value))
    }

    /// Calls `body` with the path of every spec under `path`, each after those under it.
    public func traverse(at path: Path, _ body: (Path) -> Void) { data.traverse(path, body) }

    // MARK: Time samples

    /// The times any attribute in the layer has a sample at.
    public var allTimeSamples: Set<TimeCode> {
        var times = Set<TimeCode>()
        for spec in data.specs.values {
            for time in spec.field("timeSamples")?.timeSampleMap?.keys ?? [:].keys { times.insert(TimeCode(time)) }
        }
        return times
    }

    public func timeSamples(at path: Path) -> Set<TimeCode> {
        Set((data.field(path, "timeSamples")?.timeSampleMap ?? [:]).keys.map { TimeCode($0) })
    }

    /// The sample at exactly `time`, or nil.
    public func timeSample(at path: Path, time: TimeCode) -> USDValue? { data.field(path, "timeSamples")?.timeSampleMap?[time.value] }

    public func setTimeSample(at path: Path, time: TimeCode, value: USDValue) {
        guard data.spec(path) != nil else { return }
        var samples = data.field(path, "timeSamples")?.timeSampleMap ?? [:]
        samples[time.value] = value
        data.setField(path, "timeSamples", .timeSamples(samples))
    }

    public func setTimeSample<T: USDValueProtocol>(at path: Path, time: TimeCode, value: T) {
        setTimeSample(at: path, time: time, value: USDValue(value))
    }

    public func eraseTimeSample(at path: Path, time: TimeCode) {
        guard var samples = data.field(path, "timeSamples")?.timeSampleMap, samples[time.value] != nil else { return }
        samples[time.value] = nil
        if samples.isEmpty { data.clearField(path, "timeSamples") } else { data.setField(path, "timeSamples", .timeSamples(samples)) }
    }
}

@available(*, unavailable)
extension USDLayer: Sendable {}
