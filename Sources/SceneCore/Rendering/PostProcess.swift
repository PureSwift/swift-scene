/// A pass a backend runs over a finished frame, before it's shown or read back: a GLSL function that gives each
/// pixel's colour from the frame's colour and depth.
///
/// The source defines `vec4 postProcess(vec2 uv)`, with `uv` from 0 at the bottom left to 1 at the top right, and may
/// declare uniforms under `#pragma arguments` and helpers before `#pragma body`, as a shader modifier does; without
/// pragmas it is all function. It can read:
/// - `u_sourceColor`: the frame's colour, as it was written (sRGB in a linear frame).
/// - `u_sourceDepth`: the frame's depth, 0 at the near plane to 1 at the far one, in `.r`.
/// - `u_projection` and `u_inverseProjection`: the frame's projection and its inverse, to find view-space depths.
/// - `u_time`: the frame's time, in seconds.
/// - `u_resolution`: the frame's size, in pixels.
public struct PostProcessPass: Hashable, Sendable {

    /// The GLSL that defines `postProcess`.
    public var source: String

    /// Values for the uniforms it declares under `#pragma arguments`, by name.
    public var uniforms: [String: ShaderUniformValue]

    public init(source: String, uniforms: [String: ShaderUniformValue] = [:]) {
        self.source = source
        self.uniforms = uniforms
    }
}
