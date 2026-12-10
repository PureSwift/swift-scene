// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// The world's bookkeeping structures, for the tests: Box3D's src/id_pool.h, src/bitset.h,
// src/block_allocator.h, src/table.h, src/name_cache.h (with name_cache.c's b3NameMap, verstable's
// table struct), src/arena_allocator.h's b3Stack and src/parallel_for.h's shared state, copied with
// their b3Array( T ) fields expanded. libbox3d exports every function declared here; the b3x_<name>
// functions are wrappers of the headers' static inline functions, copied in wrapper_bookkeeping.c,
// and b3x_RunParallelFor is parallel_for.c's b3StageParallelFor with its tasks run serially.

#pragma once

#include "core.h"

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// MARK: id_pool.h

typedef struct b3DynamicArray_int
{
	int* data;
	int count;
	int capacity;
} b3DynamicArray_int;

typedef struct b3IdPool
{
	b3DynamicArray_int freeArray;
	int nextIndex;
} b3IdPool;

b3IdPool b3CreateIdPool( void );
void b3DestroyIdPool( b3IdPool* pool );

int b3AllocId( b3IdPool* pool );
void b3FreeId( b3IdPool* pool, int id );
void b3ValidateFreeId( const b3IdPool* pool, int id );

int b3x_GetIdCount( const b3IdPool* pool );
int b3x_GetIdCapacity( const b3IdPool* pool );
int b3x_GetIdBytes( const b3IdPool* pool );

// MARK: bitset.h

typedef struct b3BitSet
{
	uint64_t* bits;
	uint32_t blockCapacity;
	uint32_t blockCount;
} b3BitSet;

b3BitSet b3CreateBitSet( uint32_t bitCapacity );
void b3DestroyBitSet( b3BitSet* bitSet );
void b3SetBitCountAndClear( b3BitSet* bitSet, uint32_t bitCount );
void b3InPlaceUnion( b3BitSet* setA, const b3BitSet* setB );
void b3GrowBitSet( b3BitSet* bitSet, uint32_t blockCount );
int b3CountSetBits( b3BitSet* bitSet );

void b3x_SetBit( b3BitSet* bitSet, uint32_t bitIndex );
void b3x_SetBitGrow( b3BitSet* bitSet, uint32_t bitIndex );
void b3x_ClearBit( b3BitSet* bitSet, uint32_t bitIndex );
bool b3x_GetBit( const b3BitSet* bitSet, uint32_t bitIndex );
int b3x_GetBitSetBytes( b3BitSet* bitSet );

// MARK: block_allocator.h

#define B3_BLOCK_EXPONENT 8
#define B3_BLOCK_SIZE ( 1 << B3_BLOCK_EXPONENT )
#define B3_BLOCK_ALIGNMENT 16

typedef struct b3Block
{
	char* memory;
} b3Block;

typedef struct b3DynamicArray_b3Block
{
	struct b3Block* data;
	int count;
	int capacity;
} b3DynamicArray_b3Block;

typedef struct b3BlockAllocator
{
	b3DynamicArray_b3Block blocks;
	void* freeList;
	int elementSize;
	int nextIndex;
	int allocationCount;
} b3BlockAllocator;

b3BlockAllocator b3CreateBlockAllocator( int elementSize, int initialCount );
void b3DestroyBlockAllocator( b3BlockAllocator* allocator );
void* b3AllocateElement( b3BlockAllocator* allocator );
void b3FreeElement( b3BlockAllocator* allocator, void* element );

// MARK: table.h

typedef struct b3SetItem
{
	uint64_t key;
	uint32_t hash;
} b3SetItem;

typedef struct b3HashSet
{
	b3SetItem* items;
	uint32_t capacity;
	uint32_t count;
} b3HashSet;

b3HashSet b3CreateSet( int32_t capacity );
void b3DestroySet( b3HashSet* set );
void b3ClearSet( b3HashSet* set );
bool b3AddKey( b3HashSet* set, uint64_t key );
bool b3RemoveKey( b3HashSet* set, uint64_t key );
bool b3ContainsKey( const b3HashSet* set, uint64_t key );
bool b3ContainsHashedKey( const b3HashSet* set, uint64_t key, uint32_t hash );
int b3GetHashSetBytes( b3HashSet* set );

uint32_t b3x_KeyHash( uint64_t key );
uint64_t b3x_ShapePairKey( int s1, int s2, int c );

// MARK: name_cache.h

#define B3_NULL_NAME 0u

typedef struct b3NameEntry
{
	uint32_t hash;
	int length;
	char* name;
} b3NameEntry;

typedef struct b3DynamicArray_b3NameEntry
{
	struct b3NameEntry* data;
	int count;
	int capacity;
} b3DynamicArray_b3NameEntry;

typedef struct b3NameCache
{
	b3DynamicArray_b3NameEntry entries;
	void* map;
} b3NameCache;

// name_cache.c's b3NameMap: verstable's bucket and table structs for uint32_t keys and int values.
typedef struct b3NameMap_bucket
{
	uint32_t key;
	int val;
} b3NameMap_bucket;

typedef struct b3NameMap
{
	size_t key_count;
	size_t buckets_mask;
	b3NameMap_bucket* buckets;
	uint16_t* metadata;
} b3NameMap;

b3NameCache b3CreateNameCache( void );
void b3DestroyNameCache( b3NameCache* cache );
uint32_t b3AddName( b3NameCache* cache, const char* name );
const char* b3FindName( const b3NameCache* cache, uint32_t id );
void b3LoadName( b3NameCache* cache, uint32_t id, char* name, int length );
uint32_t b3Hash32( const void* data, size_t length );

const char* b3x_FindNameWithDefault( const b3NameCache* cache, uint32_t id, const char* def );

// MARK: arena_allocator.h

#define B3_MAX_STACK_ENTRIES 32

typedef struct b3StackEntry
{
	char* data;
	const char* name;
	int size;
	bool usedMalloc;
} b3StackEntry;

typedef struct b3Stack
{
	char* memory;
	int capacity;
	int index;

	int allocation;
	int maxAllocation;

	b3StackEntry entries[B3_MAX_STACK_ENTRIES];
	int entryCount;
} b3Stack;

b3Stack b3CreateStack( int capacity );
void b3DestroyStack( b3Stack* stack );
void* b3StackAlloc( b3Stack* stack, int size, const char* name );
void b3StackFree( b3Stack* stack, void* mem );
void b3GrowStack( b3Stack* stack );
int b3GetStackCapacity( b3Stack* stack );
int b3GetStackAllocation( b3Stack* stack );
int b3GetMaxStackAllocation( b3Stack* stack );

// MARK: parallel_for.h

typedef void b3ParallelForCallback( int startIndex, int endIndex, int workerIndex, void* context );

typedef struct b3ParallelForShared
{
	b3AtomicInt nextBlock;
	int blockCount;
	int blockSize;
	int itemCount;
	b3ParallelForCallback* callback;
	void* context;
} b3ParallelForShared;

typedef struct b3ParallelForTask
{
	b3ParallelForShared* shared;
	int workerIndex;
} b3ParallelForTask;

// b3StageParallelFor's blocks and tasks, with the tasks run in order on this thread, as the port runs
// them. Records each callback's (start, end, worker) into the arrays, up to capacity, and returns
// the callback count.
int b3x_RunParallelFor( int workerCount, int itemCount, int minRange, int* starts, int* ends, int* workers,
						int capacity );


// MARK: timer.c

// sizeof( b3Mutex ) and sizeof( b3Semaphore ) of timer.c, the bytes b3CreateMutex and b3CreateSemaphore
// allocate: its structs, copied for this platform.
int b3x_MutexByteCount( void );
int b3x_SemaphoreByteCount( void );
