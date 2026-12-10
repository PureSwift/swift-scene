//
//  LayoutTests.swift
//  Physics3DTests
//

import Testing

/// Physics3D's types have Box3D's C layouts, so a value can be handed to
/// the C library as its bytes.
@Suite struct LayoutTests {

    @Test func layoutsAreBox3DsLayouts() {
        for (name, size, stride, cStride, alignment, cAlignment) in C.layouts {
            #expect(stride == cStride, "\(name): stride \(stride), C's \(cStride)")
            #expect(size <= cStride, "\(name): size \(size), C's stride \(cStride)")
            #expect(alignment == cAlignment, "\(name): alignment \(alignment), C's \(cAlignment)")
        }
    }

    @Test func layoutsKeepFieldOffsets() {
        for (name, offset, cOffset) in C.offsets {
            #expect(offset != nil && offset == cOffset, "\(name): offset \(String(describing: offset)), C's \(String(describing: cOffset))")
        }
    }
}
