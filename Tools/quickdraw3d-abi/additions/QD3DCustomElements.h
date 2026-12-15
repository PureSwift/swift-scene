//=============================================================================
//      Wire element
//-----------------------------------------------------------------------------
// QuickDraw 3D's element for QuickTime's wired sprites, which Quesa dropped: the
// QuickTime atoms that say what an object does when it's used.
#define CEcWireElementName                      "Apple Computer, Inc.:WireElement"

/*!
 *  @function   CEWireElement_SetData
 *  @discussion Sets an object's wire element to a copy of the atoms.
 */
Q3_EXTERN_API_C ( TQ3Status )
CEWireElement_SetData (
    TQ3Object _Nonnull            object,
    QTAtomContainer _Nullable     wireData
);

/*!
 *  @function   CEWireElement_GetData
 *  @discussion A copy of an object's wire element's atoms, or NULL, which
 *              CEWireElement_EmptyData frees.
 */
Q3_EXTERN_API_C ( TQ3Status )
CEWireElement_GetData (
    TQ3Object _Nonnull            object,
    QTAtomContainer _Nullable     * _Nonnull wireData
);

/*!
 *  @function   CEWireElement_EmptyData
 *  @discussion Frees what CEWireElement_GetData returned.
 */
Q3_EXTERN_API_C ( TQ3Status )
CEWireElement_EmptyData (
    QTAtomContainer _Nullable     * _Nonnull wireData
);
