//=============================================================================
//      Apple's names
//-----------------------------------------------------------------------------
// Apple's documentation names the pick part detail kQ3PickDetailMaskPart,
// which Quesa renamed.
#define kQ3PickDetailMaskPart                   kQ3PickDetailMaskPickPart




//=============================================================================
//      QuickDraw 3D 1.5's hit data
//-----------------------------------------------------------------------------
// What a pick hit, all in one structure, as 1.5 gives it: 1.6 reads each detail
// with Q3Pick_GetPickDetailData, and keeps these for programs built with 1.5.
// Apple's documentation no longer declares the structure. The fields up to object
// are placed as Apple's compiled samples read them; the order of those after it
// is assumed.

/*!
 *  @struct
 *      TQ3HitData
 *  @discussion
 *      Everything a pick tells of one hit.
 *
 *  @field part                 What was hit: an object, or a part of a mesh.
 *  @field validMask            Which of the other fields are valid.
 *  @field pickID               The pick ID style in force for the object.
 *  @field path                 The groups holding the object.
 *  @field object               The geometry hit.
 *  @field localToWorldMatrix   The object's local to world matrix.
 *  @field xyz                  Where the object was hit, in world coordinates.
 *  @field distance             How far that is from the pick's origin.
 *  @field normal               The surface's normal there.
 *  @field shapePart            The part of the object hit, or NULL.
 */
typedef struct TQ3HitData {
    TQ3PickParts                                part;
    TQ3PickDetail                               validMask;
    TQ3Uns32                                    pickID;
    TQ3HitPath                                  path;
    TQ3Object _Nullable                         object;
    TQ3Matrix4x4                                localToWorldMatrix;
    TQ3Point3D                                  xyz;
    float                                       distance;
    TQ3Vector3D                                 normal;
    TQ3ShapePartObject _Nullable                shapePart;
} TQ3HitData;


/*!
 *  @function   Q3Pick_GetHitData
 *  @discussion Everything the pick tells of a hit in its list, which
 *              Q3Hit_EmptyData frees.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Pick_GetHitData (
    TQ3PickObject _Nonnull        pick,
    TQ3Uns32                      index,
    TQ3HitData                    * _Nonnull hitData
);

/*!
 *  @function   Q3Hit_EmptyData
 *  @discussion Frees what Q3Pick_GetHitData allocated, and gives up its
 *              references.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Hit_EmptyData (
    TQ3HitData                    * _Nonnull hitData
);
