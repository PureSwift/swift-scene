//
//  ParallelFor.swift
//  Physics3D
//
//  Box3D's parallel_for.h and parallel_for.c's parallel-for, run serially.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Box3D stages a parallel-for as up to `workerCount` tasks in the step's
//  current batch, which its scheduler runs later; each task claims blocks
//  until the range is drained. The port has no scheduler: tasks run inline,
//  one worker, so `b3RunParallelFor` divides the range into Box3D's blocks
//  and runs its tasks in order, at once. The first drains every block, as
//  worker 0, in order; the rest find none. The world's
//  `b3StageParallelFor( world, type, callback, itemCount, minRange,
//  context )` is `b3RunParallelFor` with the world's worker count and its
//  step context's `parallelFor`.
//
//  The step's task batch (parallel_for.c lines 15-89 and 119-174) is here
//  too: `b3ResetTaskBatch`, `b3AddTask`, `b3StageDeferredTask`,
//  `b3RunStepTask` and the staging `b3StageParallelFor`, which fill the step
//  context's `tasks` for the step driver to run (through the world's
//  enqueue function, which runs a task inline). The solver's stages add
//  their tasks this way, as Box3D's do.
//
//  `b3ParallelForCallback` is a `@convention(c)` function pointer, as
//  Types.swift's callbacks whose arguments C can represent are: one word,
//  so `b3ParallelForShared` is laid out as C's. It takes a global function
//  or a closure that captures nothing; pass state through the context.
//

// Callback invoked by a staged parallel-for to process a range of items. May be called
// multiple times per worker: work is divided into blocks that workers claim
// atomically, so a worker that finishes early picks up the next unclaimed
// block instead of sitting idle. workerIndex is the worker identity and is
// stable across all invocations from the same worker, so it is safe to use as
// an index into per-worker state (e.g. world->taskContexts.data + workerIndex).
typealias b3ParallelForCallback = @convention(c) (
    _ startIndex: Int32, _ endIndex: Int32, _ workerIndex: Int32, _ context: UnsafeMutableRawPointer?
) -> Void

struct b3ParallelForShared {
    var nextBlock: b3AtomicInt
    var blockCount: Int32
    var blockSize: Int32
    var itemCount: Int32
    var callback: b3ParallelForCallback?
    var context: UnsafeMutableRawPointer?

    @inline(__always)
    init() {
        nextBlock = b3AtomicInt()
        blockCount = 0
        blockSize = 0
        itemCount = 0
        callback = nil
        context = nil
    }
}

struct b3ParallelForTask {
    var shared: UnsafeMutablePointer<b3ParallelForShared>?
    var workerIndex: Int32

    @inline(__always)
    init(shared: UnsafeMutablePointer<b3ParallelForShared>? = nil, workerIndex: Int32 = 0) {
        self.shared = shared
        self.workerIndex = workerIndex
    }
}

/// A parallel-for task: `taskContext` is its `b3ParallelForTask`.
func b3ParallelForTrampoline(_ taskContext: UnsafeMutableRawPointer?) {
    let task = taskContext!.assumingMemoryBound(to: b3ParallelForTask.self)
    let shared = task.pointee.shared!
    let workerIndex = task.pointee.workerIndex
    let context = shared.pointee.context
    let callback = shared.pointee.callback!

    let blockCount = shared.pointee.blockCount
    let blockSize = shared.pointee.blockSize
    let itemCount = shared.pointee.itemCount

    while true {
        let blockIndex = b3AtomicFetchAddInt(&shared.pointee.nextBlock, 1)
        if blockIndex >= blockCount {
            break
        }

        let start = blockIndex * blockSize
        var end = start + blockSize
        if end > itemCount {
            end = itemCount
        }

        callback(start, end, workerIndex, context)
    }
}

/// `b3StageParallelFor` with its tasks run at once, in order: divide
/// [0, itemCount) into blocks and run up to `workerCount` tasks over them,
/// using `shared` and `tasks` (room for `B3_MAX_WORKERS`) as Box3D uses the
/// step context's. minRange is the minimum block size. Block size grows once
/// itemCount exceeds 32 * workerCount * minRange so block count stays
/// bounded.
func b3RunParallelFor(
    _ shared: UnsafeMutablePointer<b3ParallelForShared>, _ tasks: UnsafeMutablePointer<b3ParallelForTask>, _ workerCount: Int32,
    _ callback: b3ParallelForCallback, _ itemCount: Int32, _ minRange: Int32, _ context: UnsafeMutableRawPointer?
) {
    if itemCount <= 0 {
        return
    }

    B3_ASSERT(minRange > 0)

    B3_ASSERT(0 < workerCount && workerCount <= B3_MAX_WORKERS)

    // Target multiple blocks per worker to reduce thread stalls.
    // block size grows once items exceed maxBlockCount * minRange
    // so the block count stays bounded and per-block sync overhead stays low.
    // Benchmarking shows 32 is optimal for the convex pile benchmark and others.
    let blocksPerWorker: Int32 = 32
    let maxBlockCount = blocksPerWorker * workerCount

    let blockSize: Int32
    let blockCount: Int32
    if itemCount <= minRange * maxBlockCount {
        blockSize = minRange
        blockCount = (itemCount + blockSize - 1) / blockSize
    } else {
        blockSize = (itemCount + maxBlockCount - 1) / maxBlockCount
        blockCount = (itemCount + blockSize - 1) / blockSize
    }
    B3_ASSERT(blockCount >= 1)
    B3_ASSERT(blockSize * blockCount >= itemCount)

    // No point enqueueing more tasks than blocks.
    let taskCount = workerCount < blockCount ? workerCount : blockCount

    shared.pointee.blockCount = blockCount
    shared.pointee.blockSize = blockSize
    shared.pointee.itemCount = itemCount
    shared.pointee.callback = callback
    shared.pointee.context = context
    b3AtomicStoreInt(&shared.pointee.nextBlock, 0)

    for i in 0 ..< taskCount {
        let task = tasks + Int(i)
        task.pointee.shared = shared
        task.pointee.workerIndex = i
    }

    // The tasks, inline, in the order they were added.
    for i in 0 ..< taskCount {
        b3ParallelForTrampoline(UnsafeMutableRawPointer(tasks + Int(i)))
    }
}

// MARK: The step's task batch

/// A step task: `taskContext` is its `b3StepTask`. Runs the task, then
/// counts it done.
private func b3RunStepTask(_ taskContext: UnsafeMutableRawPointer?) {
    let task = taskContext!.assumingMemoryBound(to: b3StepTask.self)
    let stepContext = task.pointee.stepContext!

    task.pointee.fcn!(task.pointee.context)

    let index = task - b3StepTasks(stepContext)
    if b3StepContextTasks(stepContext)[index].deferred {
        if b3AtomicFetchAddInt(&stepContext.pointee.treePending, -1) == 1 && stepContext.pointee.signalSemaphores {
            b3SignalSemaphore(stepContext.pointee.treeSemaphore)
        }
    } else {
        if b3AtomicFetchAddInt(&stepContext.pointee.pendingCount, -1) == 1 && stepContext.pointee.signalSemaphores {
            b3SignalSemaphore(stepContext.pointee.batchSemaphore)
        }
    }
}

/// C's `stepContext->tasks`, as a pointer.
@inline(__always)
func b3StepContextTasks(_ stepContext: UnsafeMutablePointer<b3StepContext>) -> UnsafeMutablePointer<b3Task> {
    UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.tasks.storage)).assumingMemoryBound(to: b3Task.self)
}

/// C's `stepContext->stepTasks`, as a pointer.
@inline(__always)
private func b3StepTasks(_ stepContext: UnsafeMutablePointer<b3StepContext>) -> UnsafeMutablePointer<b3StepTask> {
    UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.stepTasks.storage)).assumingMemoryBound(to: b3StepTask.self)
}

func b3ResetTaskBatch(_ stepContext: UnsafeMutablePointer<b3StepContext>) {
    stepContext.pointee.batchTaskBase = 1
    stepContext.pointee.batchTaskCount = 0
    stepContext.pointee.joinTree = false
}

func b3AddTask(
    _ stepContext: UnsafeMutablePointer<b3StepContext>, _ type: b3TaskType, _ fcn: b3TaskCallback, _ context: UnsafeMutableRawPointer?
) {
    let index = stepContext.pointee.batchTaskBase + stepContext.pointee.batchTaskCount
    B3_ASSERT(1 <= index && index < B3_STEP_TASK_CAPACITY)

    let stepTask = b3StepTasks(stepContext) + Int(index)
    stepTask.pointee.fcn = fcn
    stepTask.pointee.context = context
    stepTask.pointee.stepContext = stepContext

    b3StepContextTasks(stepContext)[Int(index)] = b3Task(
        fcn: b3RunStepTask, context: UnsafeMutableRawPointer(stepTask), type: type, deferred: false
    )

    stepContext.pointee.batchTaskCount += 1
    stepContext.pointee.taskCount += 1
}

func b3StageDeferredTask(
    _ stepContext: UnsafeMutablePointer<b3StepContext>, _ type: b3TaskType, _ fcn: b3TaskCallback, _ context: UnsafeMutableRawPointer?
) {
    B3_ASSERT(stepContext.pointee.treeStaged == false)

    let stepTask = b3StepTasks(stepContext) + 0
    stepTask.pointee.fcn = fcn
    stepTask.pointee.context = context
    stepTask.pointee.stepContext = stepContext

    b3StepContextTasks(stepContext)[0] = b3Task(fcn: b3RunStepTask, context: UnsafeMutableRawPointer(stepTask), type: type, deferred: true)

    stepContext.pointee.treeStaged = true
    stepContext.pointee.taskCount += 1
    b3AtomicStoreInt(&stepContext.pointee.treePending, 1)
}

/// Divide [0, itemCount) into blocks and add up to world->workerCount tasks to the current
/// batch. Each task loops, atomically claiming the next unclaimed block until the range is
/// drained. minRange is the minimum block size. Block size grows once itemCount exceeds
/// 32 * workerCount * minRange so block count stays bounded.
func b3StageParallelFor(
    _ world: UnsafeMutablePointer<b3World>, _ type: b3TaskType, _ callback: b3ParallelForCallback, _ itemCount: Int32,
    _ minRange: Int32, _ context: UnsafeMutableRawPointer?
) {
    if itemCount <= 0 {
        return
    }

    B3_ASSERT(minRange > 0)

    let workerCount = world.pointee.workerCount
    B3_ASSERT(0 < workerCount && workerCount <= B3_MAX_WORKERS)

    // Target multiple blocks per worker to reduce thread stalls.
    // block size grows once items exceed maxBlockCount * minRange
    // so the block count stays bounded and per-block sync overhead stays low.
    // Benchmarking shows 32 is optimal for the convex pile benchmark and others.
    let blocksPerWorker: Int32 = 32
    let maxBlockCount = blocksPerWorker * workerCount

    let blockSize: Int32
    let blockCount: Int32
    if itemCount <= minRange * maxBlockCount {
        blockSize = minRange
        blockCount = (itemCount + blockSize - 1) / blockSize
    } else {
        blockSize = (itemCount + maxBlockCount - 1) / maxBlockCount
        blockCount = (itemCount + blockSize - 1) / blockSize
    }
    B3_ASSERT(blockCount >= 1)
    B3_ASSERT(blockSize * blockCount >= itemCount)

    // No point enqueueing more tasks than blocks.
    let taskCount = workerCount < blockCount ? workerCount : blockCount

    let stepContext = world.pointee.stepContext!
    let shared = b3Address(of: &stepContext.pointee.parallelFor)
    shared.pointee.blockCount = blockCount
    shared.pointee.blockSize = blockSize
    shared.pointee.itemCount = itemCount
    shared.pointee.callback = callback
    shared.pointee.context = context
    b3AtomicStoreInt(&shared.pointee.nextBlock, 0)

    let tasks = UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.parallelForTasks.storage))
        .assumingMemoryBound(to: b3ParallelForTask.self)
    for i in 0 ..< taskCount {
        let task = tasks + Int(i)
        task.pointee.shared = shared
        task.pointee.workerIndex = i
        b3AddTask(stepContext, type, b3ParallelForTrampoline, UnsafeMutableRawPointer(task))
    }
}
