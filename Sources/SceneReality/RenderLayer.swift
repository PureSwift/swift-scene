/// A named group of what's drawn, as RealityKit's `RenderLayer`: lights light the entities that share a layer with them.
public struct RenderLayer: Hashable, Sendable, CustomStringConvertible {

    let name: String

    public init(_ rawValue: StaticString) {
        name = "\(rawValue)"
    }

    /// Where entities are without a `RenderLayerComponent`, and what lights light unless they say otherwise.
    public static var defaultLayer: RenderLayer { RenderLayer("default") }

    public var description: String { name }

    /// Any number of layers.
    public struct Set: Hashable, Sendable, Sequence, ExpressibleByArrayLiteral {

        private var layers: Swift.Set<RenderLayer> = []

        public init() {}

        public init<S: Sequence>(_ sequence: S) where S.Element == RenderLayer {
            layers = Swift.Set(sequence)
        }

        public init(arrayLiteral elements: RenderLayer...) {
            layers = Swift.Set(elements)
        }

        public var count: Int { layers.count }

        public var isEmpty: Bool { layers.isEmpty }

        public func contains(_ layer: RenderLayer) -> Bool { layers.contains(layer) }

        @discardableResult
        public mutating func insert(_ layer: RenderLayer) -> (inserted: Bool, memberAfterInsert: RenderLayer) {
            layers.insert(layer)
        }

        @discardableResult
        public mutating func remove(_ layer: RenderLayer) -> RenderLayer? { layers.remove(layer) }

        func isDisjoint(with other: Set) -> Bool { layers.isDisjoint(with: other.layers) }

        public struct Iterator: IteratorProtocol {
            var layers: Swift.Set<RenderLayer>.Iterator

            public mutating func next() -> RenderLayer? { layers.next() }
        }

        public func makeIterator() -> Iterator { Iterator(layers: layers.makeIterator()) }
    }
}

/// The layers an entity, and those below it without one of their own, are in, as RealityKit's `RenderLayerComponent`.
public struct RenderLayerComponent: Component, Hashable, Sendable {

    public static let defaultLayer = RenderLayerComponent(layer: .defaultLayer)

    public var layers: RenderLayer.Set

    public init(layers: RenderLayer.Set) {
        self.layers = layers
    }

    public init(layer: RenderLayer) {
        layers = [layer]
    }

    public init(_ layers: RenderLayer...) {
        self.layers = RenderLayer.Set(layers)
    }
}
