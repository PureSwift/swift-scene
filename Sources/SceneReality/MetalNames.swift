// Where there's no Metal, its names for what RealityKit's types are described with.
#if !canImport(Metal)
/// Metal's vertex formats that a `LowLevelMesh` reads.
public enum MTLVertexFormat: Int, Hashable, Sendable {
    case invalid
    case uchar2, uchar3, uchar4, char2, char3, char4
    case uchar2Normalized, uchar3Normalized, uchar4Normalized, char2Normalized, char3Normalized, char4Normalized
    case ushort2, ushort3, ushort4, short2, short3, short4
    case ushort2Normalized, ushort3Normalized, ushort4Normalized, short2Normalized, short3Normalized, short4Normalized
    case half2, half3, half4
    case float, float2, float3, float4
}

/// The formats of what a compute function or a `GaussianSplatResource` reads: the same, here, as vertices'.
public typealias MTLAttributeFormat = MTLVertexFormat

public enum MTLIndexType: UInt, Hashable, Sendable {
    case uint16, uint32
}

public enum MTLPrimitiveType: UInt, Hashable, Sendable {
    case point, line, lineStrip, triangle, triangleStrip
}

public enum MTLVertexStepFunction: UInt, Hashable, Sendable {
    case constant, perVertex, perInstance
}

/// Those of Metal's pixel formats textures are read from here, by Metal's numbers.
public enum MTLPixelFormat: UInt, Hashable, Sendable {
    case invalid = 0
    case r8Unorm = 10
    case r16Float = 25
    case rg8Unorm = 30
    case r32Float = 55
    case rg16Float = 65
    case rgba8Unorm = 70
    case rgba8Unorm_srgb = 71
    case bgra8Unorm = 80
    case bgra8Unorm_srgb = 81
    case rg32Float = 105
    case rgba16Float = 115
    case rgba32Float = 125
}

public enum MTLTextureType: UInt, Hashable, Sendable {
    case type1D, type1DArray, type2D, type2DArray, type2DMultisample, typeCube, typeCubeArray, type3D
}
#endif
