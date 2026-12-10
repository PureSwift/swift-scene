// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// The static inline functions of Box3D's src/body.h, broad_phase.h (its proxy key macros),
// shape.h, solver.h, joint.h and physics_world.h, copied here unchanged, each with an extern
// b3x_<name> wrapper for Physics3DTests. The types are in include/world_internal.h. Built as Box3D
// builds, with its asserts off and floating-point contraction off.

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "world_internal.h"

#include "box3d/math_functions.h"

#include <float.h>

// MARK: body.h

// Encode the body sim index for storage in the contact.
static inline int b3EncodeBodySimIndex( const b3Body* body )
{
	if ( body->setIndex == b3_awakeSet )
	{
		return body->localIndex;
	}

	if ( body->setIndex == b3_staticSet )
	{
		return -( body->localIndex + 2 );
	}

	return B3_NULL_INDEX;
}

static inline bool b3IsStaticSimIndex( int encodedBodySimIndex )
{
	return encodedBodySimIndex < B3_NULL_INDEX;
}

static inline int b3DecodeAwakeIndex( int encodedBodySimIndex )
{
	return encodedBodySimIndex >= 0 ? encodedBodySimIndex : B3_NULL_INDEX;
}

static inline int b3SleepBodySimIndex( int encodedBodySimIndex )
{
	return encodedBodySimIndex >= 0 ? B3_NULL_INDEX : encodedBodySimIndex;
}

// Make a sweep relative to a base position to keep TOI in float precision far from the origin.
static inline b3Sweep b3MakeRelativeSweep( const b3BodySim* bodySim, b3Pos base )
{
	b3Sweep s;
	s.c1 = b3SubPos( bodySim->center0, base );
	s.c2 = b3SubPos( bodySim->center, base );
	s.q1 = bodySim->rotation0;
	s.q2 = bodySim->transform.q;
	s.localCenter = bodySim->localCenter;
	return s;
}

// Identity body state, notice the deltaRotation is identity
static const b3BodyState b3_identityBodyState = {
	{ 0.0f, 0.0f, 0.0f }, 0.0f, { 0.0f, 0.0f, 0.0f }, 0.0f, { 0.0f, 0.0f, 0.0f }, 0, { { 0.0f, 0.0f, 0.0f }, 1.0f },
};

int b3x_EncodeBodySimIndex( const void* body )
{
	return b3EncodeBodySimIndex( body );
}

bool b3x_IsStaticSimIndex( int encodedBodySimIndex )
{
	return b3IsStaticSimIndex( encodedBodySimIndex );
}

int b3x_DecodeAwakeIndex( int encodedBodySimIndex )
{
	return b3DecodeAwakeIndex( encodedBodySimIndex );
}

int b3x_SleepBodySimIndex( int encodedBodySimIndex )
{
	return b3SleepBodySimIndex( encodedBodySimIndex );
}

b3Sweep b3x_MakeRelativeSweep( const void* bodySim, b3Vec3 base )
{
	return b3MakeRelativeSweep( bodySim, base );
}

void b3x_IdentityBodyState( void* state )
{
	*(b3BodyState*)state = b3_identityBodyState;
}

// MARK: broad_phase.h

// Store the proxy type in the lower 2 bits of the proxy key. This leaves 30 bits for the id.
#define B3_PROXY_TYPE( KEY ) ( (b3BodyType)( ( KEY ) & 3 ) )
#define B3_PROXY_ID( KEY ) ( ( KEY ) >> 2 )
#define B3_PROXY_KEY( ID, TYPE ) ( ( ( ID ) << 2 ) | ( TYPE ) )

int b3x_ProxyType( int key )
{
	return (int)B3_PROXY_TYPE( key );
}

int b3x_ProxyId( int key )
{
	return B3_PROXY_ID( key );
}

int b3x_ProxyKey( int id, int type )
{
	return B3_PROXY_KEY( id, (b3BodyType)type );
}

// MARK: shape.h

// A single material shape keeps its material inline. Multi material meshes and compounds own a heap
// array. Reach the materials the same way for both: a single material shape presents its inline
// material as a one element array. Do not cache the pointer, the shapes array can move.
static inline b3SurfaceMaterial* b3GetShapeMaterials( const b3Shape* shape )
{
	return shape->materials != NULL ? shape->materials : (b3SurfaceMaterial*)&shape->material;
}

static inline bool b3ShouldQueryCollide( const b3Filter* shapeFilter, const b3QueryFilter* queryFilter )
{
	return ( shapeFilter->categoryBits & queryFilter->maskBits ) != 0 &&
		   ( shapeFilter->maskBits & queryFilter->categoryBits ) != 0;
}

const void* b3x_GetShapeMaterials( const void* shape )
{
	return b3GetShapeMaterials( shape );
}

bool b3x_ShouldQueryCollide( const b3Filter* shapeFilter, const b3QueryFilter* queryFilter )
{
	return b3ShouldQueryCollide( shapeFilter, queryFilter );
}

// MARK: solver.h

static inline b3Softness b3MakeSoft( float hertz, float zeta, float h )
{
	if ( hertz == 0.0f )
	{
		return ( b3Softness ){
			.biasRate = 0.0f,
			.massScale = 0.0f,
			.impulseScale = 0.0f,
		};
	}

	float omega = 2.0f * B3_PI * hertz;
	float a1 = 2.0f * zeta + h * omega;
	float a2 = h * omega * a1;
	float a3 = 1.0f / ( 1.0f + a2 );

	return ( b3Softness ){
		.biasRate = omega / a1,
		.massScale = a2 * a3,
		.impulseScale = a3,
	};
}

b3Softness b3x_MakeSoft( float hertz, float zeta, float h )
{
	return b3MakeSoft( hertz, zeta, h );
}

// MARK: joint.h

// K = [(1/m1 + 1/m2) * eye(2) - skew(r1) * invI1 * skew(r1) - skew(r2) * invI2 * skew(r2)]
static inline b3Vec3 b3SolvePointConstraint( float mA, float mB, b3Matrix3 iA, b3Matrix3 iB, b3Vec3 rA, b3Vec3 rB,
											 b3Vec3 rhs )
{
	float axy = rA.z * iA.cy.y - rA.y * iA.cz.y;
	float axz = rA.z * iA.cy.z - rA.y * iA.cz.z;
	b3Vec3 ay = b3Sub( b3MulSV( rA.x, iA.cz ), b3MulSV( rA.z, iA.cx ) );
	b3Vec3 az = b3Sub( b3MulSV( rA.y, iA.cx ), b3MulSV( rA.x, iA.cy ) );

	float bxy = rB.z * iB.cy.y - rB.y * iB.cz.y;
	float bxz = rB.z * iB.cy.z - rB.y * iB.cz.z;
	b3Vec3 by = b3Sub( b3MulSV( rB.x, iB.cz ), b3MulSV( rB.z, iB.cx ) );
	b3Vec3 bz = b3Sub( b3MulSV( rB.y, iB.cx ), b3MulSV( rB.x, iB.cy ) );

	float m = mA + mB;
	float kxx = ( axy * rA.z - axz * rA.y ) + ( bxy * rB.z - bxz * rB.y ) + m;
	float kyy = ( ay.z * rA.x - ay.x * rA.z ) + ( by.z * rB.x - by.x * rB.z ) + m;
	float kzz = ( az.x * rA.y - az.y * rA.x ) + ( bz.x * rB.y - bz.y * rB.x ) + m;
	float kxy = ( ay.y * rA.z - ay.z * rA.y ) + ( by.y * rB.z - by.z * rB.y );
	float kxz = ( az.y * rA.z - az.z * rA.y ) + ( bz.y * rB.z - bz.z * rB.y );
	float kyz = ( az.z * rA.x - az.x * rA.z ) + ( bz.z * rB.x - bz.x * rB.z );

	float cxx = kyy * kzz - kyz * kyz;
	float cyy = kxx * kzz - kxz * kxz;
	float czz = kxx * kyy - kxy * kxy;
	float cxy = kxz * kyz - kxy * kzz;
	float cxz = kxy * kyz - kyy * kxz;
	float cyz = kxy * kxz - kxx * kyz;

	float det = kxx * cxx + kxy * cxy + kxz * cxz;
	if ( b3AbsFloat( det ) > 1000.0f * FLT_MIN )
	{
		float invDet = 1.0f / det;
		b3Vec3 b = {
			invDet * ( cxx * rhs.x + cxy * rhs.y + cxz * rhs.z ),
			invDet * ( cxy * rhs.x + cyy * rhs.y + cyz * rhs.z ),
			invDet * ( cxz * rhs.x + cyz * rhs.y + czz * rhs.z ),
		};
		return b;
	}

	return b3Vec3_zero;
}

b3Vec3 b3x_SolvePointConstraint( float mA, float mB, b3Matrix3 iA, b3Matrix3 iB, b3Vec3 rA, b3Vec3 rB, b3Vec3 rhs )
{
	return b3SolvePointConstraint( mA, mB, iA, iB, rA, rB, rhs );
}

// MARK: physics_world.h

static inline b3SolverSet* b3GetSolverSet( b3World* world, int setIndex )
{
	if ( setIndex < b3_firstSleepingSet )
	{
		B3_ASSERT( 0 <= setIndex );
		return world->fixedSets + setIndex;
	}

	// b3Array_Get
	int index = setIndex - b3_firstSleepingSet;
	B3_ASSERT( 0 <= index && index < world->sleepingSets.count );
	return world->sleepingSets.data + index;
}

static inline int b3GetSolverSetCount( const b3World* world )
{
	return b3_firstSleepingSet + world->sleepingSets.count;
}

void* b3x_GetSolverSet( void* world, int setIndex )
{
	return b3GetSolverSet( world, setIndex );
}

int b3x_GetSolverSetCount( const void* world )
{
	return b3GetSolverSetCount( world );
}

// MARK: contact_solver.h

#define B3_TOI_RIGID_SEPARATION ( 0.01f * B3_LINEAR_SLOP )
#define B3_TOI_RIGID_SEPARATION_LIMIT ( -B3_MESH_REST_OFFSET - B3_LINEAR_SLOP )

float b3x_TOIRigidSeparation( void )
{
	return B3_TOI_RIGID_SEPARATION;
}

float b3x_TOIRigidSeparationLimit( void )
{
	return B3_TOI_RIGID_SEPARATION_LIMIT;
}

// MARK: SIMD width

int b3GetSIMDWidth( void );
void b3SetSIMDWidth( int width );

// Physics3D's wide code is 4 wide everywhere, as Box3D's is on arm64. On x86-64 Box3D picks 8 when
// the CPU has AVX2, which changes each world's simdWidth and the hull SAT it runs. Pin Box3D's
// width to 4 when the tests load, before any world is made.
__attribute__( ( constructor ) ) static void b3x_PinSIMDWidth( void )
{
	b3SetSIMDWidth( 4 );
}
