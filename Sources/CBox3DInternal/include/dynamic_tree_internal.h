// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// dynamic_tree.c's functions that Box3D's static library exports but its installed headers don't
// declare, as dynamic_tree.h declares them, with the b3TreeView they take.

#pragma once

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>
#include <stdint.h>

typedef struct b3TreeView
{
	const b3TreeNode* nodes;
	const b3TreeProxy* proxies;
} b3TreeView;

b3TreeStats b3TreeView_Query( const b3TreeView* view, b3AABB aabb, uint64_t maskBits, bool requireAllBits,
							  b3TreeQueryCallbackFcn* callback, void* context );
b3TreeStats b3TreeView_QueryClosest( const b3TreeView* view, b3Vec3 point, uint64_t maskBits, bool requireAllBits,
									 b3TreeQueryClosestCallbackFcn* callback, void* context, float* minDistanceSqr );
b3TreeStats b3TreeView_RayCast( const b3TreeView* view, const b3RayCastInput* input, uint64_t maskBits, bool requireAllBits,
								b3TreeRayCastCallbackFcn* callback, void* context );
b3TreeStats b3TreeView_BoxCast( const b3TreeView* view, const b3BoxCastInput* input, uint64_t maskBits, bool requireAllBits,
								b3TreeBoxCastCallbackFcn* callback, void* context );

int b3CreateTreeProxyInternal( b3DynamicTree* tree, b3AABB aabb, uint64_t categoryBits, uint64_t userData, bool markMoved );
void b3DynamicTree_MoveProxyInternal( b3DynamicTree* tree, int proxyId, b3AABB aabb, bool markMoved );

void b3DynamicTree_MarkProxyMovedSerial( b3DynamicTree* tree, int proxyId );
void b3DynamicTree_MarkProxyMoved( b3DynamicTree* tree, int proxyId, b3AABB aabb );
void b3DynamicTree_ClearMoved( b3DynamicTree* tree );
b3TreeStats b3DynamicTree_QueryRelaxed( const b3DynamicTree* tree, b3AABB aabb, uint64_t maskBits, bool requireAllBits,
										b3TreeQueryCallbackFcn* callback, void* context );
b3TreeStats b3DynamicTree_RayCastRelaxed( const b3DynamicTree* tree, const b3RayCastInput* input, uint64_t maskBits,
										  bool requireAllBits, b3TreeRayCastCallbackFcn* callback, void* context );
b3TreeStats b3DynamicTree_BoxCastRelaxed( const b3DynamicTree* tree, const b3BoxCastInput* input, uint64_t maskBits,
										  bool requireAllBits, b3TreeBoxCastCallbackFcn* callback, void* context );
int b3DynamicTree_GatherMovedProxies( const b3DynamicTree* tree, int* proxyIds );
void b3DynamicTree_Refit( b3DynamicTree* tree );
