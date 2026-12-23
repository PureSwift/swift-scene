import Foundation
import Testing
import SceneUSDKit

@Suite struct USDKitTests {
    // MARK: Vocabulary types work

    @Test func tokensSplitNamespaces() {
        let token: USDToken = "xformOp:translate"
        #expect(token.namespaceComponents == ["xformOp", "translate"])
        #expect(token.strippingLeadingNamespace() == "translate")
        #expect(token.strippingNamespacePrefix("xformOp") == "translate")
        #expect(token.strippingNamespacePrefix("primvars") == nil)
        #expect(USDToken("Mesh").strippingLeadingNamespace() == "Mesh")
        #expect(USDToken.isValidIdentifier("myPrim", namespaced: false))
        #expect(USDToken.isValidIdentifier("xformOp:translate", namespaced: true))
        #expect(!USDToken.isValidIdentifier("xformOp:translate", namespaced: false))
        #expect(!USDToken.isValidIdentifier("1a", namespaced: false))
        #expect(!USDToken.isValidIdentifier("", namespaced: true))
    }

    @Test func pathsAddressPrimsPropertiesAndVariants() throws {
        let prim: USDLayer.Path = "/World/Character"
        let property = prim.appending(property: "visibility")
        let variant = prim.appending(variantSet: "costume", variant: "armor")
        #expect(property.description == "/World/Character.visibility")
        #expect(property.kind == .property)
        #expect(property.primPath == prim)
        #expect(property.parent == prim)
        #expect(prim.kind == .prim)
        #expect(prim.parent == "/World")
        #expect(USDLayer.Path("/World").parent == .absoluteRoot)
        #expect(USDLayer.Path.absoluteRoot.parent == nil)
        #expect(USDLayer.Path.absoluteRoot.kind == .absoluteRoot)
        #expect(USDLayer.Path.empty.kind == .empty)
        #expect(variant.kind == .primVariantSelection)
        #expect(variant.parent == prim)
        #expect(variant.appending(child: "Hat").strippingAllVariantSelections() == "/World/Character/Hat")
        #expect(USDLayer.Path.absoluteRoot.appending(child: "World") == "/World")
        #expect(prim.ancestors == ["/World"])
        #expect(prim.isRootPrim == false && USDLayer.Path("/World").isRootPrim)
        #expect(prim.appending(property: "xformOp:translate").isNamespacedProperty)
        #expect(!property.isNamespacedProperty)
        #expect(property.hasPrefix(prim) && prim.hasPrefix("/World") && !prim.hasPrefix("/Wor"))
        #expect(prim.commonPrefix(with: "/World/Prop") == "/World")
        #expect(prim.commonPrefix(with: "/Other") == .absoluteRoot)
        #expect(USDLayer.Path(validating: "World") != nil && USDLayer.Path(validating: "/World/../Other") == nil)
        #expect(USDLayer.Path(validating: "/has space") == nil)
        #expect(USDLayer.Path(validating: "/World/Prop")?.description == "/World/Prop")
    }

    @Test func valuesWrapAndUnwrapTypes() {
        let float = USDValue(Float(3.5))
        #expect(float.value(as: Float.self) == 3.5)
        #expect(float.value(as: Double.self) == nil)
        #expect(float.isHolding(Float.self) && !float.isHolding(String.self))
        #expect(!float.isArray && !float.isEmpty)
        #expect(USDValue().isEmpty)
        let vector = USDValue.Vec3d(1, 2, 3)
        #expect(USDValue(vector).value(as: USDValue.Vec3d.self) == vector)
        #expect(vector[2] == 3)
        let identity = USDValue.Matrix4d(diagonal: 1)
        #expect(identity.description == "[[1.0 0.0 0.0 0.0]\n [0.0 1.0 0.0 0.0]\n [0.0 0.0 1.0 0.0]\n [0.0 0.0 0.0 1.0]]")
        if #available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *) {
            let matrix = USDValue.Matrix2d(1, 2, 3, 4)
            #expect(matrix[1][0] == 3 && matrix[column: 1][0] == 2)
        }
    }

    @Test func timeCodesOrderDefaultFirst() {
        let codes: [USDStage.TimeCode] = [24, .default, USDStage.TimeCode(preTime: Double(24)), 0]
        #expect(codes.sorted() == [.default, 0, USDStage.TimeCode(preTime: Double(24)), 24])
        #expect(USDStage.TimeCode.default.value == nil)
        #expect(USDStage.TimeCode(preTime: Double(1)).isPreTime)
        #expect(USDStage.TimeCode(USDLayer.TimeCode(2)) == 2)
        #expect(USDLayer.TimeCode.default.value == 0)
    }

    @Test func valueTypesKnowArraysAndRoles() {
        typealias Type = USDPrim.Attribute.ValueType
        #expect(Type.float3.array.description == "float3[]")
        #expect(Type.float3.array.scalar == .float3)
        #expect(Type.float3.scalar == .float3)
        #expect(Type.point3f.role == "Point")
        #expect(Type.color3f.array.role == "Color")
        #expect(Type.float3.role == "")
        #expect(Type.type(named: "token") == .token)
        #expect(Type.int32.description == "int" && Type.invalid.description == "")
    }

    @Test func optionSetsComposeByArrayLiteral() {
        let layerOptions: USDLayer.OpenOptions = [.createNew]
        _ = layerOptions
        let stageOptions: USDStage.OpenOptions = [.createNew, .loadRule(.none)]
        #expect(stageOptions.createsNew && stageOptions.loadRule == USDStage.InitialLoadRule.none)
        let export: USDStage.ExportOptions = [.preferSmallMeshFiles, .preferSmallTextureFiles(quality: .medium)]
        #expect(export.prefersSmallMeshFiles && export.textureQuality == .medium)
    }

    // MARK: Errors

    @Test func missingFilesAndThePseudoRootThrow() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("USDKitTests-\(UUID())-none.usda")
        #expect(throws: USDLayerError.self) { try USDStage.open(url) }
        #expect(try USDStage(string: "#usda 1.0\ndef \"A\"\n{\n}\n").prim(at: "/A").isValid)
        #expect(throws: USDLayerError.self) { try USDLayer.open(url.path) }
        let stage = USDStage(displayName: "Memory")
        // An anonymous layer has no file to save to, so saving leaves it.
        try stage.save()
        #expect(throws: USDLayerError.self) { try stage.pseudoRoot.references.clear() }
        #expect(throws: USDLayerError.self) { try stage.pseudoRoot.variantSets.add("look") }
    }

    @Test func authoringMakesValidHandles() {
        let stage = USDStage(displayName: "Memory")
        let prim = stage.definePrim(at: "/World/Box", type: "Mesh")
        #expect(prim.isValid && prim.path == "/World/Box" && prim.primPath == prim.path && prim.typeName == "Mesh")
        #expect(stage.prim(at: "/World").isValid && stage.prim(at: "/World").typeName == "")
        #expect(stage.pseudoRoot.path == .absoluteRoot)
        #expect(stage.descendants.map(\.path) == ["/World", "/World/Box"] && stage.allDescendants.count == 2)
        #expect(stage.defaultPrim == nil && !stage.hasDefaultPrim)
        #expect(prim.children.isEmpty && prim.authoredAttributes.isEmpty && prim.authoredProperties.isEmpty)
        // Its schema defines its attributes, with their fallbacks.
        #expect(prim.attributes.count == 24 && prim.properties.count == 25 && prim.attribute(named: "doubleSided").isValid)
        #expect(prim.descendants(where: [.isModel, !.isActive]).isEmpty)
        let attribute = prim.makeAttribute(named: "size", as: .float3)
        #expect(attribute.isValid && attribute.name == "size" && attribute.path == "/World/Box.size")
        #expect(attribute.typeName == .float3 && attribute.value(at: .default) as USDValue.Vec3f? == nil)
        #expect(!attribute.setValue(Float(1), at: .default))
        #expect(attribute.setValue(USDValue.Vec3f(1, 2, 3), at: .default) && attribute.setValue(USDValue.Vec3f(4, 5, 6), at: 10))
        #expect(prim["size", as: USDValue.Vec3f.self] == USDValue.Vec3f(1, 2, 3))
        #expect(attribute.value(at: 10) as USDValue.Vec3f? == USDValue.Vec3f(4, 5, 6) && attribute.timeSamples == [10])
        #expect(!prim.relationship(named: "look").isValid && prim.relationship(named: "look").targets.isEmpty)
        let look = prim.makeRelationship(named: "look")
        look.targets = ["/World"]
        #expect(look.isValid && look.targets == ["/World"])
        #expect(prim.attribute(named: "size").prim.path == prim.path)
        #expect(prim.transformOperations.isEmpty && prim.transform(at: .default) == nil)
        #expect(stage.removePrim(at: "/World/Box") && !prim.isValid)
        #expect(USDLayer.find(identifier: "x") == nil)
    }
}


#if canImport(Spatial)
import Spatial
import simd

/// Matrices convert to simd and Spatial types as Apple's USDKit converts them: each row becomes a column.
@Suite struct MatrixConversionTests {
    @Test func threeByThreeRowsAreSimdColumns() {
        let matrix = USDValue.Matrix3d(1, 2, 3, 4, 5, 6, 7, 8, 9)
        #expect(matrix.matrix.columns.0 == SIMD3(1, 2, 3) && matrix.matrix.columns.2 == SIMD3(7, 8, 9))
        #expect(USDValue.Matrix3d(matrix.matrix) == matrix)
        let float = USDValue.Matrix3f(1, 2, 3, 4, 5, 6, 7, 8, 9)
        #expect(float.matrix.columns.1 == SIMD3(4, 5, 6) && USDValue.Matrix3f(float.matrix) == float)
    }

    @Test func fourByFourRowsAreTransformColumns() {
        let matrix = USDValue.Matrix4d(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)
        #expect(matrix.projectiveTransform.matrix.columns.3 == SIMD4(13, 14, 15, 16))
        #expect(USDValue.Matrix4d(matrix.projectiveTransform) == matrix)
        if #available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
            let float = USDValue.Matrix4f(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)
            #expect(float.projectiveTransform.matrix.columns.0 == SIMD4(1, 2, 3, 4))
            #expect(USDValue.Matrix4f(float.projectiveTransform) == float)
            #expect(USDValue.Matrix4d(float.projectiveTransform) == matrix)
        }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        #expect(USDValue.Vec3h(1, 2, 3).simd == SIMD3<Float16>(1, 2, 3))
        #endif
    }
}
#endif
