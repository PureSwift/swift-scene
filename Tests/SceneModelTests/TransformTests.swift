import SceneCore
import SceneModel
import Testing

/// Transforms and animated values against Model I/O's recorded behavior.
@Suite struct TransformTests {

    static func floats(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z] }
    static func floats(_ v: SIMD4<Float>) -> [Float] { [v.x, v.y, v.z, v.w] }

    static func check(_ transform: ModelTransform, _ label: String, in reference: DataModelReference,
                      tolerance: Float = 1e-5, sourceLocation: SourceLocation = #_sourceLocation) throws {
        for (part, value) in [("translation", transform.translation), ("rotation", transform.rotation),
                              ("shear", transform.shear), ("scale", transform.scale)] {
            #expect(close(floats(value), try reference.floats("\(label).\(part)"), tolerance: tolerance),
                    "\(label).\(part): \(value)", sourceLocation: sourceLocation)
        }
        #expect(close(transform.matrix.columnMajorElements, try reference.floats("\(label).matrix"), tolerance: tolerance),
                "\(label).matrix", sourceLocation: sourceLocation)
    }

    @Test func partsComposeAsInModelIO() throws {
        let reference = try DataModelReference.named("transform")
        let identity = ModelTransform()
        try Self.check(identity, "default", in: reference)
        #expect([identity.minimumTime, identity.maximumTime] == (try reference.values("default.times")))
        #expect(identity.keyTimes == (try reference.values("default.keyTimes")))
        #expect(identity.resetsTransform == (try reference.flag("default.resetsTransform")))

        let cases: [(String, (ModelTransform) -> Void)] = [
            ("translation", { $0.translation = SIMD3(1, 2, 3) }),
            ("rotation", { $0.rotation = SIMD3(0.1, 0.2, 0.3) }),
            ("rotationX", { $0.rotation = SIMD3(0.5, 0, 0) }),
            ("shear", { $0.shear = SIMD3(0.1, 0.2, 0.3) }),
            ("scale", { $0.scale = SIMD3(2, 3, 4) }),
            ("all", {
                $0.translation = SIMD3(1, 2, 3); $0.rotation = SIMD3(0.1, 0.2, 0.3)
                $0.shear = SIMD3(0.1, 0.2, 0.3); $0.scale = SIMD3(2, 3, 4)
            }),
        ]
        for (name, set) in cases {
            let transform = ModelTransform()
            set(transform)
            try Self.check(transform, "set.\(name)", in: reference)
            #expect(close(transform.rotationMatrix(at: 0).columnMajorElements,
                          try reference.floats("set.\(name).rotationMatrix")), "\(name)")
        }
    }

    @Test func matricesDecomposeAsInModelIO() throws {
        let reference = try DataModelReference.named("transform")
        let source = ModelTransform()
        source.translation = SIMD3(4, -5, 6)
        source.rotation = SIMD3(0.3, -0.7, 1.1)
        source.shear = SIMD3(0.2, -0.1, 0.4)
        source.scale = SIMD3(1.5, -2, 0.5)
        // A mirroring matrix decomposes to three negative scales and a rotation turned to match.
        try Self.check(ModelTransform(matrix: source.matrix), "decomposed", in: reference, tolerance: 1e-4)
        let set = ModelTransform()
        set.matrix = source.matrix
        try Self.check(set, "setMatrix", in: reference, tolerance: 1e-4)
        let pure = ModelTransform(matrix: Matrix4x4(rotation: Quaternion(angle: 2.5, around: SIMD3<Float>(1, 2, 3).normalized)))
        #expect(close(Self.floats(pure.rotation), try reference.floats("decomposed.largeRotation.rotation"), tolerance: 1e-4))
        #expect(close(Self.floats(pure.scale), try reference.floats("decomposed.largeRotation.scale"), tolerance: 1e-5))
        #expect(close(pure.matrix.columnMajorElements, try reference.floats("decomposed.largeRotation.matrix"), tolerance: 1e-5))
    }

    @Test func keysInterpolateAndCountAsInModelIO() throws {
        let reference = try DataModelReference.named("transform")
        let keyed = ModelTransform()
        keyed.setTranslation(SIMD3(0, 0, 0), at: 0)
        keyed.setTranslation(SIMD3(10, 20, 0), at: 2)
        keyed.setRotation(SIMD3(0, 0, 0), at: 0)
        keyed.setRotation(SIMD3(0, 3, 0), at: 2)
        keyed.setScale(SIMD3(1, 1, 1), at: 1)
        #expect(keyed.keyTimes == (try reference.values("keyed.keyTimes")))
        #expect([keyed.minimumTime, keyed.maximumTime] == (try reference.values("keyed.times")))
        for time in [-1.0, 0, 0.5, 1, 2, 3] {
            #expect(close(Self.floats(keyed.translation(at: time)), try reference.floats("keyed.translation.\(time)")), "\(time)")
            #expect(close(Self.floats(keyed.rotation(at: time)), try reference.floats("keyed.rotation.\(time)")), "\(time)")
            #expect(close(keyed.localTransform(at: time).columnMajorElements,
                          try reference.floats("keyed.localTransform.\(time)")), "\(time)")
        }
        // Untimed, the parts are the first key's and the matrix the last's.
        #expect(close(Self.floats(keyed.translation), try reference.floats("keyed.translation")))
        #expect(close(keyed.matrix.columnMajorElements, try reference.floats("keyed.matrix")))

        let local = ModelTransform()
        local.setLocalTransform(Matrix4x4(diagonal: SIMD4(2, 2, 2, 1)), at: 1)
        local.setLocalTransform(Matrix4x4(diagonal: SIMD4(4, 4, 4, 1)), at: 3)
        #expect(local.keyTimes == (try reference.values("setLocalTransform.keyTimes")))
        #expect(close(local.localTransform(at: 2).columnMajorElements, try reference.floats("setLocalTransform.at2")))
        local.setLocalTransform(Matrix4x4(diagonal: SIMD4(3, 3, 3, 1)))
        #expect(local.keyTimes == (try reference.values("setLocalTransform.untimed.keyTimes")))
        #expect(close(local.localTransform(at: 2).columnMajorElements, try reference.floats("setLocalTransform.untimed.at2")))

        let modified = ModelTransform()
        modified.setTranslation(SIMD3(1, 0, 0), at: 1)
        modified.translation = SIMD3(5, 0, 0)
        #expect(modified.keyTimes == (try reference.values("setUntimedAfterKey.keyTimes")))
        #expect(close(Self.floats(modified.translation(at: 1)), try reference.floats("setUntimedAfterKey.at1")))

        let reset = ModelTransform()
        reset.translation = SIMD3(1, 2, 3)
        reset.setTranslation(SIMD3(7, 0, 0), at: 4)
        reset.setIdentity()
        try Self.check(reset, "setIdentity", in: reference)
        #expect(reset.keyTimes == (try reference.values("setIdentity.keyTimes")))
    }

    @Test func globalTransformsMultiplyDownTheHierarchy() throws {
        let reference = try DataModelReference.named("transform")
        let parent = ModelObject(name: "parent")
        let parentTransform = ModelTransform()
        parentTransform.translation = SIMD3(10, 0, 0)
        parentTransform.scale = SIMD3(2, 2, 2)
        parent.transform = parentTransform
        let child = ModelObject(name: "child")
        let childTransform = ModelTransform()
        childTransform.translation = SIMD3(0, 1, 0)
        child.transform = childTransform
        parent.addChild(child)
        #expect(close(ModelTransform.globalTransform(of: child, at: 0).columnMajorElements, try reference.floats("global.child")))
        // Model I/O doesn't stop at a transform that resets.
        childTransform.resetsTransform = true
        #expect(close(ModelTransform.globalTransform(of: child, at: 0).columnMajorElements,
                      try reference.floats("global.child.resets")))
        let bare = ModelObject()
        parent.addChild(bare)
        #expect(close(ModelTransform.globalTransform(of: bare, at: 0).columnMajorElements,
                      try reference.floats("global.noTransform")))
    }

    // MARK: Animated values

    @Test func scalarsSampleAsInModelIO() throws {
        let reference = try DataModelReference.named("animated-values")
        var scalar = AnimatedValue<Float>()
        #expect([Double(scalar.timeSampleCount), scalar.minimumTime, scalar.maximumTime, scalar.isAnimated ? 1 : 0,
                 Double(scalar.interpolation.rawValue), Double(scalar.precision.rawValue), Double(scalar.value(at: 1))]
            == (try reference.values("scalar.empty")))
        scalar.set(0, at: 0)
        #expect([Double(scalar.timeSampleCount), scalar.isAnimated ? 1 : 0, Double(scalar.precision.rawValue)]
            == (try reference.values("scalar.one")))
        scalar.set(10, at: 2)
        scalar.set(4, at: 1)
        scalar.set(6, at: 1)
        #expect(scalar.times == (try reference.values("scalar.keyTimes")))
        #expect([Double(scalar.timeSampleCount), scalar.minimumTime, scalar.maximumTime, scalar.isAnimated ? 1 : 0]
            == (try reference.values("scalar.counts")))
        #expect([-1, 0, 0.5, 1, 1.5, 2, 3].map { Double(scalar.value(at: $0)) } == (try reference.values("scalar.linear")))
        scalar.interpolation = .constant
        #expect([-1, 0, 0.5, 1, 1.5, 1.999, 2, 3].map { Double(scalar.value(at: $0)) } == (try reference.values("scalar.constant")))
        #expect(Array(try reference.values("scalar.getFloatArray").dropFirst().prefix(3)) == scalar.values.map(Double.init))
        scalar.clear()
        #expect(Double(scalar.timeSampleCount) == (try reference.value("scalar.cleared")))

        var double = AnimatedValue<Double>()
        double.set(1, at: 0)
        #expect(Double(double.precision.rawValue) == (try reference.value("scalar.double.precision")))

        // Reset keeps the keys in the order given, and sampling checks the first and last before any interval.
        var reset = AnimatedValue<Float>()
        reset.reset(values: [5, 1, 3], times: [2, 0, 1])
        #expect(reset.times == (try reference.values("scalar.reset.keyTimes")))
        #expect([0, 0.5, 1, 2].map { Double(reset.value(at: $0)) } == (try reference.values("scalar.reset.at")))
    }

    @Test func vectorsQuaternionsMatricesAndArraysSampleAsInModelIO() throws {
        let reference = try DataModelReference.named("animated-values")
        var vector = AnimatedValue<SIMD3<Float>>()
        vector.set(SIMD3(0, 0, 0), at: 0)
        vector.set(SIMD3(2, 4, 8), at: 1)
        #expect(close(Self.floats(vector.value(at: 0.25)), try reference.floats("vector3.at.0.25")))
        #expect(Double(vector.precision.rawValue) == (try reference.value("vector3.precision")))

        // A quaternion slerps, along the shorter arc.
        var quaternion = AnimatedValue<Quaternion>()
        quaternion.set(Quaternion(angle: 0, around: SIMD3(0, 1, 0)), at: 0)
        quaternion.set(Quaternion(angle: 3, around: SIMD3(0, 1, 0)), at: 1)
        for time in [0.25, 0.5] {
            #expect(close(Self.floats(quaternion.value(at: time).vector), try reference.floats("quaternion.at.\(time)")))
        }
        var flipped = AnimatedValue<Quaternion>()
        flipped.set(Quaternion(vector: SIMD4(0, 0, 0, 1)), at: 0)
        flipped.set(Quaternion(vector: SIMD4(0, -0.707_106_8, 0, -0.707_106_8)), at: 1)
        #expect(close(Self.floats(flipped.value(at: 0.5).vector), try reference.floats("quaternion.flipped.at.0.5")))

        // A matrix interpolates element by element.
        var matrix = AnimatedValue<Matrix4x4>()
        matrix.set(.identity, at: 0)
        var target = Matrix4x4(rotation: Quaternion(angle: 3, around: SIMD3(0, 0, 1)))
        target[3] = SIMD4(10, 0, 0, 1)
        matrix.set(target, at: 1)
        #expect(close(matrix.value(at: 0.5).columnMajorElements, try reference.floats("matrix.at.0.5"), tolerance: 1e-4))

        var array = AnimatedArray<Float>(elementCount: 3)
        array.set([0, 1, 2], at: 0)
        array.set([10, 11, 12], at: 1)
        #expect(Double(array.elementCount) == (try reference.value("array.elementCount")))
        #expect(array.value(at: 0.5).map(Double.init) == (try reference.values("array.at.0.5")))
        // An array of the wrong length is ignored.
        var short = AnimatedArray<Float>(elementCount: 3)
        short.set([1, 2], at: 0)
        #expect(short.value(at: 0).map(Double.init) == (try reference.values("array.short.at.0")))

        var vectors = AnimatedArray<SIMD3<Float>>(elementCount: 2)
        vectors.set([SIMD3(0, 0, 0), SIMD3(1, 1, 1)], at: 0)
        vectors.set([SIMD3(2, 2, 2), SIMD3(3, 3, 3)], at: 1)
        #expect(close(vectors.value(at: 0.5).flatMap(Self.floats), try reference.floats("vector3Array.at.0.5")))

        // In an array, quaternions interpolate component by component, unlike a single one.
        var quaternions = AnimatedArray<Quaternion>(elementCount: 1)
        quaternions.set([Quaternion(angle: 0, around: SIMD3(1, 0, 0))], at: 0)
        quaternions.set([Quaternion(angle: 2, around: SIMD3(1, 0, 0))], at: 1)
        #expect(close(Self.floats(quaternions.value(at: 0.5)[0].vector), try reference.floats("quaternionArray.at.0.5")))
    }
}
