//=============================================================================
//      Apple's names
//-----------------------------------------------------------------------------
// QuickDraw 3D exports these four under both spellings; Quesa declares only those
// with an underscore before the axis.

/*!
 *  @function   Q3Quaternion_SetRotateX
 *  @discussion Sets a quaternion to a rotation about the x axis, as
 *              Q3Quaternion_SetRotate_X does.
 */
Q3_EXTERN_API_C ( TQ3Quaternion * _Nonnull )
Q3Quaternion_SetRotateX (
    TQ3Quaternion                 * _Nonnull quaternion,
    float                         angle
);

/*!
 *  @function   Q3Quaternion_SetRotateY
 *  @discussion Sets a quaternion to a rotation about the y axis, as
 *              Q3Quaternion_SetRotate_Y does.
 */
Q3_EXTERN_API_C ( TQ3Quaternion * _Nonnull )
Q3Quaternion_SetRotateY (
    TQ3Quaternion                 * _Nonnull quaternion,
    float                         angle
);

/*!
 *  @function   Q3Quaternion_SetRotateZ
 *  @discussion Sets a quaternion to a rotation about the z axis, as
 *              Q3Quaternion_SetRotate_Z does.
 */
Q3_EXTERN_API_C ( TQ3Quaternion * _Nonnull )
Q3Quaternion_SetRotateZ (
    TQ3Quaternion                 * _Nonnull quaternion,
    float                         angle
);

/*!
 *  @function   Q3Quaternion_SetRotateXYZ
 *  @discussion Sets a quaternion to rotations about the x, y and z axes in
 *              turn, as Q3Quaternion_SetRotate_XYZ does.
 */
Q3_EXTERN_API_C ( TQ3Quaternion * _Nonnull )
Q3Quaternion_SetRotateXYZ (
    TQ3Quaternion                 * _Nonnull quaternion,
    float                         xAngle,
    float                         yAngle,
    float                         zAngle
);
