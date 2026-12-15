//=============================================================================
//      Compressed pixmap textures
//-----------------------------------------------------------------------------
// QuickDraw 3D 1.6's textures compressed with QuickTime, which Quesa dropped, as
// Apple's "QuickDraw 3D 1.6 Delta" declares them.

/*!
 *  @function   Q3CompressedPixmapTexture_New
 *  @discussion A new texture whose image is compressed, with a reference to
 *              each of its storages.
 */
Q3_EXTERN_API_C ( TQ3TextureObject _Nullable )
Q3CompressedPixmapTexture_New (
    const TQ3CompressedPixmap     * _Nonnull compressedPixmap
);

/*!
 *  @function   Q3CompressedPixmapTexture_GetCompressedPixmap
 *  @discussion A compressed texture's image, with a reference to each
 *              storage, which the caller disposes of.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CompressedPixmapTexture_GetCompressedPixmap (
    TQ3TextureObject _Nonnull     texture,
    TQ3CompressedPixmap           * _Nonnull compressedPixmap
);

/*!
 *  @function   Q3CompressedPixmapTexture_SetCompressedPixmap
 *  @discussion Sets a compressed texture's image.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CompressedPixmapTexture_SetCompressedPixmap (
    TQ3TextureObject _Nonnull     texture,
    const TQ3CompressedPixmap     * _Nonnull compressedPixmap
);

/*!
 *  @function   Q3CompressedPixmapTexture_CompressImage
 *  @discussion Compresses a pixmap with QuickTime. Without QuickTime it
 *              fails.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CompressedPixmapTexture_CompressImage (
    TQ3CompressedPixmap           * _Nonnull compressedPixmap,
    PixMapHandle _Nullable        sourcePixMap,
    CodecType                     codecType,
    CodecComponent _Nullable      codecComponent,
    short                         codecDepth,
    CodecQ                        codecQuality
);
