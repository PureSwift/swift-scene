import SceneFormats

/// One layer's authored specs, with reference, payload and sublayer arcs not yet resolved.
/// Prims may be overrides or classes, and need not form a complete scene on their own.
struct USDLayer {
    let metadata: [String: USDValue]
    let rootPrims: [USDPrim]

    init(metadata: [String: USDValue], rootPrims: [USDPrim]) {
        self.metadata = metadata
        self.rootPrims = rootPrims
    }

    init(usda bytes: [UInt8]) throws(SceneFormatError) {
        var parser = try USDAParser(bytes: bytes)
        (metadata, rootPrims) = try parser.parse()
    }

    /// A Crate layer if the bytes start with its magic, otherwise USDA text.
    init(bytes: [UInt8]) throws(SceneFormatError) {
        if bytes.prefix(8).elementsEqual(Array("PXR-USDC".utf8)) {
            try self.init(crate: bytes)
        } else {
            try self.init(usda: bytes)
        }
    }
}
