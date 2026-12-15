//=============================================================================
//      QuickDraw 3D 1.5's custom elements
//-----------------------------------------------------------------------------
// QuickDraw 3D 1.5's registration of custom elements and attributes, as Apple's
// documentation declares it. 1.6 chooses each class's type itself and adds an X
// to the names; these take the program's own type.

/*!
 *  @function   Q3ElementClass_Register
 *  @discussion Registers an element class of the program's own type, whose
 *              data is sizeOfElement bytes long.
 */
Q3_EXTERN_API_C ( TQ3ObjectClass _Nullable )
Q3ElementClass_Register (
    TQ3ElementType                elementType,
    const char                    * _Nonnull name,
    TQ3Uns32                      sizeOfElement,
    TQ3MetaHandler _Nonnull       metaHandler
);

/*!
 *  @function   Q3ElementType_GetElementSize
 *  @discussion The size of a registered element's data.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3ElementType_GetElementSize (
    TQ3ElementType                elementType,
    TQ3Uns32                      * _Nonnull sizeOfElement
);

/*!
 *  @function   Q3AttributeClass_Register
 *  @discussion Registers an attribute class of the program's own type, whose
 *              data is sizeOfElement bytes long.
 */
Q3_EXTERN_API_C ( TQ3ObjectClass _Nullable )
Q3AttributeClass_Register (
    TQ3AttributeType              attributeType,
    const char                    * _Nonnull creatorName,
    TQ3Uns32                      sizeOfElement,
    TQ3MetaHandler _Nonnull       metaHandler
);
