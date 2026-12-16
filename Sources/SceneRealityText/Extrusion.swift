import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality
#if canImport(SwiftUI)
public import SwiftUI
#endif

#if !canImport(SwiftUI)
/// An outline of lines and curves, as SwiftUI's `Path`: what RealityKit extrudes, where there's no SwiftUI.
public struct Path: Hashable, Sendable {

    public enum Element: Hashable, Sendable {
        case move(to: CGPoint)
        case line(to: CGPoint)
        case quadCurve(to: CGPoint, control: CGPoint)
        case curve(to: CGPoint, control1: CGPoint, control2: CGPoint)
        case closeSubpath
    }

    private var elements: [Element] = []

    public init() {}

    public init(_ callback: (inout Path) -> Void) {
        callback(&self)
    }

    public init(_ rect: CGRect) { addRect(rect) }
    public init(ellipseIn rect: CGRect) { addEllipse(in: rect) }

    public var isEmpty: Bool { elements.isEmpty }

    public func forEach(_ body: (Element) -> Void) { elements.forEach(body) }

    public mutating func move(to point: CGPoint) { elements.append(.move(to: point)) }
    public mutating func addLine(to point: CGPoint) { elements.append(.line(to: point)) }
    public mutating func addQuadCurve(to point: CGPoint, control: CGPoint) { elements.append(.quadCurve(to: point, control: control)) }
    public mutating func addCurve(to point: CGPoint, control1: CGPoint, control2: CGPoint) {
        elements.append(.curve(to: point, control1: control1, control2: control2))
    }
    public mutating func closeSubpath() { elements.append(.closeSubpath) }

    public mutating func addLines(_ lines: [CGPoint]) {
        guard let first = lines.first else { return }
        move(to: first)
        for point in lines.dropFirst() { addLine(to: point) }
    }

    public mutating func addRect(_ rect: CGRect) {
        addLines([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                  CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)])
        closeSubpath()
    }

    public mutating func addEllipse(in rect: CGRect) {
        let k = 0.5522847498, x = rect.midX, y = rect.midY, a = rect.width / 2, b = rect.height / 2
        move(to: CGPoint(x: x + a, y: y))
        addCurve(to: CGPoint(x: x, y: y + b), control1: CGPoint(x: x + a, y: y + b * k), control2: CGPoint(x: x + a * k, y: y + b))
        addCurve(to: CGPoint(x: x - a, y: y), control1: CGPoint(x: x - a * k, y: y + b), control2: CGPoint(x: x - a, y: y + b * k))
        addCurve(to: CGPoint(x: x, y: y - b), control1: CGPoint(x: x - a, y: y - b * k), control2: CGPoint(x: x - a * k, y: y - b))
        addCurve(to: CGPoint(x: x + a, y: y), control1: CGPoint(x: x + a * k, y: y - b), control2: CGPoint(x: x + a, y: y - b * k))
        closeSubpath()
    }

    public mutating func addPath(_ path: Path) { elements += path.elements }
}
#endif

/// Why a shape can't be extruded.
public enum ShapeExtrusionError: Error, Hashable, Sendable {
    case invalidChamferProfile(details: String)
}

public extension MeshResource {

    /// How text is set, as RealityKit's `GenerateTextOptions`.
    struct GenerateTextOptions: Sendable {
        /// Where it's set, in points: its lines broken at the frame's width, the first at its top. Nil for one line a
        /// paragraph, from the origin up.
        public var containerFrame: CGRect?

        public init() {}
    }

    /// How a shape's given depth, as RealityKit's `ShapeExtrusionOptions`.
    struct ShapeExtrusionOptions: Sendable {

        public enum ExtrusionMethod: Equatable, Sendable {
            /// Along z, half of it each way from 0.
            case linear(depth: Float)
            /// Along a line, the shape facing the way the line goes.
            case tracePositions([SIMD3<Float>])
            /// Through each of these.
            case traceTransforms([Matrix4x4])
        }

        /// How many lines a curve's drawn as.
        public enum CurveStrokeResolution: Hashable, Sendable {
            case uniformSegmentsPerSpan(segmentCount: Int)

            var count: Int {
                switch self {
                case .uniformSegmentsPerSpan(let count): min(max(count, 1), 256)
                }
            }
        }

        /// Which ends are rounded off.
        public enum ChamferMode: Hashable, Sendable { case front, back, both }

        /// Which of its model's materials each part has.
        public struct MaterialAssignment: Hashable, Sendable {
            var front: UInt32, back: UInt32, extrusion: UInt32, frontChamfer: UInt32, backChamfer: UInt32

            public init(assignAll all: UInt32) {
                self.init(front: all, back: all, extrusion: all, frontChamfer: all, backChamfer: all)
            }

            public init(front: UInt32 = 0, back: UInt32 = 0, extrusion: UInt32 = 0, frontChamfer: UInt32 = 0, backChamfer: UInt32 = 0) {
                self.front = front
                self.back = back
                self.extrusion = extrusion
                self.frontChamfer = frontChamfer
                self.backChamfer = backChamfer
            }
        }

        public var extrusionMethod = ExtrusionMethod.linear(depth: 0.25)
        public var boundaryResolution = CurveStrokeResolution.uniformSegmentsPerSpan(segmentCount: 6)
        /// How far in from its outline an end's rounded off, and how far out beyond the extrusion.
        public var chamferRadius: Float = 0
        public var chamferMode = ChamferMode.both
        public var chamferResolution = CurveStrokeResolution.uniformSegmentsPerSpan(segmentCount: 8)
        /// The way from the outline, at (0, 0), in to the end, at (1, 1): x in, and y out. Nil for a quarter circle.
        public var chamferProfile: Path?
        public var materialAssignment = MaterialAssignment(assignAll: 0)

        public init() {}
    }

    /// A path given depth: a part for each of its ends, its sides and its chamfers.
    convenience nonisolated init(extruding path: Path, extrusionOptions: ShapeExtrusionOptions = ShapeExtrusionOptions()) async throws {
        try self.init(from: Self.contents(extruding: path, extrusionOptions))
    }

    /// A path given depth, before it returns.
    convenience nonisolated init(extruding path: Path, extrusionOptions: ShapeExtrusionOptions = ShapeExtrusionOptions()) throws {
        try self.init(from: Self.contents(extruding: path, extrusionOptions))
    }

    private nonisolated static func contents(extruding path: Path, _ extrusionOptions: ShapeExtrusionOptions) throws -> Contents {
        var contents = Contents()
        let contours = PathOutline.contours(path, lines: extrusionOptions.boundaryResolution.count)
        let parts = try Extrusion(extrusionOptions).parts(of: contours, named: "")
        if !parts.isEmpty { contents.models = MeshModelCollection([Model(id: "Extruded Shape", parts: parts)]) }
        return contents
    }

    /// Text given depth. Its sizes are points, 72 to a metre, and so are the options'. It's in the font of its first
    /// characters, 12 point without one.
    convenience nonisolated init(extruding string: AttributedString, textOptions: GenerateTextOptions = GenerateTextOptions(),
                                 extrusionOptions: ShapeExtrusionOptions = ShapeExtrusionOptions()) async throws {
        try self.init(from: Self.contents(extruding: string, textOptions, extrusionOptions))
    }

    /// Text given depth, before it returns.
    convenience nonisolated init(extruding string: AttributedString, textOptions: GenerateTextOptions = GenerateTextOptions(),
                                 extrusionOptions: ShapeExtrusionOptions = ShapeExtrusionOptions()) throws {
        try self.init(from: Self.contents(extruding: string, textOptions, extrusionOptions))
    }

    private nonisolated static func contents(extruding string: AttributedString, _ textOptions: GenerateTextOptions,
                                             _ extrusionOptions: ShapeExtrusionOptions) throws -> Contents {
        var contents = Contents()
        let scale: Float = 1 / 72
        if let layout = string.layout(frame: textOptions.containerFrame) {
            var glyphs: [(name: String, parts: [MeshResource.Part])] = []
            for (index, placed) in layout.glyphs.enumerated() where !placed.glyph.contours.isEmpty {
                let contours = placed.glyph.contours.map { $0.map { (placed.origin + $0 * layout.scale) } }
                glyphs.append(("Glyph \(index)", try Extrusion(extrusionOptions, scale: scale).parts(of: contours, named: "")))
            }
            contents.models = MeshModelCollection(glyphs.filter { !$0.parts.isEmpty }.map { Model(id: $0.name, parts: $0.parts) })
        }
        return contents
    }
}

extension AttributedString {

    /// Its glyphs set at 72 points to a metre.
    func layout(frame: CGRect?, alignment: CTTextAlignment = .left) -> TextLayout? {
        let text = String(characters)
        var font = MeshResource.Font.systemFont(ofSize: 12)
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        if let given = runs.first?.appKit.font { font = given }
        #elseif canImport(UIKit)
        if let given = runs.first?.uiKit.font { font = given }
        #endif
        guard !text.isEmpty, var file = FontFile(font), let glyphs = TextGlyphs.load(file, for: text, flatness: TextMesh.flatness) else { return nil }
        file.size /= 72
        let placed = frame.map { CGRect(x: $0.minX / 72, y: $0.minY / 72, width: $0.width / 72, height: $0.height / 72) } ?? .zero
        return TextLayout(text, font: glyphs, size: file.size, frame: placed, alignment: alignment, lineBreakMode: .byWordWrapping)
    }
}

enum PathOutline {

    /// A path's closed outlines, each curve so many lines.
    static func contours(_ path: Path, lines: Int) -> [[SIMD2<Float>]] {
        strokes(path, lines: lines).compactMap { stroke in
            var points: [SIMD2<Float>] = []
            for p in stroke where points.last != p { points.append(p) }
            if points.count > 1, points.first == points.last { points.removeLast() }
            return points.count >= 3 ? points : nil
        }
    }

    static func strokes(_ path: Path, lines: Int) -> [[SIMD2<Float>]] {
        func vector(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
        var strokes: [[SIMD2<Float>]] = [], current: [SIMD2<Float>] = []
        func finish() {
            if current.count > 1 { strokes.append(current) }
            current = []
        }
        path.forEach { element in
            switch element {
            case .move(let p):
                finish()
                current = [vector(p)]
            case .line(let p): current.append(vector(p))
            case .quadCurve(let end, let control):
                let a = current.last ?? vector(end), b = vector(control), c = vector(end)
                for step in 1...lines {
                    let t = Float(step) / Float(lines), u = 1 - t
                    current.append(a * (u * u) + b * (2 * u * t) + c * (t * t))
                }
            case .curve(let end, let control1, let control2):
                let a = current.last ?? vector(end), b = vector(control1), c = vector(control2), d = vector(end)
                for step in 1...lines {
                    let t = Float(step) / Float(lines), u = 1 - t
                    let first = a * (u * u * u) + b * (3 * u * u * t), second = c * (3 * u * t * t) + d * (t * t * t)
                    current.append(first + second)
                }
            case .closeSubpath:
                let start = current.first
                finish()
                if let start { current = [start] }
            @unknown default: break
            }
        }
        finish()
        return strokes
    }
}

/// Makes the parts of a shape with depth.
struct Extrusion {

    /// A copy of the outline: how far in from it, how far beyond its end, and where.
    private struct Ring {
        var inset: Float = 0
        var beyond: Float = 0
        var place: Matrix4x4
        /// Which way its surface faces, in the plane of the outline's own way out and the end's.
        var normal = SIMD2<Float>(1, 0)
    }

    private let options: MeshResource.ShapeExtrusionOptions
    /// Metres for the options' lengths.
    private let scale: Float

    init(_ options: MeshResource.ShapeExtrusionOptions, scale: Float = 1) {
        self.options = options
        self.scale = scale
    }

    /// Where the shape's copies are, from its back to its front.
    private var places: [Matrix4x4] {
        func moved(_ p: SIMD3<Float>) -> Matrix4x4 { Transform(translation: p).matrix }
        switch options.extrusionMethod {
        case .linear(let depth):
            let half = max(depth, 0) * scale / 2
            return half > 0 ? [moved(SIMD3(0, 0, -half)), moved(SIMD3(0, 0, half))] : [.identity]
        case .traceTransforms(let transforms): return transforms
        case .tracePositions(let positions):
            guard positions.count > 1 else { return positions.map(moved) }
            var facing = SIMD3<Float>(0, 0, 1), rotation = Quaternion.identity
            return positions.indices.map { i in
                let along = positions[min(i + 1, positions.count - 1)] - positions[max(i - 1, 0)]
                if along.length > 1e-9 {
                    rotation = (Quaternion(turning: facing, to: along.normalized) * rotation).normalized
                    facing = along.normalized
                }
                return Transform(rotation: rotation, translation: positions[i] * scale).matrix
            }
        }
    }

    /// From the outline in and out to the end, as fractions of the radius.
    private func profile() throws -> [SIMD2<Float>] {
        guard let path = options.chamferProfile else {
            var quarter = Path()
            let k = 0.5522847498
            quarter.move(to: .zero)
            quarter.addCurve(to: CGPoint(x: 1, y: 1), control1: CGPoint(x: 0, y: k), control2: CGPoint(x: 1 - k, y: 1))
            return PathOutline.strokes(quarter, lines: options.chamferResolution.count)[0]
        }
        guard let points = PathOutline.strokes(path, lines: options.chamferResolution.count).first, let first = points.first, let last = points.last,
              first.lengthSquared < 1e-6, (last - SIMD2(1, 1)).lengthSquared < 1e-6 else {
            throw ShapeExtrusionError.invalidChamferProfile(details: "Chamfer profile must span from (0, 0) to (1, 1)")
        }
        return points
    }

    func parts(of contours: [[SIMD2<Float>]], named name: String) throws -> [MeshResource.Part] {
        guard !contours.isEmpty, let back = places.first, let front = places.last else { return [] }
        let box = contours.joined().reduce((SIMD2<Float>(repeating: .infinity), SIMD2<Float>(repeating: -.infinity))) {
            (SIMD2(min($0.0.x, $1.x), min($0.0.y, $1.y)), SIMD2(max($0.1.x, $1.x), max($0.1.y, $1.y)))
        }
        let outlines = contours.map { Outline($0, among: contours) }
        let radius = max(options.chamferRadius, 0) * scale, profile = radius > 0 ? try profile() : []
        let isFrontRound = radius > 0 && options.chamferMode != .back, isBackRound = radius > 0 && options.chamferMode != .front
        let materials = options.materialAssignment
        var parts: [MeshResource.Part] = []

        func part(_ id: String, _ material: UInt32, _ mesh: Sheet) {
            guard !mesh.indices.isEmpty else { return }
            var part = MeshResource.Part(id: name + id, materialIndex: Int(material))
            part.positions = MeshBuffers.Positions(mesh.positions)
            part.normals = MeshBuffers.Normals(mesh.normals)
            part.textureCoordinates = MeshBuffers.TextureCoordinates(mesh.flat.map { ($0 - box.0) / SIMD2(max(box.1.x - box.0.x, 1e-9), max(box.1.y - box.0.y, 1e-9)) })
            part.triangleIndices = MeshBuffers.TriangleIndices(mesh.indices)
            parts.append(part)
        }
        func end(_ place: Matrix4x4, isFront: Bool, isRound: Bool) -> Sheet {
            let inset = outlines.map { outline in outline.points.indices.map { outline.point($0, inset: isRound ? radius : 0) } }
            let out: Float = isRound ? (isFront ? radius : -radius) : 0
            var sheet = Sheet()
            let facing = place.normalMatrix.transformDirection(SIMD3(0, 0, isFront ? 1 : -1)).normalized
            for p in inset.joined() {
                sheet.positions.append(place.transformPoint(SIMD3(p.x, p.y, out)))
                sheet.normals.append(facing)
                sheet.flat.append(p)
            }
            for t in Triangulation.triangulate(inset) {
                sheet.indices += (isFront ? [t.x, t.y, t.z] : [t.x, t.z, t.y]).map(UInt32.init)
            }
            return sheet
        }
        func rounded(_ place: Matrix4x4, isFront: Bool) -> Sheet {
            let side: Float = isFront ? 1 : -1
            return sheet(outlines, profile.indices.map { i in
                let along = profile[min(i + 1, profile.count - 1)] - profile[max(i - 1, 0)]
                let length = max(along.lengthSquared.squareRoot(), 1e-9)
                // The way out from a surface that goes in by x and out by y.
                return Ring(inset: profile[i].x * radius, beyond: profile[i].y * radius * side, place: place,
                            normal: SIMD2(along.y, along.x * side) / length)
            })
        }

        part((isFrontRound ? "Post" : "Pre") + "-Inset Shape (Front)", materials.front, end(front, isFront: true, isRound: isFrontRound))
        part((isBackRound ? "Post" : "Pre") + "-Inset Shape (Back)", materials.back, end(back, isFront: false, isRound: isBackRound))
        if isFrontRound { part("Shape Inset Joiner Patch (Front)", materials.frontChamfer, rounded(front, isFront: true)) }
        if isBackRound { part("Shape Inset Joiner Patch (Back)", materials.backChamfer, rounded(back, isFront: false)) }
        if places.count > 1 { part("Shape Extrusion", materials.extrusion, sheet(outlines, places.map { Ring(place: $0) })) }
        return parts
    }

    private struct Sheet {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        /// Where each is on the shape, flat.
        var flat: [SIMD2<Float>] = []
        var indices: [UInt32] = []
    }

    /// A closed outline with the way out from each edge.
    private struct Outline {
        let points: [SIMD2<Float>]
        let edges: [SIMD2<Float>]

        init(_ points: [SIMD2<Float>], among all: [[SIMD2<Float>]]) {
            self.points = points
            let outward = TextMesh.outwardSign(points, all: all)
            edges = points.indices.map { i in
                let d = points[(i + 1) % points.count] - points[i]
                let length = d.lengthSquared.squareRoot()
                return length > 0 ? SIMD2(-d.y, d.x) * outward / length : .zero
            }
        }

        func before(_ i: Int) -> SIMD2<Float> { edges[(i + edges.count - 1) % edges.count] }

        /// A point moved in from both of its edges, but no more than four times as far.
        func point(_ i: Int, inset: Float) -> SIMD2<Float> {
            guard inset != 0 else { return points[i] }
            let a = before(i), b = edges[i]
            return points[i] - (a + b) / max(1 + (a * b).sum(), 0.25) * inset
        }

        /// The way out at an edge's end: both edges' where the outline's smooth there, else the edge's own.
        func normal(edge: Int, atEnd: Bool) -> SIMD2<Float> {
            let a = edges[edge], b = atEnd ? edges[(edge + 1) % edges.count] : before(edge)
            guard (a * b).sum() > 0.82 else { return a } // cos 35°
            let sum = a + b
            return sum / sum.lengthSquared.squareRoot()
        }
    }

    /// The surface between copies of the outlines.
    private func sheet(_ outlines: [Outline], _ rings: [Ring]) -> Sheet {
        var sheet = Sheet()
        let turns = rings.map(\.place.normalMatrix)
        for outline in outlines {
            for edge in outline.points.indices where outline.edges[edge] != .zero {
                let start = sheet.positions.count, next = (edge + 1) % outline.points.count
                for (ring, turn) in zip(rings, turns) {
                    for (point, atEnd) in [(edge, false), (next, true)] {
                        let p = outline.point(point, inset: ring.inset), n = outline.normal(edge: edge, atEnd: atEnd) * ring.normal.x
                        sheet.positions.append(ring.place.transformPoint(SIMD3(p.x, p.y, ring.beyond)))
                        sheet.normals.append(turn.transformDirection(SIMD3(n.x, n.y, ring.normal.y)).normalized)
                        sheet.flat.append(p)
                    }
                }
                for ring in 0..<rings.count - 1 {
                    let a = start + ring * 2, b = a + 1, c = a + 2, d = a + 3
                    for triangle in [[a, b, d], [a, d, c]] {
                        let (p, q, r) = (sheet.positions[triangle[0]], sheet.positions[triangle[1]], sheet.positions[triangle[2]])
                        // Counter-clockwise from outside.
                        let faces = (q - p).cross(r - p).dot(sheet.normals[triangle[0]] + sheet.normals[triangle[1]] + sheet.normals[triangle[2]]) >= 0
                        sheet.indices += (faces ? triangle : [triangle[0], triangle[2], triangle[1]]).map(UInt32.init)
                    }
                }
            }
        }
        return sheet
    }
}

private extension SIMD2<Float> {
    var lengthSquared: Float { (self * self).sum() }
}
