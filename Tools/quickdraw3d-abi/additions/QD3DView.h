//=============================================================================
//      QuickDraw 3D 1.5's write data
//-----------------------------------------------------------------------------
// QuickDraw 3D 1.5's name for submitting what a custom object's write method
// writes, which takes the delete method untyped.

/*!
 *  @function   Q3View_SubmitWriteData
 *  @discussion Gives the write method its data, as Q3XView_SubmitWriteData
 *              does. deleteData is a TQ3XDataDeleteMethod, or NULL.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3View_SubmitWriteData (
    TQ3ViewObject _Nonnull        view,
    TQ3Size                       size,
    void                          * _Nullable data,
    void                          * _Nullable deleteData
);
