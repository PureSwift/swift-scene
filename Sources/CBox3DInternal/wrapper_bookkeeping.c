// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// The static inline functions of Box3D's src/id_pool.h, src/bitset.h, src/table.h and
// src/name_cache.h, copied here unchanged, each with an extern b3x_<name> wrapper for
// Physics3DTests; and parallel_for.c's b3StageParallelFor and b3ParallelForTrampoline, with the
// staged tasks run in order on this thread. The types are in include/bookkeeping_internal.h. Built
// as Box3D builds, with its asserts off.

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "bookkeeping_internal.h"

#include <stddef.h>

_Static_assert( 2 * B3_SHAPE_POWER + B3_CHILD_POWER == 64, "compound power" );

// MARK: id_pool.h

static inline int b3GetIdCount( const b3IdPool* pool )
{
	return pool->nextIndex - pool->freeArray.count;
}

static inline int b3GetIdCapacity( const b3IdPool* pool )
{
	return pool->nextIndex;
}

static inline int b3GetIdBytes( const b3IdPool* pool )
{
	// b3Array_ByteCount
	return (int)( pool->freeArray.capacity * sizeof( *pool->freeArray.data ) );
}

int b3x_GetIdCount( const b3IdPool* pool )
{
	return b3GetIdCount( pool );
}

int b3x_GetIdCapacity( const b3IdPool* pool )
{
	return b3GetIdCapacity( pool );
}

int b3x_GetIdBytes( const b3IdPool* pool )
{
	return b3GetIdBytes( pool );
}

// MARK: bitset.h

static inline void b3SetBit( b3BitSet* bitSet, uint32_t bitIndex )
{
	uint32_t blockIndex = bitIndex / 64;
	B3_ASSERT( blockIndex < bitSet->blockCount );
	bitSet->bits[blockIndex] |= ( (uint64_t)1 << bitIndex % 64 );
}

static inline void b3SetBitGrow( b3BitSet* bitSet, uint32_t bitIndex )
{
	uint32_t blockIndex = bitIndex / 64;
	if ( blockIndex >= bitSet->blockCount )
	{
		b3GrowBitSet( bitSet, blockIndex + 1 );
	}
	bitSet->bits[blockIndex] |= ( (uint64_t)1 << bitIndex % 64 );
}

static inline void b3ClearBit( b3BitSet* bitSet, uint32_t bitIndex )
{
	uint32_t blockIndex = bitIndex / 64;
	if ( blockIndex >= bitSet->blockCount )
	{
		return;
	}
	bitSet->bits[blockIndex] &= ~( (uint64_t)1 << bitIndex % 64 );
}

static inline bool b3GetBit( const b3BitSet* bitSet, uint32_t bitIndex )
{
	uint32_t blockIndex = bitIndex / 64;
	if ( blockIndex >= bitSet->blockCount )
	{
		return false;
	}
	return ( bitSet->bits[blockIndex] & ( (uint64_t)1 << bitIndex % 64 ) ) != 0;
}

static inline int b3GetBitSetBytes( b3BitSet* bitSet )
{
	return bitSet->blockCapacity * sizeof( uint64_t );
}

void b3x_SetBit( b3BitSet* bitSet, uint32_t bitIndex )
{
	b3SetBit( bitSet, bitIndex );
}

void b3x_SetBitGrow( b3BitSet* bitSet, uint32_t bitIndex )
{
	b3SetBitGrow( bitSet, bitIndex );
}

void b3x_ClearBit( b3BitSet* bitSet, uint32_t bitIndex )
{
	b3ClearBit( bitSet, bitIndex );
}

bool b3x_GetBit( const b3BitSet* bitSet, uint32_t bitIndex )
{
	return b3GetBit( bitSet, bitIndex );
}

int b3x_GetBitSetBytes( b3BitSet* bitSet )
{
	return b3GetBitSetBytes( bitSet );
}

// MARK: table.h

static inline uint32_t b3KeyHash( uint64_t key )
{
	uint64_t h = key;
	h ^= h >> 33;
	h *= 0xff51afd7ed558ccdL;
	h ^= h >> 33;
	h *= 0xc4ceb9fe1a85ec53L;
	h ^= h >> 33;

	return (uint32_t)h;
}

#define B3_SHAPE_MASK ( B3_MAX_SHAPES - 1 )
#define B3_CHILD_MASK ( B3_MAX_CHILD_SHAPES - 1 )

static inline uint64_t b3ShapePairKey( int s1, int s2, int c )
{
	if (s1 < s2)
	{
		return ( (uint64_t)( B3_SHAPE_MASK & s1 ) << ( 64 - B3_SHAPE_POWER ) ) |
			   ( (uint64_t)( B3_SHAPE_MASK & s2 ) << ( 64 - 2 * B3_SHAPE_POWER ) ) | ( (uint64_t)( B3_CHILD_MASK & c ) );
	}

	return ( (uint64_t)( B3_SHAPE_MASK & s2 ) << ( 64 - B3_SHAPE_POWER ) ) |
		   ( (uint64_t)( B3_SHAPE_MASK & s1 ) << ( 64 - 2 * B3_SHAPE_POWER ) ) |
		   ( (uint64_t)( B3_CHILD_MASK & c ) );
}

uint32_t b3x_KeyHash( uint64_t key )
{
	return b3KeyHash( key );
}

uint64_t b3x_ShapePairKey( int s1, int s2, int c )
{
	return b3ShapePairKey( s1, s2, c );
}

// MARK: name_cache.h

static inline const char* b3FindNameWithDefault( const b3NameCache* cache, uint32_t id, const char* def )
{
	const char* name = b3FindName( cache, id );
	return name == NULL ? def : name;
}

const char* b3x_FindNameWithDefault( const b3NameCache* cache, uint32_t id, const char* def )
{
	return b3FindNameWithDefault( cache, id, def );
}

// MARK: parallel_for.c

typedef struct b3x_RecordContext
{
	int* starts;
	int* ends;
	int* workers;
	int capacity;
	int count;
} b3x_RecordContext;

static void b3x_RecordCallback( int startIndex, int endIndex, int workerIndex, void* context )
{
	b3x_RecordContext* record = context;
	if ( record->count < record->capacity )
	{
		record->starts[record->count] = startIndex;
		record->ends[record->count] = endIndex;
		record->workers[record->count] = workerIndex;
	}
	record->count += 1;
}

// platform.h's b3AtomicFetchAddInt, on one thread.
static int b3x_FetchAddInt( b3AtomicInt* a, int increment )
{
	int old = a->value;
	a->value = old + increment;
	return old;
}

static void b3ParallelForTrampoline( void* taskContext )
{
	b3ParallelForTask* task = (b3ParallelForTask*)taskContext;
	b3ParallelForShared* shared = task->shared;
	int workerIndex = task->workerIndex;
	void* context = shared->context;
	b3ParallelForCallback* callback = shared->callback;

	int blockCount = shared->blockCount;
	int blockSize = shared->blockSize;
	int itemCount = shared->itemCount;

	for ( ;; )
	{
		int blockIndex = b3x_FetchAddInt( &shared->nextBlock, 1 );
		if ( blockIndex >= blockCount )
		{
			break;
		}

		int start = blockIndex * blockSize;
		int end = start + blockSize;
		if ( end > itemCount )
		{
			end = itemCount;
		}

		callback( start, end, workerIndex, context );
	}
}

int b3x_RunParallelFor( int workerCount, int itemCount, int minRange, int* starts, int* ends, int* workers,
						int capacity )
{
	b3x_RecordContext record = { starts, ends, workers, capacity, 0 };
	b3ParallelForCallback* callback = b3x_RecordCallback;
	void* context = &record;

	if ( itemCount <= 0 )
	{
		return 0;
	}

	int blocksPerWorker = 32;
	int maxBlockCount = blocksPerWorker * workerCount;

	int blockSize;
	int blockCount;
	if ( itemCount <= minRange * maxBlockCount )
	{
		blockSize = minRange;
		blockCount = ( itemCount + blockSize - 1 ) / blockSize;
	}
	else
	{
		blockSize = ( itemCount + maxBlockCount - 1 ) / maxBlockCount;
		blockCount = ( itemCount + blockSize - 1 ) / blockSize;
	}

	// No point enqueueing more tasks than blocks.
	int taskCount = workerCount < blockCount ? workerCount : blockCount;

	b3ParallelForShared sharedStorage = { 0 };
	b3ParallelForShared* shared = &sharedStorage;
	shared->blockCount = blockCount;
	shared->blockSize = blockSize;
	shared->itemCount = itemCount;
	shared->callback = callback;
	shared->context = context;
	shared->nextBlock.value = 0;

	b3ParallelForTask tasks[B3_MAX_WORKERS];
	for ( int i = 0; i < taskCount; ++i )
	{
		b3ParallelForTask* task = tasks + i;
		task->shared = shared;
		task->workerIndex = i;
	}

	// The batch's tasks, in the order they were added.
	for ( int i = 0; i < taskCount; ++i )
	{
		b3ParallelForTrampoline( tasks + i );
	}

	return record.count;
}

// MARK: timer.c

#if defined( _WIN32 )

int b3x_MutexByteCount( void )
{
	return 40; // CRITICAL_SECTION on 64-bit Windows
}

int b3x_SemaphoreByteCount( void )
{
	return (int)sizeof( void* ); // HANDLE
}

#else

#include <pthread.h>

typedef struct b3x_Mutex
{
	pthread_mutex_t mtx;
} b3x_Mutex;

int b3x_MutexByteCount( void )
{
	return (int)sizeof( b3x_Mutex );
}

#if defined( __APPLE__ )

#include <dispatch/dispatch.h>

typedef struct b3x_Semaphore
{
	dispatch_semaphore_t semaphore;
	int initialCount;
} b3x_Semaphore;

#else

#include <semaphore.h>

typedef struct b3x_Semaphore
{
	sem_t semaphore;
} b3x_Semaphore;

#endif

int b3x_SemaphoreByteCount( void )
{
	return (int)sizeof( b3x_Semaphore );
}

#endif
