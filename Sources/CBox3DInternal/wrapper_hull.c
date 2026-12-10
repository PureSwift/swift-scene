// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "hull_internal.h"

#include <stddef.h>

// hull.h
int b3x_GetHullSoaStride( int count )
{
	// As hull.h's static inline b3GetHullSoaStride, with B3_HULL_SOA_PADDING 8.
	return ( count + 8 - 1 ) & ~( 8 - 1 );
}

int b3x_BoxHullOffset( int field )
{
	switch ( field )
	{
		case 0:
			return (int)offsetof( b3BoxHull, boxVertices );
		case 1:
			return (int)offsetof( b3BoxHull, boxPoints );
		case 2:
			return (int)offsetof( b3BoxHull, boxEdges );
		case 3:
			return (int)offsetof( b3BoxHull, boxPlanes );
		case 4:
			return (int)offsetof( b3BoxHull, boxFaces );
		case 5:
			return (int)offsetof( b3BoxHull, vx );
		case 6:
			return (int)offsetof( b3BoxHull, nx );
		case 7:
			return (int)offsetof( b3BoxHull, edgeCosines );
		default:
			return (int)sizeof( b3BoxHull );
	}
}
