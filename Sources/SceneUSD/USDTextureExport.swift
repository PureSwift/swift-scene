import SceneCore
import SceneFormats

/// Validated texture inputs. PNG bytes keep their original top-to-bottom row order;
/// the mesh exporter changes UV V to USD's bottom-origin convention.
struct USDTextureExport {
    let uvScale: SIMD2<Float>
    let uvTranslation: SIMD2<Float>
    let image: ImageBuffer
    let wrapS: String
    let wrapT: String

    init(_ property: MaterialProperty, allowsTransform: Bool = false) throws(SceneFormatError) {
        guard case .texture(let source) = property.contents else {
            throw .unsupported("USDZ texture source required")
        }
        guard property.mappingChannel == 0, property.intensity == 1 else {
            throw .unsupported("USDZ textures require UV0 and unit intensity")
        }
        let transform = property.contentsTransform
        var expected = Matrix4x4.identity
        expected[0,0] = transform[0,0]; expected[1,1] = transform[1,1]
        expected[0,3] = transform[0,3]; expected[1,3] = transform[1,3]
        guard transform.columnMajorElements.allSatisfy(\.isFinite), transform == expected,
              allowsTransform || transform == .identity else { throw .unsupported("USD texture transform requires diffuse-only 2D scale and offset") }
        uvScale = SIMD2(transform[0,0], transform[1,1])
        uvTranslation = SIMD2(transform[0,3], 1 - transform[1,1] - transform[1,3])
        guard uvTranslation.x.isFinite, uvTranslation.y.isFinite else { throw USDRead.invalid("USD UV transform overflow") }
        let sampler = property.sampler
        guard sampler.minificationFilter == .linear, sampler.magnificationFilter == .linear,
              sampler.maxAnisotropy == 1 else {
            throw .unsupported("USDZ texture filtering requires linear filters and unit anisotropy")
        }
        // USD Preview Surface leaves mip filtering to the consuming renderer.
        guard sampler.mipFilter == .none || sampler.mipFilter == .linear else {
            throw .unsupported("USDZ nearest-mip texture filtering")
        }
        guard let image = TextureImageLoader.load(source) else {
            throw .unsupported("Cannot resolve USDZ texture")
        }
        self.image = image
        wrapS = Self.wrap(sampler.wrapS)
        wrapT = Self.wrap(sampler.wrapT)
    }

    private static func wrap(_ mode: TextureWrapMode) -> String {
        switch mode {
        case .clamp: "clamp"
        case .repeat: "repeat"
        case .mirror: "mirror"
        case .clampToBorder: "black"
        }
    }
}
