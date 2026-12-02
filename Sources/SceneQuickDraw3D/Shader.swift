// QuickDraw 3D's shaders and textures, following Quesa's E3Shader.cpp and E3Texture.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore
import SceneFormats

/// `TQ3ShaderUVBoundary`.
public enum Q3ShaderUVBoundary: UInt32, Hashable, Sendable {
    case wrap = 0
    case clamp = 1
    case mirrorRepeat = 2
}

/// `TQ3ShaderObject`: a shape that sets how surfaces are shaded, with UV boundaries and a UV transform.
open class Q3Shader: Q3Shape {

    public var uBoundary = Q3ShaderUVBoundary.wrap { didSet { edited() } }
    public var vBoundary = Q3ShaderUVBoundary.wrap { didSet { edited() } }
    /// `Q3Shader_SetUVTransform`: (u, v, 1) as a row vector.
    public var uvTransform = Q3Matrix3x3.identity { didSet { edited() } }

    public override init() {}

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .shader] }

    func copyShader(to copy: Q3Shader) throws(Q3Error) {
        try copyShape(to: copy)
        copy.uBoundary = uBoundary
        copy.vBoundary = vBoundary
        copy.uvTransform = uvTransform
    }
}

/// `TQ3IlluminationShaderObject`: how lights reach a surface.
public final class Q3IlluminationShader: Q3Shader {

    public enum Model: Hashable, Sendable {
        /// The surface's colour, no lights.
        case null
        /// Ambient and diffuse.
        case lambert
        /// Ambient, diffuse and specular.
        case phong
        /// Lights without regard to the angle, for points and lines.
        case nondirectional
    }

    public let model: Model

    public init(_ model: Model) {
        self.model = model
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .shader, .illuminationShader] }

    override public var leafType: Q3ObjectType {
        switch model {
        case .null: .nullIllumination
        case .lambert: .lambertIllumination
        case .phong: .phongIllumination
        case .nondirectional: .nondirectionalIllumination
        }
    }

    override public func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || type == leafType }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3IlluminationShader(model)
        try copyShader(to: copy)
        return copy
    }

    override public func submit(to view: Q3View) throws(Q3Error) {
        view.state.illumination = model
    }
}

/// `TQ3SurfaceShaderObject`.
open class Q3SurfaceShader: Q3Shader {
    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .shader, .surfaceShader] }

    override open func submit(to view: Q3View) throws(Q3Error) {
        view.state.attributes.surfaceShader = self
    }
}

/// `Q3TextureShader_New`: a texture on the surface, taking the place of its diffuse colour.
public final class Q3TextureShader: Q3SurfaceShader {

    public var texture: Q3Texture {
        didSet {
            if oldValue !== texture {
                texture.addReference()
                oldValue.dispose()
                edited()
            }
        }
    }

    public init(texture: Q3Texture) {
        self.texture = texture
        super.init()
        texture.addReference()
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .shader, .surfaceShader, .textureShader] }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        guard let texture = try texture.duplicate() as? Q3Texture else { throw .invalidObject }
        let copy = Q3TextureShader(texture: texture)
        texture.dispose()
        try copyShader(to: copy)
        return copy
    }

    override public func disposeContents() {
        super.disposeContents()
        texture.dispose()
    }

    /// The texture's sampler: its boundaries, and mipmapping as Quesa's renderer sets it.
    public var sampler: TextureSampler {
        func wrap(_ boundary: Q3ShaderUVBoundary) -> TextureWrapMode {
            switch boundary {
            case .wrap: .repeat
            case .clamp: .clamp
            case .mirrorRepeat: .mirror
            }
        }
        return TextureSampler(wrapS: wrap(uBoundary), wrapT: wrap(vBoundary), minificationFilter: .linear,
                              magnificationFilter: .linear, mipFilter: .linear)
    }

    /// The UV transform as a contents transform on the engine's coordinates, whose v runs down.
    public var contentsTransform: Matrix4x4 {
        var qd3d = Matrix4x4.identity
        qd3d[0, 0] = uvTransform[0, 0]; qd3d[0, 1] = uvTransform[1, 0]; qd3d[0, 3] = uvTransform[2, 0]
        qd3d[1, 0] = uvTransform[0, 1]; qd3d[1, 1] = uvTransform[1, 1]; qd3d[1, 3] = uvTransform[2, 1]
        var flip = Matrix4x4(scale: SIMD3(1, -1, 1))
        flip[1, 3] = 1
        return flip * qd3d * flip
    }
}

// MARK: - Textures

/// `TQ3PixelType`.
public enum Q3PixelType: UInt32, Hashable, Sendable {
    case rgb32 = 0
    case argb32 = 1
    case rgb16 = 2
    case argb16 = 3
    case rgb16_565 = 4
    case rgb24 = 5

    public var bytesPerPixel: Int {
        switch self {
        case .rgb32, .argb32: 4
        case .rgb16, .argb16, .rgb16_565: 2
        case .rgb24: 3
        }
    }
}

/// `TQ3Endian`.
public enum Q3Endian: UInt32, Hashable, Sendable {
    case big = 0
    case little = 1
}

/// `TQ3StoragePixmap`: an image in memory, rows from the top.
public struct Q3StoragePixmap: Hashable, Sendable {
    public var image: [UInt8]
    public var width: Int
    public var height: Int
    public var rowBytes: Int
    public var pixelType: Q3PixelType
    public var bitOrder: Q3Endian
    public var byteOrder: Q3Endian

    public init(image: [UInt8], width: Int, height: Int, rowBytes: Int, pixelType: Q3PixelType,
                bitOrder: Q3Endian = .big, byteOrder: Q3Endian = .big) {
        self.image = image
        self.width = width
        self.height = height
        self.rowBytes = rowBytes
        self.pixelType = pixelType
        self.bitOrder = bitOrder
        self.byteOrder = byteOrder
    }

    /// `pixelSize`, in bits.
    public var pixelSize: Int { pixelType == .rgb16 || pixelType == .argb16 ? 16 : pixelType.bytesPerPixel * 8 }

    /// As RGBA, rows from the top.
    public var imageBuffer: ImageBuffer {
        let type = Pixmap.PixelType(rawValue: pixelType.rawValue) ?? .argb32
        return Pixmap.convert(image, width: width, height: height, rowBytes: rowBytes, type: type,
                              littleEndian: byteOrder == .little)
    }

    /// Whether any pixel is less than opaque.
    public var hasAlpha: Bool {
        guard pixelType == .argb32 || pixelType == .argb16 else { return false }
        let image = imageBuffer
        return stride(from: 3, to: image.pixels.count, by: 4).contains { image.pixels[$0] < 255 }
    }
}

/// `TQ3TextureObject`.
open class Q3Texture: Q3SharedObject {
    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .texture] }

    /// The image the renderer samples.
    open var imageBuffer: ImageBuffer { ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 255, 255, 255]) }

    open var hasAlpha: Bool { false }
}

/// `Q3PixmapTexture_New`.
public final class Q3PixmapTexture: Q3Texture {

    public var pixmap: Q3StoragePixmap {
        didSet {
            cachedImage = nil
            edited()
        }
    }

    private var cachedImage: ImageBuffer?

    public init(_ pixmap: Q3StoragePixmap) {
        self.pixmap = pixmap
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .texture, .pixmapTexture] }

    override public func duplicate() throws(Q3Error) -> Q3Object { Q3PixmapTexture(pixmap) }

    override public var imageBuffer: ImageBuffer {
        if let cachedImage { return cachedImage }
        let image = pixmap.imageBuffer
        cachedImage = image
        return image
    }

    override public var hasAlpha: Bool { pixmap.hasAlpha }
}

/// `Q3MipmapTexture_New`: the largest of its images is drawn; the renderer makes its own smaller ones.
///
/// Its image is bytes of its own, or a storage object's, as QuickDraw 3D's `TQ3Mipmap` holds it. A storage's bytes
/// are read again whenever the texture is drawn after the storage changes, so a program that changes a texture's
/// storage, as Bugdom changes its terrain's, changes the texture.
public final class Q3MipmapTexture: Q3Texture {

    /// `TQ3MipmapImage`.
    public struct Image: Hashable, Sendable {
        public var width: Int, height: Int, rowBytes: Int, offset: Int

        public init(width: Int, height: Int, rowBytes: Int, offset: Int) {
            self.width = width
            self.height = height
            self.rowBytes = rowBytes
            self.offset = offset
        }
    }

    /// The storage the image is read from, if it has one. The texture holds a reference to it.
    public private(set) var storage: Q3Storage?

    private var bytes: [UInt8]

    /// The image: the storage's bytes, or its own. Setting it drops the storage.
    public var image: [UInt8] {
        get {
            guard let storage else { return bytes }
            return (try? storage.contents()) ?? []
        }
        set {
            setStorage(nil)
            bytes = newValue
            edited()
        }
    }

    public var useMipmapping: Bool { didSet { edited() } }
    public var pixelType: Q3PixelType { didSet { edited() } }
    public var bitOrder: Q3Endian
    public var byteOrder: Q3Endian
    public var mipmaps: [Image] { didSet { edited() } }

    public init(image: [UInt8], useMipmapping: Bool, pixelType: Q3PixelType, bitOrder: Q3Endian = .big,
                byteOrder: Q3Endian = .big, mipmaps: [Image]) {
        bytes = image
        self.useMipmapping = useMipmapping
        self.pixelType = pixelType
        self.bitOrder = bitOrder
        self.byteOrder = byteOrder
        self.mipmaps = mipmaps
    }

    /// `Q3MipmapTexture_New` with a storage: the image is read from it.
    public convenience init(storage: Q3Storage, useMipmapping: Bool, pixelType: Q3PixelType, bitOrder: Q3Endian = .big,
                            byteOrder: Q3Endian = .big, mipmaps: [Image]) {
        self.init(image: [], useMipmapping: useMipmapping, pixelType: pixelType, bitOrder: bitOrder,
                  byteOrder: byteOrder, mipmaps: mipmaps)
        setStorage(storage)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .texture, .mipmapTexture] }

    /// Reads the image from a storage from now on, or from its own bytes with nil, holding a reference to it.
    public func setStorage(_ newStorage: Q3Storage?) {
        guard newStorage !== storage else { return }
        newStorage?.addReference()
        storage?.dispose()
        storage = newStorage
        edited()
    }

    /// The storage holding the image, for `Q3MipmapTexture_GetMipmap`: its storage, or a memory storage made from
    /// its bytes, which it reads from afterwards, so changes made to it show.
    public func imageStorage() -> Q3Storage {
        if let storage { return storage }
        let made = Q3MemoryStorage(bytes)
        setStorage(made)
        made.dispose()
        bytes = []
        return made
    }

    /// Changes whenever the texture or its storage does, for a renderer to know when to read the image again.
    public var imageEditIndex: Int {
        var hasher = Hasher()
        hasher.combine(editIndex)
        hasher.combine(storage.map(ObjectIdentifier.init))
        hasher.combine(storage?.editIndex)
        return hasher.finalize()
    }

    /// A copy holds a copy of the image, not the storage.
    override public func duplicate() throws(Q3Error) -> Q3Object {
        Q3MipmapTexture(image: image, useMipmapping: useMipmapping, pixelType: pixelType, bitOrder: bitOrder,
                        byteOrder: byteOrder, mipmaps: mipmaps)
    }

    override public func disposeContents() {
        super.disposeContents()
        storage?.dispose()
        storage = nil
    }

    private var base: Q3StoragePixmap {
        guard let first = mipmaps.first else {
            return Q3StoragePixmap(image: [255, 255, 255, 255], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)
        }
        let image = self.image
        return Q3StoragePixmap(image: Array(image[min(max(first.offset, 0), image.count)...]), width: first.width, height: first.height,
                               rowBytes: first.rowBytes, pixelType: pixelType, bitOrder: bitOrder, byteOrder: byteOrder)
    }

    override public var imageBuffer: ImageBuffer { base.imageBuffer }

    override public var hasAlpha: Bool { base.hasAlpha }
}
