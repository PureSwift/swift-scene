// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "height_field_internal.h"

#include <stddef.h>

// shape.h
int b3x_GetHeightFieldTriangleCount( const b3HeightFieldData* heightField )
{
	int cellCount = ( heightField->rowCount - 1 ) * ( heightField->columnCount - 1 );
	return 2 * cellCount;
}

// height_field.c's static inline b3GetHeightFieldCellCorners, copied.
void b3x_GetHeightFieldCellCorners( const b3HeightFieldData* hf, int row, int column, b3Vec3 corners[4] )
{
	int columnCount = hf->columnCount;
	int index11 = row * columnCount + column;
	int index12 = index11 + 1;
	int index21 = ( row + 1 ) * columnCount + column;
	int index22 = index21 + 1;

	float minHeight = hf->minHeight;
	float heightScale = hf->heightScale;
	const uint16_t* heights = b3GetHeightFieldCompressedHeights( hf );

	float height11 = minHeight + heightScale * heights[index11];
	float height12 = minHeight + heightScale * heights[index12];
	float height21 = minHeight + heightScale * heights[index21];
	float height22 = minHeight + heightScale * heights[index22];

	float x1 = (float)( column );
	float x2 = (float)( column + 1 );
	float z1 = (float)( row );
	float z2 = (float)( row + 1 );

	b3Vec3 scale = hf->scale;
	corners[0] = b3Mul( scale, (b3Vec3){ x1, height11, z1 } );
	corners[1] = b3Mul( scale, (b3Vec3){ x2, height12, z1 } );
	corners[2] = b3Mul( scale, (b3Vec3){ x1, height21, z2 } );
	corners[3] = b3Mul( scale, (b3Vec3){ x2, height22, z2 } );
}

int b3x_HeightFieldDataOffset( int field )
{
	switch ( field )
	{
		case 0:
			return (int)offsetof( b3HeightFieldData, version );
		case 1:
			return (int)offsetof( b3HeightFieldData, hash );
		case 2:
			return (int)offsetof( b3HeightFieldData, byteCount );
		case 3:
			return (int)offsetof( b3HeightFieldData, aabb );
		case 4:
			return (int)offsetof( b3HeightFieldData, minHeight );
		case 5:
			return (int)offsetof( b3HeightFieldData, maxHeight );
		case 6:
			return (int)offsetof( b3HeightFieldData, heightScale );
		case 7:
			return (int)offsetof( b3HeightFieldData, scale );
		case 8:
			return (int)offsetof( b3HeightFieldData, columnCount );
		case 9:
			return (int)offsetof( b3HeightFieldData, rowCount );
		case 10:
			return (int)offsetof( b3HeightFieldData, heightsOffset );
		case 11:
			return (int)offsetof( b3HeightFieldData, materialOffset );
		case 12:
			return (int)offsetof( b3HeightFieldData, flagsOffset );
		case 13:
			return (int)offsetof( b3HeightFieldData, vertexFlagOffset );
		case 14:
			return (int)offsetof( b3HeightFieldData, clockwise );
		case 15:
			return (int)offsetof( b3HeightFieldData, padding );
		case 16:
			return (int)sizeof( b3HeightFieldData );
		case 17:
			return (int)_Alignof( b3HeightFieldData );
		case 18:
			return (int)offsetof( b3HeightFieldDef, materialIndices );
		case 19:
			return (int)offsetof( b3HeightFieldDef, scale );
		case 20:
			return (int)offsetof( b3HeightFieldDef, countX );
		case 21:
			return (int)offsetof( b3HeightFieldDef, globalMinimumHeight );
		case 22:
			return (int)offsetof( b3HeightFieldDef, clockwiseWinding );
		case 23:
			return (int)sizeof( b3HeightFieldDef );
		default:
			return (int)_Alignof( b3HeightFieldDef );
	}
}
