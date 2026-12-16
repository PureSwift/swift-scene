/// Where a shader modifier's code runs, as SceneKit's `SCNShaderModifierEntryPoint`.
///
/// Snippets are GLSL (3.30 core / ES 3.00) and see the variables SceneKit gives the same entry point:
/// - `geometry`: `_geometry.position` (vec4), `.normal` (vec3), `.tangent` (vec4), `.color` (vec4) and
///   `.texcoords[0]`/`[1]` (vec2), in model space, before the model transform.
/// - `surface`: `_surface.diffuse`, `.ambient`, `.specular`, `.emission` (vec4, linear), `.normal` (world space, after
///   normal mapping), `.position` and `.view` (world space), `.shininess`, `.metalness`, `.roughness`,
///   `.ambientOcclusion` and `.diffuseTexcoord`, before lighting.
/// - `lightingModel`: runs once per non-ambient light in place of the built-in diffuse and specular terms, adding to
///   `_lightingContribution.diffuse` and `.specular` (vec3) from `_light.direction` (toward the light) and
///   `_light.intensity` (radiance after attenuation), with `_surface` available.
/// - `fragment`: `_output.color` (vec4, linear, before sRGB encoding), last.
public enum ShaderModifierEntryPoint: String, Hashable, Sendable, CaseIterable {
    case geometry
    case surface
    case lightingModel
    case fragment
}

/// A value for a uniform that a shader modifier declares under `#pragma arguments`.
public enum ShaderUniformValue: Hashable, Sendable {
    case int(Int32)
    case float(Float)
    case vector2(SIMD2<Float>)
    case vector3(SIMD3<Float>)
    case vector4(SIMD4<Float>)
    case matrix4(Matrix4x4)

    public func hash(into hasher: inout Hasher) {
        switch self {
        case .int(let value): hasher.combine(value)
        case .float(let value): hasher.combine(value)
        case .vector2(let value): hasher.combine(value)
        case .vector3(let value): hasher.combine(value)
        case .vector4(let value): hasher.combine(value)
        case .matrix4(let value): hasher.combine(value)
        }
    }
}

/// A shader modifier split into the sections SceneKit's snippets have.
///
/// Lines after `#pragma arguments` declare uniforms (`float amount;`), code before `#pragma body` is placed at global
/// scope, and the rest is the body run at the entry point. A snippet with no `#pragma body` is all body.
/// `#pragma transparent` makes the material blend; `#pragma opaque` makes it ignore alpha.
public struct ShaderModifierSource: Hashable, Sendable {

    /// Uniform declarations, one per line, each starting with `uniform`.
    public var arguments: [String]

    /// Functions and constants placed at global scope.
    public var declarations: String

    /// The code run at the entry point.
    public var body: String

    public var isTransparent: Bool

    public var isOpaque: Bool

    public init(parsing source: String) {
        enum Section { case declarations, arguments, body }
        var arguments: [String] = []
        var declarations: [Substring] = []
        var body: [Substring] = []
        var section = Section.declarations
        var sawBody = false
        var isTransparent = false, isOpaque = false
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingWhitespace()
            if trimmed.hasPrefix("#pragma") {
                let words = trimmed.split(separator: " ", omittingEmptySubsequences: true)
                let directive = words.count > 1 ? String(words[1]) : ""
                if directive == "arguments" { section = .arguments; continue }
                if directive == "body" { section = .body; sawBody = true; continue }
                // Any other pragma ends an arguments list; what follows it, up to the body, is declarations.
                if section == .arguments { section = .declarations }
                switch directive {
                case "declaration", "declarations": section = .declarations; continue
                case "transparent": isTransparent = true; continue
                case "opaque": isOpaque = true; continue
                default: break // GLSL's own pragmas pass through.
                }
            }
            switch section {
            case .arguments:
                // A line may hold several declarations; each becomes a uniform.
                for declaration in trimmed.split(separator: ";") {
                    let text = declaration.trimmingWhitespace()
                    guard !text.isEmpty, !text.hasPrefix("//") else { continue }
                    arguments.append(text.hasPrefix("uniform ") ? "\(text);" : "uniform \(text);")
                }
            case .declarations: declarations.append(line)
            case .body: body.append(line)
            }
        }
        if !sawBody {
            // No sections: the whole snippet, less any arguments, is the body.
            body = declarations
            declarations = []
        }
        self.arguments = arguments
        self.declarations = declarations.joined(separator: "\n")
        self.body = body.joined(separator: "\n")
        self.isTransparent = isTransparent
        self.isOpaque = isOpaque
    }
}

private extension StringProtocol {
    func trimmingWhitespace() -> String {
        let characters = Array(self)
        guard let first = characters.firstIndex(where: { !$0.isWhitespace }),
              let last = characters.lastIndex(where: { !$0.isWhitespace }) else { return "" }
        return String(characters[first...last])
    }
}
