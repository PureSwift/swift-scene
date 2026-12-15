// QD3DShader.h: shaders, texture shaders and textures.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - Shaders

/// QuickDraw 3D's boundaries, wrap and clamp: Quesa's mirrored repeat is refused.
private func boundary(_ boundary: TQ3ShaderUVBoundary) throws(Q3Error) -> Q3ShaderUVBoundary {
    let value: Q3ShaderUVBoundary = try enumValue(boundary.rawValue)
    guard value != .mirrorRepeat else { throw .parameterOutOfRange }
    return value
}

@c @implementation
public func Q3Shader_GetType(_ shader: TQ3ShaderObject) -> TQ3ObjectType {
    subtype(of: shader, below: .shader)
}

@c @implementation
public func Q3Shader_Submit(_ shader: TQ3ShaderObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3Object_Submit(shader, view)
}

@c @implementation
public func Q3Shader_SetUVTransform(_ shader: TQ3ShaderObject, _ uvTransform: UnsafePointer<TQ3Matrix3x3>) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(shader, as: Q3Shader.self).uvTransform = uvTransform.pointee.q3 }
}

@c @implementation
public func Q3Shader_GetUVTransform(_ shader: TQ3ShaderObject, _ uvTransform: UnsafeMutablePointer<TQ3Matrix3x3>) -> TQ3Status {
    attempt { () throws(Q3Error) in uvTransform.pointee = TQ3Matrix3x3(try object(shader, as: Q3Shader.self).uvTransform) }
}

@c @implementation
public func Q3Shader_SetUBoundary(_ shader: TQ3ShaderObject, _ uBoundary: TQ3ShaderUVBoundary) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(shader, as: Q3Shader.self).uBoundary = try boundary(uBoundary) }
}

@c @implementation
public func Q3Shader_SetVBoundary(_ shader: TQ3ShaderObject, _ vBoundary: TQ3ShaderUVBoundary) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(shader, as: Q3Shader.self).vBoundary = try boundary(vBoundary) }
}

@c @implementation
public func Q3Shader_GetUBoundary(_ shader: TQ3ShaderObject, _ uBoundary: UnsafeMutablePointer<TQ3ShaderUVBoundary>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        uBoundary.pointee = TQ3ShaderUVBoundary(rawValue: try object(shader, as: Q3Shader.self).uBoundary.rawValue)
    }
}

@c @implementation
public func Q3Shader_GetVBoundary(_ shader: TQ3ShaderObject, _ vBoundary: UnsafeMutablePointer<TQ3ShaderUVBoundary>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        vBoundary.pointee = TQ3ShaderUVBoundary(rawValue: try object(shader, as: Q3Shader.self).vBoundary.rawValue)
    }
}

// MARK: - Illumination shaders

@c @implementation
public func Q3IlluminationShader_GetType(_ shader: TQ3ShaderObject) -> TQ3ObjectType {
    subtype(of: shader, below: .illuminationShader)
}

@c @implementation
public func Q3PhongIllumination_New() -> TQ3ShaderObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3IlluminationShader(.phong))
}

@c @implementation
public func Q3LambertIllumination_New() -> TQ3ShaderObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3IlluminationShader(.lambert))
}

@c @implementation
public func Q3NULLIllumination_New() -> TQ3ShaderObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3IlluminationShader(.null))
}

// MARK: - Surface shaders

@c @implementation
public func Q3SurfaceShader_GetType(_ shader: TQ3SurfaceShaderObject) -> TQ3ObjectType {
    subtype(of: shader, below: .surfaceShader)
}

/// The texture a texture shader takes. The engine's texture shader always has one, so NULL is refused.
private func texture(_ handle: TQ3TextureObject?) throws(Q3Error) -> Q3Texture {
    guard let handle else { throw .nullParameter }
    return try object(handle, as: Q3Texture.self)
}

@c @implementation
public func Q3TextureShader_New(_ texture: TQ3TextureObject?) -> TQ3ShaderObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3ShaderObject? in
        handle(Q3TextureShader(texture: try SceneQuickDraw3DABI.texture(texture)))
    }
}

/// Writes the shader's texture with a reference the caller disposes of.
@c @implementation
public func Q3TextureShader_GetTexture(_ shader: TQ3ShaderObject, _ texture: UnsafeMutablePointer<TQ3TextureObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in texture.pointee = reference(try object(shader, as: Q3TextureShader.self).texture) }
}

@c @implementation
public func Q3TextureShader_SetTexture(_ shader: TQ3ShaderObject, _ texture: TQ3TextureObject?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try object(shader, as: Q3TextureShader.self).texture = try SceneQuickDraw3DABI.texture(texture)
    }
}

// MARK: - Textures

@c @implementation
public func Q3Texture_GetType(_ texture: TQ3TextureObject) -> TQ3ObjectType {
    subtype(of: texture, below: .texture)
}

/// The size of the texture's largest image.
private func size(of texture: TQ3TextureObject) throws(Q3Error) -> (width: Int, height: Int) {
    switch try object(texture, as: Q3Texture.self) {
    case let mipmap as Q3MipmapTexture: (mipmap.mipmaps.first?.width ?? 0, mipmap.mipmaps.first?.height ?? 0)
    case let pixmap as Q3PixmapTexture: (pixmap.pixmap.width, pixmap.pixmap.height)
    case let compressed as Q3CompressedPixmapTexture: (compressed.pixmap.width, compressed.pixmap.height)
    default: (0, 0)
    }
}

@c @implementation
public func Q3Texture_GetWidth(_ texture: TQ3TextureObject, _ width: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in width.pointee = TQ3Uns32(clamping: try size(of: texture).width) }
}

@c @implementation
public func Q3Texture_GetHeight(_ texture: TQ3TextureObject, _ height: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in height.pointee = TQ3Uns32(clamping: try size(of: texture).height) }
}

// MARK: - Mipmap textures

private let mipmapLevels = 32

/// The images a `TQ3Mipmap` describes: the first alone without mipmapping, and with it each level down to 1 by 1.
private func images(of mipmap: TQ3Mipmap) -> [Q3MipmapTexture.Image] {
    withUnsafeBytes(of: mipmap.mipmaps) { raw in
        var images: [Q3MipmapTexture.Image] = []
        for level in 0..<mipmapLevels {
            let image = raw.load(fromByteOffset: level * MemoryLayout<TQ3MipmapImage>.stride, as: TQ3MipmapImage.self)
            images.append(Q3MipmapTexture.Image(width: Int(image.width), height: Int(image.height),
                                                rowBytes: Int(image.rowBytes), offset: Int(image.offset)))
            if !mipmap.useMipmapping.isTrue || (image.width <= 1 && image.height <= 1) { break }
        }
        return images
    }
}

/// The storage a `TQ3Mipmap` names, which QuickDraw 3D requires.
private func imageStorage(of mipmap: UnsafePointer<TQ3Mipmap>) throws(Q3Error) -> Q3Storage {
    let field = MemoryLayout<TQ3Mipmap>.offset(of: \.image) ?? 0
    guard let storage = UnsafeRawPointer(mipmap).load(fromByteOffset: field, as: OpaquePointer?.self) else {
        throw .nullParameter
    }
    return try object(storage, as: Q3Storage.self)
}

@c @implementation
public func Q3MipmapTexture_New(_ mipmap: UnsafePointer<TQ3Mipmap>) -> TQ3TextureObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3TextureObject? in
        let data = mipmap.pointee
        return handle(Q3MipmapTexture(storage: try imageStorage(of: mipmap), useMipmapping: data.useMipmapping.isTrue,
                                      pixelType: try enumValue(data.pixelType.rawValue),
                                      bitOrder: try enumValue(data.bitOrder.rawValue),
                                      byteOrder: try enumValue(data.byteOrder.rawValue), mipmaps: images(of: data)))
    }
}

/// Writes the texture's description, with its storage, which the caller disposes of. Changing the storage's bytes
/// changes the texture, as Bugdom's terrain does.
@c @implementation
public func Q3MipmapTexture_GetMipmap(_ texture: TQ3TextureObject, _ mipmap: UnsafeMutablePointer<TQ3Mipmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let texture = try object(texture, as: Q3MipmapTexture.self)
        mipmap.pointee.image = reference(texture.imageStorage())
        mipmap.pointee.useMipmapping = TQ3Boolean(texture.useMipmapping)
        mipmap.pointee.pixelType = TQ3PixelType(rawValue: texture.pixelType.rawValue)
        mipmap.pointee.bitOrder = TQ3Endian(rawValue: texture.bitOrder.rawValue)
        mipmap.pointee.byteOrder = TQ3Endian(rawValue: texture.byteOrder.rawValue)
        mipmap.pointee.reserved = 0
        let images = texture.mipmaps
        withUnsafeMutableBytes(of: &mipmap.pointee.mipmaps) { raw in
            for level in 0..<mipmapLevels {
                let image = level < images.count
                    ? TQ3MipmapImage(width: TQ3Uns32(clamping: images[level].width), height: TQ3Uns32(clamping: images[level].height),
                                     rowBytes: TQ3Uns32(clamping: images[level].rowBytes),
                                     offset: TQ3Uns32(clamping: images[level].offset))
                    : TQ3MipmapImage()
                raw.storeBytes(of: image, toByteOffset: level * MemoryLayout<TQ3MipmapImage>.stride, as: TQ3MipmapImage.self)
            }
        }
    }
}

@c @implementation
public func Q3MipmapTexture_SetMipmap(_ texture: TQ3TextureObject, _ mipmap: UnsafePointer<TQ3Mipmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let texture = try object(texture, as: Q3MipmapTexture.self)
        let data = mipmap.pointee
        let storage = try imageStorage(of: mipmap)
        let pixelType: Q3PixelType = try enumValue(data.pixelType.rawValue)
        let bitOrder: Q3Endian = try enumValue(data.bitOrder.rawValue)
        let byteOrder: Q3Endian = try enumValue(data.byteOrder.rawValue)
        texture.setStorage(storage)
        texture.useMipmapping = data.useMipmapping.isTrue
        texture.pixelType = pixelType
        texture.bitOrder = bitOrder
        texture.byteOrder = byteOrder
        texture.mipmaps = images(of: data)
    }
}
