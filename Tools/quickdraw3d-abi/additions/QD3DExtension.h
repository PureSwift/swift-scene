//=============================================================================
//      QuickDraw 3D 1.5's classes
//-----------------------------------------------------------------------------
// QuickDraw 3D 1.5's name for taking a class out of the class tree.

/*!
 *  @function   Q3ObjectClass_Unregister
 *  @discussion Takes a class the program registered out of the class tree, as
 *              Q3XObjectHierarchy_UnregisterClass does.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3ObjectClass_Unregister (
    TQ3ObjectClass _Nonnull       objectClass
);
