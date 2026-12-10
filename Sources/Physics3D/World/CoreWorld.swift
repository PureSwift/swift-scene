//
//  CoreWorld.swift
//  Physics3D
//
//  The parts of Box3D's base.h, core.h and timer.c the world needs that the
//  collision code didn't: `B3_ENABLE_VALIDATION`, and the mutex and
//  semaphore. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The port runs single-threaded (as Platform.swift's atomics), so locking
//  a mutex and waiting on or signaling a semaphore do nothing. Creating one
//  still allocates, with `b3Alloc`, as many bytes as Box3D's own on the
//  platform (a `pthread_mutex_t`; a `sem_t`, or on Apple platforms a
//  dispatch semaphore and its count), so `b3GetByteCount` agrees with
//  Box3D's. Threads (`b3CreateThread`) aren't ported: tasks run inline.
//

// MARK: base.h

/// Box3D's `B3_ENABLE_VALIDATION`: off, as in Box3D's default build
/// (`BOX3D_VALIDATE` undefined). See `B3_VALIDATE`.
let B3_ENABLE_VALIDATION = false

// MARK: timer.c

/// Box3D's `b3Mutex`, opaque, as core.h declares it.
struct b3Mutex {}

/// `sizeof( b3Mutex )`: Box3D's wraps a `pthread_mutex_t` (a
/// `CRITICAL_SECTION` on Windows).
#if canImport(Darwin)
let b3MutexByteCount = 64
#elseif os(Linux) && arch(arm64)
let b3MutexByteCount = 48
#else
let b3MutexByteCount = 40
#endif

func b3CreateMutex() -> UnsafeMutablePointer<b3Mutex> {
    b3Alloc(b3MutexByteCount)!.bindMemory(to: b3Mutex.self, capacity: 1)
}

func b3DestroyMutex(_ m: UnsafeMutablePointer<b3Mutex>?) {
    b3Free(UnsafeMutableRawPointer(m), b3MutexByteCount)
}

@inline(__always)
func b3LockMutex(_ m: UnsafeMutablePointer<b3Mutex>?) {}

@inline(__always)
func b3UnlockMutex(_ m: UnsafeMutablePointer<b3Mutex>?) {}

/// Box3D's `b3Semaphore`, opaque, as core.h declares it.
struct b3Semaphore {}

/// `sizeof( b3Semaphore )`: a dispatch semaphore and its initial count on
/// Apple platforms, a `sem_t` elsewhere (a `HANDLE` on Windows).
#if canImport(Darwin)
let b3SemaphoreByteCount = 16
#elseif os(Windows)
let b3SemaphoreByteCount = 8
#else
let b3SemaphoreByteCount = 32
#endif

func b3CreateSemaphore(_ initCount: Int32) -> UnsafeMutablePointer<b3Semaphore> {
    b3Alloc(b3SemaphoreByteCount)!.bindMemory(to: b3Semaphore.self, capacity: 1)
}

func b3DestroySemaphore(_ s: UnsafeMutablePointer<b3Semaphore>?) {
    b3Free(UnsafeMutableRawPointer(s), b3SemaphoreByteCount)
}

@inline(__always)
func b3WaitSemaphore(_ s: UnsafeMutablePointer<b3Semaphore>?) {}

@inline(__always)
func b3SignalSemaphore(_ s: UnsafeMutablePointer<b3Semaphore>?) {}
