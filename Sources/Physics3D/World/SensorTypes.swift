//
//  SensorTypes.swift
//  Physics3D
//
//  The types of Box3D's sensor.h, laid out as C lays them out. The
//  functions of sensor.c come with it.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Used to track shapes that hit sensors using time of impact
struct b3SensorHit {
    var sensorId: Int32 = 0
    var visitorId: Int32 = 0
}

struct b3Visitor {
    var shapeId: Int32 = 0
    var generation: UInt16 = 0

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt16 = 0

    @inline(__always)
    init(shapeId: Int32 = 0, generation: UInt16 = 0) {
        self.shapeId = shapeId
        self.generation = generation
    }
}

struct b3Sensor {
    var hits = b3Array<b3Visitor>()
    var overlaps1 = b3Array<b3Visitor>()
    var overlaps2 = b3Array<b3Visitor>()
    var shapeId: Int32 = 0

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt32 = 0
}

struct b3SensorTaskContext {
    var eventBits = b3BitSet()
}
