import Testing
@testable import SceneRAVE

@Suite struct RAVEContextTests {
    private let red: UInt32 = 0xFFFF_0000, green: UInt32 = 0xFF00_FF00, black: UInt32 = 0xFF00_0000

    private func context(depth: Bool = true, double: Bool = false) -> RAVEContext {
        var context = RAVEContext(width: 8, height: 8, hasDepth: depth, isDoubleBuffered: double)!
        context.state.background = (1, 0, 0, 0)
        context.start()
        return context
    }

    private func vertex(_ x: Float, _ y: Float, _ z: Float = 0.5, _ color: SIMD4<Float> = [1, 0, 0, 1]) -> RAVEVertex {
        RAVEVertex(x: x, y: y, z: z, red: color.x, green: color.y, blue: color.z, alpha: color.w)
    }

    /// A rectangle of two triangles.
    private func square(_ size: Float, _ z: Float, _ color: SIMD4<Float>) -> [RAVEVertex] {
        [vertex(0, 0, z, color), vertex(size, 0, z, color), vertex(0, size, z, color), vertex(size, size, z, color)]
    }

    @Test func sizesAreChecked() {
        #expect(RAVEContext(width: 0, height: 8) == nil)
        #expect(RAVEContext(width: 8, height: RAVEContext.maximumSize + 1) == nil)
    }

    @Test func aFrameStartsAsTheBackground() {
        #expect(context().pixels.allSatisfy { $0 == black })
    }

    @Test func trianglesCoverASquareOnce() {
        var drawn = context(depth: false)
        drawn.state.blend = .interpolated
        // Half red, mixed once a pixel: a pixel both triangles drew would be redder.
        drawn.draw(square(8, 0.5, [1, 0, 0, 0.5]), as: .strip)
        #expect(Set(drawn.pixels) == [0xFF80_0000])
    }

    @Test func eitherWayRoundIsDrawn() {
        var one = context(), other = context()
        one.triangle(vertex(0, 0), vertex(8, 0), vertex(0, 8))
        other.triangle(vertex(0, 0), vertex(0, 8), vertex(8, 0))
        #expect(one.pixels == other.pixels && one.pixels.contains(red))
    }

    @Test func theNearerPixelStays() {
        var drawn = context()
        drawn.draw(square(8, 0.2, [1, 0, 0, 1]), as: .strip)
        drawn.draw(square(8, 0.6, [0, 1, 0, 1]), as: .strip)
        #expect(drawn.pixels.allSatisfy { $0 == red })
        drawn.state.depthFunction = .none
        drawn.draw(square(8, 0.6, [0, 1, 0, 1]), as: .strip)
        #expect(drawn.pixels.allSatisfy { $0 == green })
    }

    @Test func depthCanBeTheInverseDistance() {
        var drawn = context()
        drawn.state.comparesInverseW = true
        func at(_ inverseW: Float, _ color: SIMD4<Float>) -> [RAVEVertex] {
            square(8, 0, color).map { var vertex = $0; vertex.inverseW = inverseW; return vertex }
        }
        drawn.draw(at(2, [1, 0, 0, 1]), as: .strip)
        drawn.draw(at(1, [0, 1, 0, 1]), as: .strip)
        #expect(drawn.pixels.allSatisfy { $0 == red })
    }

    @Test func colorsAreInterpolated() {
        var drawn = context()
        drawn.draw([vertex(0, 0, 0, [0, 0, 0, 1]), vertex(8, 0, 0, [1, 0, 0, 1]), vertex(0, 8, 0, [0, 0, 0, 1]),
                    vertex(8, 8, 0, [1, 0, 0, 1])], as: .strip)
        let row = (0 ..< 8).map { drawn.pixels[3 * 8 + $0] >> 16 & 0xFF }
        #expect(row == row.sorted() && row[0] < 20 && row[7] > 235)
    }

    @Test func aLineDrawsBothEndsAndItsWidth() {
        var drawn = context()
        drawn.line(vertex(1, 4), vertex(6, 4))
        #expect(drawn.pixels.indices.filter { drawn.pixels[$0] == red } == Array(4 * 8 + 1 ... 4 * 8 + 6))
        drawn.start()
        drawn.state.width = 3
        drawn.line(vertex(1, 4), vertex(6, 4))
        #expect(drawn.pixels.filter { $0 == red }.count == 18)
    }

    @Test func whatIsOutsideIsClipped() {
        var drawn = context()
        drawn.line(vertex(-1e5, 4), vertex(1e5, 4))
        #expect(drawn.pixels.filter { $0 == red }.count == 8)
        drawn.line(vertex(-10, -10), vertex(-5, 20))
        drawn.point(vertex(.nan, 2))
        drawn.point(vertex(1e20, 2))
        drawn.triangle(vertex(.infinity, 0), vertex(0, 0), vertex(0, 8))
        #expect(drawn.pixels.filter { $0 == red }.count == 8)
        drawn.triangle(vertex(-100, -100), vertex(100, -100), vertex(0, 200))
        #expect(drawn.pixels.allSatisfy { $0 == red })
    }

    @Test func aMeshDrawsSubmittedVertices() {
        var drawn = context()
        drawn.submit(square(8, 0.5, [1, 0, 0, 1]))
        drawn.drawMesh(indices: [0, 1, 2, 1, 3, 2, 0, 1, 9])
        #expect(drawn.pixels.allSatisfy { $0 == red })
    }

    @Test func aHiddenFrameShowsWhenItEnds() {
        var drawn = context(double: true)
        drawn.draw(square(8, 0.5, [1, 0, 0, 1]), as: .strip)
        #expect(drawn.pixels.allSatisfy { $0 == 0 })
        drawn.end()
        #expect(drawn.pixels.allSatisfy { $0 == red })
    }

    @Test func aTextureGoesUpFromItsBottomRow() {
        var drawn = context()
        // Green above, red below.
        drawn.state.texture = RAVETexture(width: 1, height: 2, pixels: [green, red])
        var corners = square(8, 0.5, [1, 1, 1, 1])
        for index in corners.indices {
            corners[index].uOverW = corners[index].x / 8
            corners[index].vOverW = 1 - corners[index].y / 8
        }
        drawn.draw(corners, as: .strip, textured: true)
        #expect(drawn.pixels[..<32].allSatisfy { $0 == green } && drawn.pixels[32...].allSatisfy { $0 == red })
        // Half the light.
        drawn.start()
        drawn.state.textureOperation = .modulate
        for index in corners.indices { corners[index].diffuse = (0.5, 0.5, 0.5) }
        drawn.draw(corners, as: .strip, textured: true)
        #expect(drawn.pixels[0] == 0xFF00_8000 && drawn.pixels[63] == 0xFF80_0000)
        #expect(RAVETexture(width: 2, height: 2, pixels: [0]) == nil)
    }
}
