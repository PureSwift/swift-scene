// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's mover_joint.c for Physics3DTests (see include/joint_c_internal.h): copies of its static
// functions, unchanged but for their b3x_JointC_ names and the color as uint32_t. Built as Box3D
// builds, with its asserts off and floating-point contraction off.

#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "joint_c_internal.h"

#include "box3d/math_functions.h"

static b3HexColor b3LerpColor( b3HexColor a, b3HexColor b, float t )
{
	uint32_t result = 0;
	for ( int shift = 0; shift < 24; shift += 8 )
	{
		float ca = (float)( ( (uint32_t)a >> shift ) & 0xFF );
		float cb = (float)( ( (uint32_t)b >> shift ) & 0xFF );
		uint32_t c = (uint32_t)( b3LerpFloat( ca, cb, t ) + 0.5f );
		result |= c << shift;
	}
	return (b3HexColor)result;
}

static void b3DrawArrow( b3DebugDraw* draw, b3Pos a, b3Pos b, b3Vec3 planeNormal, float size,
						 b3HexColor color )
{
	draw->DrawSegmentFcn( a, b, color, draw->context );

	b3Vec3 shaft = b3SubPos( b, a );
	float shaftLen = b3Length( shaft );
	if ( shaftLen < 1e-6f )
	{
		return;
	}

	b3Vec3 dir = { shaft.x / shaftLen, shaft.y / shaftLen, shaft.z / shaftLen };
	float headLen = size;

	b3Vec3 perp = b3Normalize( b3Cross( planeNormal, dir ) );
	b3Vec3 backFromTip = b3MulSV( -headLen, dir );
	b3Vec3 sideStep = b3MulSV( headLen * 0.5f, perp );
	b3Pos tip1 = b3OffsetPos( b, b3Add( backFromTip, sideStep ) );
	b3Pos tip2 = b3OffsetPos( b, b3Sub( backFromTip, sideStep ) );
	draw->DrawSegmentFcn( b, tip1, color, draw->context );
	draw->DrawSegmentFcn( b, tip2, color, draw->context );
}

uint32_t b3x_JointC_LerpColor( uint32_t a, uint32_t b, float t )
{
	return (uint32_t)b3LerpColor( (b3HexColor)a, (b3HexColor)b, t );
}

void b3x_JointC_DrawArrow( b3DebugDraw* draw, b3Pos a, b3Pos b, b3Vec3 planeNormal, float size, uint32_t color )
{
	b3DrawArrow( draw, a, b, planeNormal, size, (b3HexColor)color );
}
