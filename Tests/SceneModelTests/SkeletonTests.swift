import Foundation
import SceneCore
import SceneModel
import SceneUSD
import Testing

/// Matrix arrays, skeletons, packed joint animation, bind components and transform stacks, and USD skeletons,
/// against Model I/O's for the same calls and files.
@Suite struct SkeletonTests {

    static let reference = Result { try DataModelReference.named("skeletons") }

    static func matrices(_ array: Matrix4x4Array) -> [Float] { array.float4x4Array.flatMap(\.columnMajorElements) }

    static func expect(_ array: Matrix4x4Array, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let reference = try reference.get()
        #expect([Double(array.elementCount), Double(array.precision.rawValue)] == (try reference.values(label + ".count")),
                "\(label)", sourceLocation: sourceLocation)
        #expect(close(matrices(array), try reference.floats(label)), "\(label)", sourceLocation: sourceLocation)
    }

    // MARK: Data

    @Test func matrixArraysKeepTheirCountAndPrecision() throws {
        var array = Matrix4x4Array(elementCount: 2)
        try Self.expect(array, "matrixArray.new")
        var a = Matrix4x4.identity
        a[3] = SIMD4(1, 2, 3, 1)
        let b = Matrix4x4(diagonal: SIMD4(2, 3, 4, 1))
        array.float4x4Array = [a, b]
        try Self.expect(array, "matrixArray.float")
        array.float4x4Array = [a]
        try Self.expect(array, "matrixArray.short")
        let identity: [Double] = Matrix4x4.identity.columnMajorElements.map(Double.init)
        var shifted = identity
        shifted[12...14] = [0.1, 0.2, 0.3]
        array.double4x4Array = [shifted, identity]
        try Self.expect(array, "matrixArray.double")
        #expect(array.double4x4Array.flatMap { $0 } == (try Self.reference.get().values("matrixArray.double.read")))
        array.clear()
        try Self.expect(array, "matrixArray.cleared")
    }

    @Test func newSkeletonsAnimationsAndBindsMatchModelIO() throws {
        let reference = try Self.reference.get()
        let skeleton = ModelSkeleton(name: "skeleton", jointPaths: ["a", "a/b", "a/b/c"])
        #expect([skeleton.name, skeleton.path] == (try reference.text("skeleton.new.name")))
        #expect(skeleton.jointPaths == (try reference.text("skeleton.new.jointPaths")))
        #expect(Double(skeleton.components.count) == (try reference.value("skeleton.new.components")))
        try Self.expect(skeleton.jointBindTransforms, "skeleton.new.bind")
        try Self.expect(skeleton.jointRestTransforms, "skeleton.new.rest")

        let animation = ModelPackedJointAnimation(name: "walk", jointPaths: ["a", "a/b"])
        #expect([animation.name, animation.path] == (try reference.text("packed.new.name")))
        #expect(animation.jointPaths == (try reference.text("packed.new.jointPaths")))
        for (name, state) in [("translations", (animation.translations.timeSampleCount, animation.translations.precision, animation.translations.interpolation)),
                              ("rotations", (animation.rotations.timeSampleCount, animation.rotations.precision, animation.rotations.interpolation)),
                              ("scales", (animation.scales.timeSampleCount, animation.scales.precision, animation.scales.interpolation))] {
            #expect([Double(state.0), Double(state.1.rawValue), Double(state.2.rawValue)] == (try reference.values("packed.new.\(name)")), "\(name)")
        }
        #expect(animation.translations.value(at: 0).flatMap(TransformTests.floats) == (try reference.floats("packed.new.translations.at.0")))
        #expect(animation.rotations.value(at: 0).flatMap { TransformTests.floats($0.vector) } == (try reference.floats("packed.new.rotations.at.0")))
        #expect([animation.translations.elementCount, animation.rotations.elementCount, animation.scales.elementCount].map(Double.init)
                == (try reference.values("packed.new.elementCounts")))

        let bind = ModelAnimationBindComponent()
        #expect([bind.skeleton?.name ?? "nil", (bind.jointAnimation as? ModelObject)?.name ?? "nil",
                 bind.jointPaths?.joined(separator: ",") ?? "nil"] == (try reference.text("bind.new")))
        #expect(bind.geometryBindTransform.columnMajorElements == (try reference.floats("bind.new.geometryBindTransform")))
        bind.skeleton = skeleton
        #expect((bind.jointPaths?.joined(separator: ",") ?? "nil") == (try reference.string("bind.skeleton.jointPaths")))
    }

    // MARK: Transform stacks

    /// The stack's count, times and operations, and its matrix at several times.
    static func expect(_ stack: ModelTransformStack, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let reference = try reference.get()
        #expect([Double(stack.count), stack.minimumTime, stack.maximumTime, stack.resetsTransform ? 1 : 0]
                == (try reference.values(label + ".stack")), "\(label)", sourceLocation: sourceLocation)
        #expect(stack.keyTimes == (try reference.values(label + ".keyTimes")), "\(label)", sourceLocation: sourceLocation)
        for (index, operation) in stack.operations.enumerated() {
            let name = "\(label).op.\(index)"
            #expect([className(operation), operation.name] == (try reference.text(name + ".op")), "\(name)", sourceLocation: sourceLocation)
            #expect(operation.isInverse == (try reference.flag(name + ".inverse")), "\(name)", sourceLocation: sourceLocation)
            #expect(operation.values.times == (try reference.values(name + ".keyTimes")), "\(name)", sourceLocation: sourceLocation)
            #expect(close(value(operation), try reference.floats(name + ".value")), "\(name)", sourceLocation: sourceLocation)
            for time in [0, 1, 2] {
                #expect(close(operation.matrix(at: Double(time)).columnMajorElements, try reference.floats("\(name).matrix.\(time).0")),
                        "\(name) at \(time)", sourceLocation: sourceLocation)
            }
        }
        for time in [0, 1.0 / 24, 1.0 / 16, 2.0 / 24] {
            #expect(close(stack.localTransform(at: time).columnMajorElements, try reference.floats("\(label).local.\(time)")),
                    "\(label) at \(time)", sourceLocation: sourceLocation)
        }
        #expect(close(stack.matrix.columnMajorElements, try reference.floats(label + ".matrix")), "\(label)", sourceLocation: sourceLocation)
    }

    static func className(_ operation: ModelTransformOp) -> String {
        switch operation.kind {
        case .translate: "MDLTransformTranslateOp"
        case .scale: "MDLTransformScaleOp"
        case .matrix: "MDLTransformMatrixOp"
        case .orient: "MDLTransformOrientOp"
        case .rotateX: "MDLTransformRotateXOp"
        case .rotateY: "MDLTransformRotateYOp"
        case .rotateZ: "MDLTransformRotateZOp"
        case .rotate: "MDLTransformRotateOp"
        }
    }

    /// The operation's value at time 0, as the oracle records it; nothing for an operation without keys.
    static func value(_ operation: ModelTransformOp) -> [Float] {
        switch operation.values {
        case .vector(let v): v.times.isEmpty ? [] : TransformTests.floats(v.value(at: 0))
        case .scalar(let v): [v.value(at: 0)]
        case .quaternion(let v): TransformTests.floats(v.value(at: 0).vector)
        case .matrix(let v): v.value(at: 0).columnMajorElements
        }
    }

    static func builtStack() -> ModelTransformStack {
        let stack = ModelTransformStack()
        let translate = stack.addTranslateOp(named: "move")
        translate.set(SIMD3<Float>(1, 2, 3), at: 0)
        translate.set(SIMD3<Float>(3, 2, 1), at: 2)
        stack.addRotateXOp(named: "tilt").set(Float(30), at: 1)
        stack.addRotateYOp(named: "turn").set(Float(45), at: 0)
        stack.addRotateZOp(named: "roll", inverse: true).set(Float(60), at: 0)
        stack.addRotateOp(named: "spin", order: .xyz).set(SIMD3<Float>(10, 20, 30), at: 0)
        stack.addScaleOp(named: "grow", inverse: true).set(SIMD3<Float>(2, 4, 8), at: 0)
        stack.addOrientOp(named: "aim").set(Quaternion(angle: 1, around: SIMD3<Float>(1, 1, 0).normalized), at: 0)
        var shift = Matrix4x4.identity
        shift[3] = SIMD4(0, 0, 5, 1)
        stack.addMatrixOp(named: "shift").set(shift, at: 0)
        return stack
    }

    @Test func builtStacksMatchModelIO() throws {
        let reference = try Self.reference.get()
        try Self.expect(ModelTransformStack(), "stack.empty")
        let stack = Self.builtStack()
        try Self.expect(stack, "stack.built")
        let kinds = ["move", "tilt", "spin", "aim", "shift"].map { name -> String in
            switch stack.animatedValue(named: name) {
            case .vector?: "MDLAnimatedVector3"
            case .scalar?: "MDLAnimatedScalar"
            case .quaternion?: "MDLAnimatedQuaternion"
            case .matrix?: "MDLAnimatedMatrix4x4"
            case nil: "nil"
            }
        }
        #expect(kinds == (try reference.text("stack.built.animatedValue.classes")))

        let parent = ModelObject(name: "parent")
        let parentStack = ModelTransformStack()
        parentStack.addTranslateOp(named: "t").set(SIMD3<Float>(0, 10, 0), at: 0)
        parent.transform = parentStack
        let child = ModelObject(name: "child")
        child.transform = stack
        parent.addChild(child)
        #expect(close(ModelTransform.globalTransform(of: child, at: 0).columnMajorElements, try reference.floats("stack.global.0")))
    }

    @Test(arguments: TransformRotationOrder.allCases)
    func rotationOrdersMatchModelIO(_ order: TransformRotationOrder) throws {
        let reference = try Self.reference.get()
        #expect(Double(order.rawValue) == (try reference.value("order.\(order.axes).raw")))
        let stack = ModelTransformStack()
        stack.addRotateOp(named: "r", order: order).set(SIMD3<Float>(30, 50, 70), at: 0)
        #expect(close(stack.localTransform(at: 0).columnMajorElements, try reference.floats("order.\(order.axes)")), "\(order.axes)")
    }

    @Test func settingTheLocalTransformLeavesOneMatrix() throws {
        let stack = ModelTransformStack()
        stack.addTranslateOp(named: "t").set(SIMD3<Float>(1, 0, 0), at: 1)
        var replacement = Matrix4x4(diagonal: SIMD4(2, 2, 2, 1))
        replacement[3] = SIMD4(4, 5, 6, 1)
        stack.setLocalTransform(replacement)
        try Self.expect(stack, "stack.setLocalTransform")
    }

    // MARK: USD

    @Test(arguments: ["skinned.usda", "hierarchy.usda"])
    func usdSkeletonsAndStacksMatchModelIO(_ file: String) throws {
        let reference = try Self.reference.get()
        let asset = try ModelAsset(url: try AssetImportTests.fixture(file))
        #expect([asset.startTime, asset.endTime, asset.frameInterval, Double(asset.count)] == (try reference.values("\(file).asset")))
        let objects = asset.childObjects(of: ModelObject.self)
        #expect(objects.map { "\($0.path) \(AssetImportTests.className($0))" } == (try reference.text("\(file).objects")))
        for object in objects {
            let label = "\(file).\(object.path)"
            #expect(object.components.map(Self.className) == (try reference.text(label + ".components")), "\(label)")
            if let stack = object.transform as? ModelTransformStack { try Self.expect(stack, label) }
            if let skeleton = object as? ModelSkeleton {
                #expect(skeleton.jointPaths == (try reference.text(label + ".jointPaths")))
                try Self.expect(skeleton.jointBindTransforms, label + ".bind")
                try Self.expect(skeleton.jointRestTransforms, label + ".rest")
            }
            if let bind = object.animationBind {
                #expect([bind.skeleton?.path ?? "nil", (bind.jointAnimation as? ModelObject)?.path ?? "nil",
                         bind.jointPaths?.joined(separator: ",") ?? "nil"] == (try reference.text(label + ".bindComponent")), "\(label)")
                #expect(bind.geometryBindTransform.columnMajorElements == (try reference.floats(label + ".bindComponent.geometryBindTransform")),
                        "\(label)")
            }
            if let mesh = object as? ModelMesh {
                #expect(Double(mesh.vertexCount) == (try reference.value(label + ".vertexCount")), "\(label)")
                #expect(mesh.vertexDescriptor.attributes.map(\.name).filter { !$0.isEmpty }
                        == (try reference.text(label + ".attributes")).filter { !$0.isEmpty }, "\(label)")
                for attribute in mesh.vertexDescriptor.attributes where attribute.format.isValid {
                    let name = "\(label).attribute.\(attribute.name)"
                    #expect(VertexDataTests.describe(attribute) == (try reference.values(name)), "\(name)")
                    let data = try #require(mesh.vertexAttributeData(named: attribute.name))
                    #expect(Double(data.stride) == (try reference.value(name + ".stride")), "\(name)")
                    #expect(Array(data.buffer.bytes.prefix(data.stride * mesh.vertexCount)).map(Double.init)
                            == (try reference.values(name + ".bytes")), "\(name)")
                }
            }
        }
        let animations = asset.animations.objects
        #expect(animations.map { "\($0.path) \(AssetImportTests.className($0))" } == (try reference.text("\(file).animations")))
        for case let animation as ModelPackedJointAnimation in animations {
            let label = "\(file).animation.\(animation.path)"
            #expect(animation.name == (try reference.string(label + ".name")))
            #expect((animation.parent != nil) == (try reference.flag(label + ".hasParent")))
            #expect(Double(animation.components.count) == (try reference.value(label + ".components")))
            #expect(animation.jointPaths == (try reference.text(label + ".jointPaths")))
            for (name, state) in [("translations", (animation.translations.precision, animation.translations.interpolation, animation.translations.times)),
                                  ("rotations", (animation.rotations.precision, animation.rotations.interpolation, animation.rotations.times)),
                                  ("scales", (animation.scales.precision, animation.scales.interpolation, animation.scales.times))] {
                let expected = try reference.values("\(label).\(name)")
                #expect([Double(state.0.rawValue), Double(state.1.rawValue)] == Array(expected.prefix(2)), "\(label).\(name)")
                #expect(close(state.2.map(Float.init), expected.dropFirst(2).map(Float.init)), "\(label).\(name)")
            }
            for time in [0, 1.0 / 48, 1.0 / 24, 1.0 / 16, 2.0 / 24, 1] {
                #expect(close(animation.translations.value(at: time).flatMap(TransformTests.floats), try reference.floats("\(label).translations.at.\(time)")),
                        "\(label) translations at \(time)")
                #expect(close(animation.rotations.value(at: time).flatMap { TransformTests.floats($0.vector) },
                              try reference.floats("\(label).rotations.at.\(time)")), "\(label) rotations at \(time)")
                #expect(close(animation.scales.value(at: time).flatMap(TransformTests.floats), try reference.floats("\(label).scales.at.\(time)")),
                        "\(label) scales at \(time)")
            }
        }
    }

    static func className(_ component: any ModelComponent) -> String {
        switch component {
        case is ModelTransformStack: "MDLTransformStack"
        case is ModelTransform: "MDLTransform"
        case is ModelAnimationBindComponent: "MDLAnimationBindComponent"
        default: String(describing: type(of: component))
        }
    }

    @Test func skinnedAssetsExportAsModelIOExportsThem() throws {
        let asset = try ModelAsset(url: try AssetImportTests.fixture("skinned.usda"))
        let ours = try #require(try asset.exportedFiles(named: "skinned", fileExtension: "usda").first).bytes
        let theirs = try USDStage(usda: Array((try Self.reference.get().text("export.skinned.usda").joined(separator: "\n") + "\n").utf8))
        USDExportTests.expectSame(try USDStage(bytes: ours), theirs, "skinned.usda")
    }

    // MARK: Omission

    /// Rotations read as radians, as this did before Model I/O's degrees were recorded, don't match.
    @Test func radiansDontMatchModelIO() throws {
        let stack = ModelTransformStack()
        stack.addRotateOp(named: "r", order: .xyz).set(SIMD3<Float>(30, 50, 70) * (.pi / 180), at: 0)
        #expect(!close(stack.localTransform(at: 0).columnMajorElements, try Self.reference.get().floats("order.XYZ")))
    }
}
