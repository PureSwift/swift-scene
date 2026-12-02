import Testing
import SceneCore

@Suite struct ShaderModifierTests {

    @Test func snippetWithoutPragmasIsAllBody() {
        let source = ShaderModifierSource(parsing: "_output.color.rgb = vec3(1.0) - _output.color.rgb;")
        #expect(source.arguments.isEmpty)
        #expect(source.declarations.isEmpty)
        #expect(source.body == "_output.color.rgb = vec3(1.0) - _output.color.rgb;")
        #expect(!source.isTransparent && !source.isOpaque)
    }

    @Test func sectionsSplitAsSceneKitSnippetsDo() {
        let source = ShaderModifierSource(parsing: """
        #pragma arguments
        float amount; vec4 tint;
        uniform float already;
        // a comment
        #pragma transparent
        float half(float x) { return x * 0.5; }
        #pragma body
        _surface.diffuse = mix(_surface.diffuse, tint, half(amount));
        """)
        #expect(source.arguments == ["uniform float amount;", "uniform vec4 tint;", "uniform float already;"])
        #expect(source.declarations == "float half(float x) { return x * 0.5; }")
        #expect(source.body == "_surface.diffuse = mix(_surface.diffuse, tint, half(amount));")
        #expect(source.isTransparent)
        #expect(!source.isOpaque)
    }

    @Test func codeBeforeBodyIsDeclarations() {
        let source = ShaderModifierSource(parsing: """
        const float scale = 2.0;
        #pragma opaque
        #pragma body
        _geometry.position.xyz *= scale;
        """)
        #expect(source.declarations == "const float scale = 2.0;")
        #expect(source.body == "_geometry.position.xyz *= scale;")
        #expect(source.isOpaque)
    }

    @Test func transparentPragmaMakesAMaterialTranslucent() {
        var material = MaterialDescriptor.lambert(diffuse: SIMD4(1, 1, 1, 1))
        #expect(!material.isTranslucent)
        material.shaderModifiers[.fragment] = "_output.color.a = 0.5;"
        #expect(!material.isTranslucent)
        material.shaderModifiers[.fragment] = "#pragma transparent\n#pragma body\n_output.color.a = 0.5;"
        #expect(material.isTranslucent)
    }
}
