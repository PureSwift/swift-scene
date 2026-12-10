//
//  Sensor.swift
//  Physics3D
//
//  Box3D's sensor.c: sensor overlaps and their begin and end events.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  C sorts a sensor's overlaps with qsort.h's `QSORT` comparing shape ids
//  only, which isn't a total order (two visitors can share a shape id), so
//  the port sorts with Hull2D.swift's `QSORT`, the same quicksort: equal
//  elements end up where C's do. The parallel-for runs its tasks at once,
//  one worker (ParallelFor.swift's `b3RunParallelFor`), as C's staged tasks
//  would run them in `b3BeginSensors`'s batch.
//

struct b3SensorQueryContext {
    var world: UnsafeMutablePointer<b3World>? = nil
    var taskContext: UnsafeMutablePointer<b3SensorTaskContext>? = nil
    var sensor: UnsafeMutablePointer<b3Sensor>? = nil
    var sensorShape: UnsafeMutablePointer<b3Shape>? = nil
    var transform = b3Transform()

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt32 = 0
}

private func b3OverlapSensor(
    _ sensorShape: UnsafeMutablePointer<b3Shape>, _ sensorTransform: b3Transform, _ visitorShape: UnsafeMutablePointer<b3Shape>,
    _ visitorTransform: b3Transform
) -> Bool {
    let type = sensorShape.pointee.type

    let proxy = b3MakeShapeProxy(visitorShape)

    // Get the visitor shape in the frame of the sensor
    let relativeTransform = b3InvMulTransforms(sensorTransform, visitorTransform)

    return withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: Int(B3_MAX_SHAPE_CAST_POINTS)) { localPointBuffer in
        let localPoints = localPointBuffer.baseAddress!
        var localProxy = b3ShapeProxy()

        localProxy.count = b3MinInt(proxy.count, B3_MAX_SHAPE_CAST_POINTS)
        for i in 0 ..< Int(localProxy.count) {
            localPoints[i] = b3TransformPoint(relativeTransform, proxy.points![i])
        }

        localProxy.points = UnsafePointer(localPoints)
        localProxy.radius = proxy.radius

        switch type {
        case b3_capsuleShape:
            return b3OverlapCapsule(sensorShape.pointee.capsule, b3Transform_identity, localProxy)

        case b3_compoundShape:
            return b3OverlapCompound(sensorShape.pointee.compound!, b3Transform_identity, localProxy)

        case b3_heightShape:
            return b3OverlapHeightField(sensorShape.pointee.heightField!, b3Transform_identity, localProxy)

        case b3_hullShape:
            return b3OverlapHull(sensorShape.pointee.hull!, b3Transform_identity, localProxy)

        case b3_meshShape:
            return b3OverlapMesh(sensorShape.pointee.mesh, b3Transform_identity, localProxy)

        case b3_sphereShape:
            return b3OverlapSphere(sensorShape.pointee.sphere, b3Transform_identity, localProxy)

        default:
            B3_ASSERT(false)
            return false
        }
    }
}

// Sensor shapes need to
// - detect begin and end overlap events
// - events must be reported in deterministic order
// - maintain an active list of overlaps for query

// Assumption
// - sensors don't detect shapes on the same body

// Algorithm
// Query all sensors for overlaps
// Check against previous overlaps

// Data structures
// Each sensor has an double buffered array of overlaps
// These overlaps use a shape reference with index and generation

private func b3SensorQueryCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    // B3_UNUSED( proxyId )

    let shapeId = Int32(truncatingIfNeeded: userData)

    let queryContext = context!.assumingMemoryBound(to: b3SensorQueryContext.self)
    let sensorShape = queryContext.pointee.sensorShape!
    let sensorShapeId = sensorShape.pointee.id

    if shapeId == sensorShapeId {
        return true
    }

    let world = queryContext.pointee.world!
    let otherShape = b3Array_Get(world.pointee.shapes, shapeId)

    // Visitors must be convex.
    if b3IsConvex(otherShape.pointee.type) == false {
        return true
    }

    // Are sensor events enabled on the other shape?
    if (UInt32(otherShape.pointee.flags) & b3_enableSensorEvents.rawValue) == 0 {
        return true
    }

    // Skip shapes on the same body
    if otherShape.pointee.bodyId == sensorShape.pointee.bodyId {
        return true
    }

    // Check filter
    if b3ShouldShapesCollide(sensorShape.pointee.filter, otherShape.pointee.filter) == false {
        return true
    }

    // Custom user filter
    if (UInt32(sensorShape.pointee.flags) & b3_enableCustomFiltering.rawValue) != 0
        || (UInt32(otherShape.pointee.flags) & b3_enableCustomFiltering.rawValue) != 0
    {
        if let customFilterFcn = queryContext.pointee.world!.pointee.customFilterFcn {
            let idA = b3ShapeId(index1: sensorShapeId + 1, world0: world.pointee.worldId, generation: sensorShape.pointee.generation)
            let idB = b3ShapeId(index1: shapeId + 1, world0: world.pointee.worldId, generation: otherShape.pointee.generation)
            let shouldCollide = customFilterFcn(idA, idB, queryContext.pointee.world!.pointee.customFilterContext)
            if shouldCollide == false {
                return true
            }
        }
    }

    let otherTransform = b3ToRelativeTransform(b3GetBodyTransform(world, otherShape.pointee.bodyId), b3Pos_zero)

    let overlap = b3OverlapSensor(sensorShape, queryContext.pointee.transform, otherShape, otherTransform)
    if overlap == false {
        return true
    }

    // Record the overlap
    let sensor = queryContext.pointee.sensor!
    let shapeRef = b3Array_Emplace(&sensor.pointee.overlaps2)
    shapeRef.pointee.shapeId = shapeId
    shapeRef.pointee.generation = otherShape.pointee.generation

    return true
}

private func b3SensorTask(_ startIndex: Int32, _ endIndex: Int32, _ workerIndex: Int32, _ context: UnsafeMutableRawPointer?) {
    let world = context!.assumingMemoryBound(to: b3World.self)
    B3_ASSERT(workerIndex < world.pointee.workerCount)
    let taskContext = world.pointee.sensorTaskContexts.data! + Int(workerIndex)

    B3_ASSERT(startIndex < endIndex)

    for sensorIndex in startIndex ..< endIndex {
        let sensor = b3Array_Get(world.pointee.sensors, sensorIndex)
        let sensorShape = b3Array_Get(world.pointee.shapes, sensor.pointee.shapeId)

        // Swap overlap arrays
        let temp = sensor.pointee.overlaps1
        sensor.pointee.overlaps1 = sensor.pointee.overlaps2
        sensor.pointee.overlaps2 = temp
        b3Array_Clear(&sensor.pointee.overlaps2)

        // Append sensor hits
        b3Array_Append(&sensor.pointee.overlaps2, sensor.pointee.hits.data, sensor.pointee.hits.count)

        // Clear the hits
        b3Array_Clear(&sensor.pointee.hits)

        let body = b3Array_Get(world.pointee.bodies, sensorShape.pointee.bodyId)
        if body.pointee.setIndex == b3_disabledSet || (UInt32(sensorShape.pointee.flags) & b3_enableSensorEvents.rawValue) == 0 {
            if sensor.pointee.overlaps1.count != 0 {
                // This sensor is dropping all overlaps because it has been disabled.
                b3SetBit(&taskContext.pointee.eventBits, sensorIndex)
            }
            continue
        }

        let transform = b3ToRelativeTransform(b3GetBodyTransformQuick(world, body), b3Pos_zero)

        var queryContext = b3SensorQueryContext()
        queryContext.world = world
        queryContext.taskContext = taskContext
        queryContext.sensor = sensor
        queryContext.sensorShape = sensorShape
        queryContext.transform = transform

        B3_ASSERT(sensorShape.pointee.sensorIndex == sensorIndex)
        let queryBounds = sensorShape.pointee.aabb

        // Query all trees
        withUnsafeMutablePointer(to: &queryContext) { queryContext in
            let rawContext = UnsafeMutableRawPointer(queryContext)
            let maskBits = sensorShape.pointee.filter.maskBits
            let trees = world.pointee.broadPhase.trees
            _ = b3DynamicTree_Query(trees[0], queryBounds, maskBits, false) { b3SensorQueryCallback($0, $1, rawContext) }
            _ = b3DynamicTree_Query(trees[1], queryBounds, maskBits, false) { b3SensorQueryCallback($0, $1, rawContext) }
            _ = b3DynamicTree_Query(trees[2], queryBounds, maskBits, false) { b3SensorQueryCallback($0, $1, rawContext) }
        }

        // Sort the overlaps to enable finding begin and end events.
        do {
            let visitors = sensor.pointee.overlaps2.data
            QSORT(
                Int(sensor.pointee.overlaps2.count),
                { i, j in visitors![i].shapeId < visitors![j].shapeId },
                { i, j in
                    let tmp = visitors![i]
                    visitors![i] = visitors![j]
                    visitors![j] = tmp
                }
            )
        }

        // Remove duplicates from overlaps2 (sorted). Duplicates are possible due to the hit events appended earlier.
        var uniqueCount: Int32 = 0
        let overlapCount = sensor.pointee.overlaps2.count
        let overlapData = sensor.pointee.overlaps2.data
        for i in 0 ..< Int(overlapCount) {
            if uniqueCount == 0 || overlapData![i].shapeId != overlapData![Int(uniqueCount) - 1].shapeId {
                overlapData![Int(uniqueCount)] = overlapData![i]
                uniqueCount += 1
            }
        }
        sensor.pointee.overlaps2.count = uniqueCount

        let count1 = sensor.pointee.overlaps1.count
        let count2 = sensor.pointee.overlaps2.count
        if count1 != count2 {
            // something changed
            b3SetBit(&taskContext.pointee.eventBits, sensorIndex)
        } else {
            for i in 0 ..< Int(count1) {
                let s1 = sensor.pointee.overlaps1.data! + i
                let s2 = sensor.pointee.overlaps2.data! + i

                if s1.pointee.shapeId != s2.pointee.shapeId || s1.pointee.generation != s2.pointee.generation {
                    // something changed
                    b3SetBit(&taskContext.pointee.eventBits, sensorIndex)
                    break
                }
            }
        }
    }
}

func b3BeginSensors(_ world: UnsafeMutablePointer<b3World>) {
    let sensorCount = world.pointee.sensors.count
    if sensorCount == 0 {
        return
    }

    B3_ASSERT(world.pointee.workerCount > 0)

    for i in 0 ..< Int(world.pointee.workerCount) {
        b3SetBitCountAndClear(&world.pointee.sensorTaskContexts.data![i].eventBits, sensorCount)
    }

    // Parallel-for sensors overlaps
    // C: b3StageParallelFor( world, b3_taskSensors, b3SensorTask, sensorCount, minRange, world ), run at once.
    let minRange: Int32 = 16
    let stepContext = world.pointee.stepContext!
    let tasks = UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.parallelForTasks.storage))
        .assumingMemoryBound(to: b3ParallelForTask.self)
    b3RunParallelFor(
        b3Address(of: &stepContext.pointee.parallelFor), tasks, world.pointee.workerCount, b3SensorTask, sensorCount, minRange,
        UnsafeMutableRawPointer(world)
    )
}

/// C's `&world->sensorEndEvents[world->endEventArrayIndex]`.
@inline(__always)
private func b3GetSensorEndEvents(_ world: UnsafeMutablePointer<b3World>) -> UnsafeMutablePointer<b3Array<b3SensorEndTouchEvent>> {
    UnsafeMutableRawPointer(b3Address(of: &world.pointee.sensorEndEvents.storage))
        .assumingMemoryBound(to: b3Array<b3SensorEndTouchEvent>.self) + Int(world.pointee.endEventArrayIndex)
}

func b3EndSensors(_ world: UnsafeMutablePointer<b3World>) {
    let sensorCount = world.pointee.sensors.count
    if sensorCount == 0 {
        return
    }

    let bitSet = b3Address(of: &world.pointee.sensorTaskContexts.data![0].eventBits)
    for i in 1 ..< Int(max(world.pointee.workerCount, 1)) {
        b3InPlaceUnion(&bitSet.pointee, world.pointee.sensorTaskContexts.data![i].eventBits)
    }

    // Iterate sensors bits and publish events
    // Process sensor state changes. Iterate over set bits
    let bits = bitSet.pointee.bits
    let blockCount = bitSet.pointee.blockCount

    for k in 0 ..< blockCount {
        var word = bits![Int(k)]
        while word != 0 {
            let ctz = b3CTZ64(word)
            let sensorIndex = Int32(64 * k + ctz)

            let sensor = b3Array_Get(world.pointee.sensors, sensorIndex)
            let sensorShape = b3Array_Get(world.pointee.shapes, sensor.pointee.shapeId)
            let sensorId = b3ShapeId(index1: sensor.pointee.shapeId + 1, world0: world.pointee.worldId, generation: sensorShape.pointee.generation)

            let count1 = sensor.pointee.overlaps1.count
            let count2 = sensor.pointee.overlaps2.count
            let refs1 = sensor.pointee.overlaps1.data
            let refs2 = sensor.pointee.overlaps2.data

            // overlaps1 can have overlaps that end
            // overlaps2 can have overlaps that begin
            var index1: Int32 = 0
            var index2: Int32 = 0
            while index1 < count1 && index2 < count2 {
                let r1 = refs1! + Int(index1)
                let r2 = refs2! + Int(index2)
                if r1.pointee.shapeId == r2.pointee.shapeId {
                    if r1.pointee.generation < r2.pointee.generation {
                        // end
                        let visitorId = b3ShapeId(index1: r1.pointee.shapeId + 1, world0: world.pointee.worldId, generation: r1.pointee.generation)
                        let event = b3SensorEndTouchEvent(sensorShapeId: sensorId, visitorShapeId: visitorId)
                        b3Array_Push(&b3GetSensorEndEvents(world).pointee, event)
                        index1 += 1
                    } else if r1.pointee.generation > r2.pointee.generation {
                        // begin
                        let visitorId = b3ShapeId(index1: r2.pointee.shapeId + 1, world0: world.pointee.worldId, generation: r2.pointee.generation)
                        let event = b3SensorBeginTouchEvent(sensorShapeId: sensorId, visitorShapeId: visitorId)
                        b3Array_Push(&world.pointee.sensorBeginEvents, event)
                        index2 += 1
                    } else {
                        // persisted
                        index1 += 1
                        index2 += 1
                    }
                } else if r1.pointee.shapeId < r2.pointee.shapeId {
                    // end
                    let visitorId = b3ShapeId(index1: r1.pointee.shapeId + 1, world0: world.pointee.worldId, generation: r1.pointee.generation)
                    let event = b3SensorEndTouchEvent(sensorShapeId: sensorId, visitorShapeId: visitorId)
                    b3Array_Push(&b3GetSensorEndEvents(world).pointee, event)
                    index1 += 1
                } else {
                    // begin
                    let visitorId = b3ShapeId(index1: r2.pointee.shapeId + 1, world0: world.pointee.worldId, generation: r2.pointee.generation)
                    let event = b3SensorBeginTouchEvent(sensorShapeId: sensorId, visitorShapeId: visitorId)
                    b3Array_Push(&world.pointee.sensorBeginEvents, event)
                    index2 += 1
                }
            }

            while index1 < count1 {
                // end
                let r1 = refs1! + Int(index1)
                let visitorId = b3ShapeId(index1: r1.pointee.shapeId + 1, world0: world.pointee.worldId, generation: r1.pointee.generation)
                let event = b3SensorEndTouchEvent(sensorShapeId: sensorId, visitorShapeId: visitorId)
                b3Array_Push(&b3GetSensorEndEvents(world).pointee, event)
                index1 += 1
            }

            while index2 < count2 {
                // begin
                let r2 = refs2! + Int(index2)
                let visitorId = b3ShapeId(index1: r2.pointee.shapeId + 1, world0: world.pointee.worldId, generation: r2.pointee.generation)
                let event = b3SensorBeginTouchEvent(sensorShapeId: sensorId, visitorShapeId: visitorId)
                b3Array_Push(&world.pointee.sensorBeginEvents, event)
                index2 += 1
            }

            // Clear the smallest set bit
            word = word & (word - 1)
        }
    }
}

func b3DestroySensor(_ world: UnsafeMutablePointer<b3World>, _ sensorShape: UnsafeMutablePointer<b3Shape>) {
    let sensor = b3Array_Get(world.pointee.sensors, sensorShape.pointee.sensorIndex)
    for i in 0 ..< Int(sensor.pointee.overlaps2.count) {
        let ref = sensor.pointee.overlaps2.data! + i
        let event = b3SensorEndTouchEvent(
            sensorShapeId: b3ShapeId(
                index1: sensorShape.pointee.id + 1,
                world0: world.pointee.worldId,
                generation: sensorShape.pointee.generation
            ),
            visitorShapeId: b3ShapeId(
                index1: ref.pointee.shapeId + 1,
                world0: world.pointee.worldId,
                generation: ref.pointee.generation
            )
        )

        b3Array_Push(&b3GetSensorEndEvents(world).pointee, event)
    }

    // Destroy sensor
    b3Array_Destroy(&sensor.pointee.hits)
    b3Array_Destroy(&sensor.pointee.overlaps1)
    b3Array_Destroy(&sensor.pointee.overlaps2)

    let movedIndex = b3Array_RemoveSwap(&world.pointee.sensors, sensorShape.pointee.sensorIndex)
    if movedIndex != B3_NULL_INDEX {
        // Fixup moved sensor
        let movedSensor = b3Array_Get(world.pointee.sensors, sensorShape.pointee.sensorIndex)
        let otherSensorShape = b3Array_Get(world.pointee.shapes, movedSensor.pointee.shapeId)
        otherSensorShape.pointee.sensorIndex = sensorShape.pointee.sensorIndex
    }
}
