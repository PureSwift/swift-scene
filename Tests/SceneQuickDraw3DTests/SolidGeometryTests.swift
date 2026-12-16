import Foundation
import Testing
import SceneCore
import SceneFormats
import SceneSDL
import SDL3Swift
@testable import SceneQuickDraw3D

private enum Stage {

    static func box(_ min: SIMD3<Float>, _ max: SIMD3<Float>, _ id: Q3SolidGeometryID?, _ attributes: [Q3Attribute] = []) -> Q3Box {
        let size = max - min
        let set = Q3AttributeSet(attributes + (id.map { [.solidGeometryID($0)] } ?? []))
        return Q3Box(Q3BoxData(origin: min, orientation: Q3Vector3D(0, size.y, 0), majorAxis: Q3Vector3D(0, 0, size.z),
                               minorAxis: Q3Vector3D(size.x, 0, 0)), attributeSet: set)
    }

    static func view(_ context: Q3DrawContext, equation: UInt32) -> Q3View {
        let view = Q3View(defaultsFor: context)
        view.renderer?.csgEquation = equation
        return view
    }

    static func frame(equation: UInt32, _ submit: (Q3View) throws -> Void) throws -> RecordedCommandBuffer {
        let backend = HeadlessRenderBackend()
        return try draw(view(Q3BackendDrawContext(backend: backend, width: 64, height: 64), equation: equation), backend, submit)
    }

    static func draw(_ view: Q3View, _ backend: HeadlessRenderBackend, _ submit: (Q3View) throws -> Void) throws -> RecordedCommandBuffer {
        try view.startRendering()
        repeat { try submit(view) } while try view.endRendering() == .retraverse
        return try #require(backend.lastFrame)
    }

    /// The world's triangles in the draws, wound as they were before a transform that mirrors them.
    static func triangles(_ calls: [DrawCall]) -> [[SIMD3<Double>]] {
        calls.flatMap { call in
            let positions = call.mesh.positions.map { p -> SIMD3<Double> in
                let world = call.worldTransform * SIMD4(p, 1)
                return SIMD3(Double(world.x), Double(world.y), Double(world.z))
            }
            let isMirrored = call.worldTransform.determinant < 0
            return call.mesh.triangles(in: call.mesh.submeshes[call.submeshIndex]).map {
                [positions[$0.x], positions[isMirrored ? $0.z : $0.y], positions[isMirrored ? $0.y : $0.z]]
            }
        }
    }

    /// The volume a closed surface encloses, and its area.
    static func measure(_ calls: [DrawCall]) -> (volume: Double, area: Double) {
        func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
            SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        }
        return triangles(calls).reduce(into: (0, 0)) { sum, t in
            sum.volume += (t[0] * cross(t[1], t[2])).sum() / 6
            let n = cross(t[1] - t[0], t[2] - t[0])
            sum.area += (n * n).sum().squareRoot() / 2
        }
    }
}

private struct Numbers: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
        return z ^ z >> 31
    }
}

@Suite struct SolidGeometryTests {

    @Test func equationsAreApples() {
        #expect(Q3CSGEquation.equation { $0.isSuperset(of: [.a, .b]) } == Q3CSGEquation.aAndB)
        #expect(Q3CSGEquation.equation { $0.contains(.a) && !$0.contains(.b) } == Q3CSGEquation.aAndNotB)
        #expect(Q3CSGEquation.equation { $0.contains(.a) && !$0.contains(.b) || !$0.contains(.c) && $0.contains(.d) } == Q3CSGEquation.aAndNotBOrNotCAndD)
        #expect(Q3CSGEquation.equation { !$0.contains(.a) && $0.contains(.b) } == Q3CSGEquation.notAAndB)
        #expect(Q3CSGEquation.equation { !$0.contains(.a) && $0.contains(.b) || $0.contains(.c) && !$0.contains(.b) } == Q3CSGEquation.notAAndBOrCAndNotB)
        // The example in Apple's documentation: A or C, but for B.
        #expect(Q3CSGEquation.equation { ($0.contains(.a) || $0.contains(.c)) && !$0.contains(.b) } == 0x3232_3232)
    }

    /// Five boxes whose corners are whole numbers, so faces often coincide, by any equation: the surface drawn encloses
    /// the cells the equation says are solid, and is as large as the sides between those and the rest, with nothing
    /// drawn twice.
    @Test(arguments: 0..<60) func boxesAreCutAsTheEquationSays(_ seed: Int) throws {
        var numbers = Numbers(state: UInt64(seed))
        let size = 5
        var boxes: [(low: SIMD3<Int>, high: SIMD3<Int>, id: Q3SolidGeometryID)] = []
        for index in 0..<7 {
            var low = SIMD3<Int>(), high = SIMD3<Int>()
            for axis in 0..<3 {
                low[axis] = .random(in: 0..<size, using: &numbers)
                high[axis] = .random(in: low[axis] + 1 ... size, using: &numbers)
            }
            // The last two share solids with the first.
            boxes.append((low, high, Q3SolidGeometryID(rawValue: Int32(index % 5))))
        }
        // What's inside none is empty, or there'd be no end to the solid.
        let equation = UInt32.random(in: .min ... .max, using: &numbers) & ~1
        func isSolid(_ x: Int, _ y: Int, _ z: Int) -> Bool {
            let p = SIMD3(x, y, z)
            let mask = boxes.reduce(0) { mask, box in
                all(p .>= box.low) && all(p .< box.high) ? mask | 1 << UInt32(box.id.rawValue) : mask
            }
            return equation >> UInt32(mask) & 1 == 1
        }
        var volume = 0, area = 0
        for x in -1..<size { for y in -1..<size { for z in -1..<size {
            let here = isSolid(x, y, z)
            volume += here ? 1 : 0
            area += [isSolid(x + 1, y, z), isSolid(x, y + 1, z), isSolid(x, y, z + 1)].count { $0 != here }
        } } }
        let frame = try Stage.frame(equation: equation) { view in
            for box in boxes { try view.submit(Stage.box(SIMD3<Float>(box.low), SIMD3<Float>(box.high), box.id)) }
        }
        let measured = Stage.measure(frame.drawCalls)
        #expect(abs(measured.volume - Double(volume)) < 1e-3, "\(measured) for \(volume), \(area)")
        #expect(abs(measured.area - Double(area)) < 1e-3, "\(measured) for \(volume), \(area)")
    }

    /// A tube without its ends and the disks that close it are one solid, whichever way each is wound, and however
    /// what they're drawn with turns or mirrors them.
    @Test func whatTogetherClosesIsASolid() throws {
        let tube = Q3Cylinder(Q3CylinderData(origin: Q3Point3D(0, -2, 0), orientation: Q3Vector3D(0, 4, 0), majorRadius: Q3Vector3D(0, 0, 0.5),
                                             minorRadius: Q3Vector3D(0.5, 0, 0)))
        let ends = [Q3Disk(Q3DiskData(origin: Q3Point3D(0, -2, 0), majorRadius: Q3Vector3D(0, 0, 0.5), minorRadius: Q3Vector3D(0.5, 0, 0))),
                    Q3Disk(Q3DiskData(origin: Q3Point3D(0, 2, 0), majorRadius: Q3Vector3D(0, 0, 0.5), minorRadius: Q3Vector3D(0.5, 0, 0)))]
        for transform in [nil, Q3Transform(.scale(Q3Vector3D(-1, 1, 1))), Q3Transform(.rotate(axis: .y, radians: 0.3))] {
            let calls = try Stage.frame(equation: Q3CSGEquation.aAndNotB) { view in
                try view.submit(Stage.box(SIMD3(-1, -1, -1), SIMD3(1, 1, 1), .a))
                if let transform { try view.submit(transform) }
                try view.submit(Q3Style(.subdivision(Q3SubdivisionStyle(method: .constant, c1: 16, c2: 4))))
                try view.submit(Q3AttributeSet([.solidGeometryID(.b)]))
                try view.submit(tube)
                for end in ends { try view.submit(end) }
            }.drawCalls
            // Through the box, 2 long, and no ends left: a prism of 16 sides.
            let hole = 8 - Stage.measure(calls).volume
            #expect(abs(hole - 16 * sin(.pi / 8) / 2 * 0.25 * 2) < 1e-3, "\(hole)")
            #expect(calls.count == 2)
        }
    }

    /// The sides of a hole are the cutting solid's, turned to face into it.
    @Test func aHolesSidesFaceIntoIt() throws {
        let calls = try Stage.frame(equation: Q3CSGEquation.aAndNotB) { view in
            try view.submit(Stage.box(SIMD3(-1, -1, -1), SIMD3(1, 1, 1), .a))
            try view.submit(Stage.box(SIMD3(-0.5, -0.5, -2), SIMD3(0.5, 0.5, 2), .b))
        }.drawCalls
        let sides = try #require(calls.last).mesh
        let normals = try #require(sides.stream(.normal))
        for (i, p) in sides.positions.enumerated() {
            let n = Array(normals[i])
            #expect(n[2] == 0 && p.x * n[0] + p.y * n[1] < -0.49, "\(p), \(n)")
        }
        // Wound to match.
        for t in Stage.triangles([calls[1]]) {
            let a = t[1] - t[0], b = t[2] - t[0], middle = (t[0] + t[1] + t[2]) / 3
            let normal = SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
            #expect((normal * SIMD3(middle.x, middle.y, 0)).sum() < 0)
        }
    }

    /// Triangles that meet have the same corners along the side they share, to the last bit, so no background shows
    /// between them: a box with a ball cut out of its corner has gaps only where the ball was.
    @Test func cutsLeaveNoCracks() throws {
        let calls = try Stage.frame(equation: Q3CSGEquation.aAndNotB) { view in
            try view.submit(Stage.box(SIMD3(-1.1, -1.2, -1.3), SIMD3(0.3, 0.2, 0.4), .a))
            try view.submit(Q3Style(.subdivision(Q3SubdivisionStyle(method: .constant, c1: 24, c2: 12))))
            try view.submit(Q3Ellipsoid(Q3EllipsoidData(), attributeSet: Q3AttributeSet([.solidGeometryID(.b)])))
        }.drawCalls
        let mesh = try #require(calls.first).mesh
        let positions = mesh.positions
        var sides: [[SIMD3<Float>]: Int] = [:]
        for t in mesh.triangles(in: mesh.submeshes[0]) {
            for (from, to) in [(t.x, t.y), (t.y, t.z), (t.z, t.x)] where positions[from] != positions[to] {
                sides[[positions[from], positions[to]], default: 0] += 1
                sides[[positions[to], positions[from]], default: 0] -= 1
            }
        }
        let gaps = sides.filter { $0.value != 0 }
        #expect(!gaps.isEmpty)
        for p in gaps.keys.joined() {
            // The ball's flat faces are a little inside it.
            let distance = (p * p).sum().squareRoot()
            #expect(distance > 0.95 && distance < 1.0001, "\(p)")
        }
    }

    /// The same where the triangles are in different draws, as a box's faces that shine differently are, and only one
    /// of them is cut.
    @Test func cutsLeaveNoCracksBetweenDraws() throws {
        let calls = try Stage.frame(equation: Q3CSGEquation.aAndNotB) { view in
            let box = Stage.box(SIMD3(-1, -1, -1), SIMD3(1, 1, 1), .a)
            var data = box.data
            data.faceAttributeSets = (0..<6).map { Q3AttributeSet([.specularControl(Float($0 + 1))]) }
            try view.submit(Q3Box(data, attributeSet: Q3AttributeSet([.solidGeometryID(.a)])))
            try view.submit(Stage.box(SIMD3(-0.4, -0.3, -0.2), SIMD3(0.3, 2, 0.6), .b))
        }.drawCalls
        #expect(calls.count > 6)
        // The sides along the first box's edges, where its faces meet.
        var sides: [[SIMD3<Double>]: Int] = [:]
        for t in Stage.triangles(calls) {
            for (from, to) in [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])] where from != to {
                guard (0..<3).count(where: { abs(from[$0]) == 1 && from[$0] == to[$0] }) == 2 else { continue }
                sides[[from, to], default: 0] += 1
                sides[[to, from], default: 0] -= 1
            }
        }
        #expect(!sides.isEmpty && sides.values.allSatisfy { $0 == 0 })
    }

    /// What's cut keeps its colours and texture coordinates where they were.
    @Test func cutCornersAreBetweenTheirTriangles() throws {
        let calls = try Stage.frame(equation: Q3CSGEquation.aAndB) { view in
            try view.submit(Stage.box(SIMD3(0, 0, 0), SIMD3(4, 4, 4), .a, [.diffuseColor(Q3ColorRGB(1, 0, 0))]))
            try view.submit(Stage.box(SIMD3(1, 1, -1), SIMD3(2, 3, 5), .b, [.diffuseColor(Q3ColorRGB(0, 0, 1))]))
        }.drawCalls
        for (call, red) in zip(calls, [Float(1), 0]) {
            let colors = try #require(call.mesh.stream(.color))
            for i in 0..<call.mesh.vertexCount {
                let c = Array(colors[i])
                #expect(abs(c[0] - red) < 1e-5 && abs(c[2] - (1 - red)) < 1e-5 && abs(c[3] - 1) < 1e-5)
            }
            #expect(call.mesh.positions.allSatisfy { $0.x > 0.999 && $0.x < 2.001 && $0.y > 0.999 && $0.y < 3.001 })
        }
        #expect(calls.count == 2)
    }

    @Test func onlySolidsWithAnEquationAreCut() throws {
        let a = Stage.box(SIMD3(-1, -1, -1), SIMD3(1, 1, 1), .a), b = Stage.box(SIMD3(-0.5, -0.5, -2), SIMD3(0.5, 0.5, 2), .b)
        let plain = Stage.box(SIMD3(-0.5, -2, -0.5), SIMD3(0.5, 2, 0.5), nil), none = Stage.box(SIMD3(-2, -0.5, -0.5), SIMD3(2, 0.5, 0.5), Q3SolidGeometryID.none)
        let uncut = [1, 1, 1, 1].map { _ in 36 }
        let submit: (Q3View) throws -> Void = { view in for box in [a, b, plain, none] { try view.submit(box) } }
        #expect(try Stage.frame(equation: 0, submit).drawCalls.map(\.mesh.vertexCount) == uncut)
        // Those with no ID are whole, whatever they cross.
        let cut = try Stage.frame(equation: Q3CSGEquation.aAndB, submit).drawCalls
        #expect(cut.count == 4 && cut[0].mesh.vertexCount == 36 && cut[1].mesh.vertexCount == 36)
        #expect(abs(Stage.measure(Array(cut[2...])).volume - 2) < 1e-4)
        // Drawn as its edges, or by the wireframe renderer, nothing's solid.
        let edges = try Stage.frame(equation: Q3CSGEquation.aAndB) { view in
            try view.submit(Q3Style(.fill(.edges)))
            try view.submit(a)
        }.drawCalls
        #expect(edges.count == 1 && edges[0].mesh.submeshes[0].primitive == .lines)
        let backend = HeadlessRenderBackend()
        let view = Stage.view(Q3BackendDrawContext(backend: backend, width: 64, height: 64), equation: 0)
        view.renderer = Q3WireFrameRenderer()
        view.renderer?.csgEquation = Q3CSGEquation.aAndB
        #expect(try Stage.draw(view, backend, submit).drawCalls.count == 4)
    }

    @Test func theIDPassesDown() throws {
        let group = Q3DisplayGroup()
        try group.add(Q3AttributeSet([.solidGeometryID(.b)]))
        try group.add(Stage.box(SIMD3(0, 0, 0), SIMD3(1, 1, 3), nil))
        let calls = try Stage.frame(equation: Q3CSGEquation.aAndNotB) { view in
            try view.submit(Q3AttributeSet([.solidGeometryID(.a)]))
            try view.submit(group)
            try view.submit(Stage.box(SIMD3(0, 0, 1), SIMD3(2, 1, 2), nil))
            guard case .solidGeometryID(.a) = view.attributeSetState()?[.solidGeometryID] else { Issue.record("The view has no ID"); return }
        }.drawCalls
        #expect(abs(Stage.measure(calls).volume - 1) < 1e-4)
    }

    /// Nothing is cut again until something changes, and what's cut again takes the place of what was.
    @Test func cutsAreKept() throws {
        let backend = HeadlessRenderBackend()
        let view = Stage.view(Q3BackendDrawContext(backend: backend, width: 64, height: 64), equation: Q3CSGEquation.aAndNotB)
        let a = Stage.box(SIMD3(-1, -1, -1), SIMD3(1, 1, 1), .a), b = Stage.box(SIMD3(-0.5, -0.5, -2), SIMD3(0.5, 0.5, 2), .b)
        func keys(_ x: Float) throws -> [ResourceKey] {
            try Stage.draw(view, backend) { view in
                try view.submit(a)
                try view.submit(Q3Transform(.translate(Q3Vector3D(x, 0, 0))))
                try view.submit(b)
            }.drawCalls.compactMap(\.meshKey)
        }
        let first = try keys(0)
        #expect(try first.count == 2 && keys(0) == first)
        let moved = try keys(0.25)
        #expect(moved.map(\.id) == first.map(\.id) && zip(moved, first).allSatisfy { $0.revision != $1.revision })
        // Out of the way, the box is whole, drawn from its own mesh.
        let whole = try keys(5)
        #expect(whole.count == 1 && whole[0].id != first[0].id)
    }

    @Test func seenThroughSolidsAndShadowsAreCut() throws {
        let clear: [Q3Attribute] = [.transparencyColor(Q3ColorRGB(0.5, 0.5, 0.5))]
        let calls = try Stage.frame(equation: Q3CSGEquation.aAndNotB) { view in
            try view.submit(Stage.box(SIMD3(-1, -1, -1), SIMD3(1, 1, 1), .a, clear))
            try view.submit(Stage.box(SIMD3(-0.5, -0.5, -2), SIMD3(0.5, 0.5, 2), .b))
        }.drawCalls
        #expect(calls.map(\.castsShadow) == [true, false] && abs(Stage.measure(calls).volume - 6) < 1e-4)
    }

    @Test func metafilesKeepTheID() throws {
        for encoding in [.binary(.bigEndian), .binary(.littleEndian), .text] as [Metafile3D.Encoding] {
            let bytes = try Q3Metafile.write([Stage.box(.zero, SIMD3(1, 1, 1), .d)], encoding: encoding)
            let box = try #require(try Q3Metafile.read(bytes).first as? Q3Box)
            guard case .solidGeometryID(let id) = box.attributeSet?[.solidGeometryID] else { Issue.record("No ID in \(encoding)"); continue }
            #expect(id == .d)
            if encoding == .text { #expect(String(decoding: bytes, as: UTF8.self).contains("InteractiveCSGId")) }
        }
    }
}

/// Whether a window can be opened here: not on a headless build machine. SDL's video starts on the main thread.
@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct SolidGeometryRenderTests {

    /// A red box with a round hole through it toward the camera, whose sides are blue, on black.
    @Test func aHoleIsSeenThrough() throws {
        let size = 128
        let context = Q3BackendDrawContext(backend: try SDLOffscreenRenderBackend(), width: size, height: size,
                                           data: Q3DrawContextData(clearImageColor: Q3ColorARGB(a: 1, r: 0, g: 0, b: 0)))
        var image: ImageBuffer?
        context.finishFrame = { backend, frame in image = try backend.snapshot(frame) }
        let view = Stage.view(context, equation: Q3CSGEquation.aAndNotB)
        var cylinder = Q3CylinderData(origin: Q3Point3D(0, 0, -2), orientation: Q3Vector3D(0, 0, 4), majorRadius: Q3Vector3D(0.5, 0, 0),
                                      minorRadius: Q3Vector3D(0, 0.5, 0))
        cylinder.caps = [.top, .bottom]
        try view.startRendering()
        repeat {
            try view.submit(Stage.box(SIMD3(-1, -1, -1), SIMD3(1, 1, 1), .a, [.diffuseColor(Q3ColorRGB(1, 0, 0))]))
            try view.submit(Q3Cylinder(cylinder, attributeSet: Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 0, 1)), .solidGeometryID(.b)])))
        } while try view.endRendering() == .retraverse
        let pixels = try #require(image)
        func color(_ x: Int, _ y: Int) -> [UInt8] { Array(pixels.pixels[(y * pixels.bytesPerRow + x * 4)..<(y * pixels.bytesPerRow + x * 4 + 3)]) }
        #expect(color(size / 2, size / 2) == [0, 0, 0])
        let row = (0..<size).map { color($0, size / 2) }
        #expect(row.contains([255, 0, 0]) && row.contains([0, 0, 255]))
        #expect(Set(row) == [[0, 0, 0], [255, 0, 0], [0, 0, 255]])
    }
}
