// QD3DGeometry.h: NURB curves and patches.
//
// Their data crosses as GeometryAPI.swift's does: `GetData` allocates the arrays it hands out and adds a reference
// to the attribute set; `EmptyData` frees the arrays, gives up the reference and zeroes the struct. A curve has
// `numPoints + order` knots; a patch has `numColumns + uOrder` u knots and `numRows + vOrder` v knots, its control
// points row by row.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - NURB curve

private func nurbCurve(_ data: TQ3NURBCurveData) throws(Q3Error) -> (Q3NURBCurveData, Q3AttributeSet?) {
    (Q3NURBCurveData(order: Int(data.order), controlPoints: elements(data.controlPoints, data.numPoints).map(\.q3),
                     knots: Array(elements(data.knots, data.numPoints + data.order))),
     try setObject(data.curveAttributeSet))
}

@c @implementation
public func Q3NURBCurve_New(_ curveData: UnsafePointer<TQ3NURBCurveData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try nurbCurve(curveData.pointee) }
}

@c @implementation
public func Q3NURBCurve_Submit(_ curveData: UnsafePointer<TQ3NURBCurveData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try nurbCurve(curveData.pointee) }
}

@c @implementation
public func Q3NURBCurve_SetData(_ curve: TQ3GeometryObject, _ nurbCurveData: UnsafePointer<TQ3NURBCurveData>) -> TQ3Status {
    setData(curve) { () throws(Q3Error) in try nurbCurve(nurbCurveData.pointee) }
}

@c @implementation
public func Q3NURBCurve_GetData(_ curve: TQ3GeometryObject, _ nurbCurveData: UnsafeMutablePointer<TQ3NURBCurveData>) -> TQ3Status {
    getData(curve, Q3NURBCurveData.self) { data, set in
        nurbCurveData.pointee = TQ3NURBCurveData(
            order: TQ3Uns32(data.order), numPoints: TQ3Uns32(data.controlPoints.count),
            controlPoints: allocate(data.controlPoints.map(TQ3RationalPoint4D.init)), knots: allocate(data.knots),
            curveAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3NURBCurve_EmptyData(_ nurbCurveData: UnsafeMutablePointer<TQ3NURBCurveData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    free(nurbCurveData.pointee.controlPoints)
    free(nurbCurveData.pointee.knots)
    dispose(nurbCurveData.pointee.curveAttributeSet)
    zero(nurbCurveData)
    return kQ3Success
}

@c @implementation
public func Q3NURBCurve_SetControlPoint(_ curve: TQ3GeometryObject, _ pointIndex: TQ3Uns32,
                                        _ point4D: UnsafePointer<TQ3RationalPoint4D>) -> TQ3Status {
    change(curve, Q3NURBCurveData.self) { data throws(Q3Error) in
        data.controlPoints[try checked(pointIndex, below: data.controlPoints.count)] = point4D.pointee.q3
    }
}

@c @implementation
public func Q3NURBCurve_GetControlPoint(_ curve: TQ3GeometryObject, _ pointIndex: TQ3Uns32,
                                        _ point4D: UnsafeMutablePointer<TQ3RationalPoint4D>) -> TQ3Status {
    read(curve, Q3NURBCurveData.self) { data throws(Q3Error) in
        point4D.pointee = TQ3RationalPoint4D(data.controlPoints[try checked(pointIndex, below: data.controlPoints.count)])
    }
}

@c @implementation
public func Q3NURBCurve_SetKnot(_ curve: TQ3GeometryObject, _ knotIndex: TQ3Uns32, _ knotValue: Float) -> TQ3Status {
    change(curve, Q3NURBCurveData.self) { data throws(Q3Error) in
        data.knots[try checked(knotIndex, below: data.knots.count)] = knotValue
    }
}

@c @implementation
public func Q3NURBCurve_GetKnot(_ curve: TQ3GeometryObject, _ knotIndex: TQ3Uns32,
                                _ knotValue: UnsafeMutablePointer<Float>) -> TQ3Status {
    read(curve, Q3NURBCurveData.self) { data throws(Q3Error) in
        knotValue.pointee = data.knots[try checked(knotIndex, below: data.knots.count)]
    }
}

// MARK: - NURB patch

private func nurbPatch(_ data: TQ3NURBPatchData) throws(Q3Error) -> (Q3NURBPatchData, Q3AttributeSet?) {
    let loops = elements(data.trimLoops, data.numTrimLoops).map { loop in
        elements(loop.trimCurves, loop.numTrimCurves).map { curve in
            Q3NURBPatchTrimCurve(order: Int(curve.order), controlPoints: elements(curve.controlPoints, curve.numPoints).map(\.q3),
                                 knots: Array(elements(curve.knots, curve.numPoints + curve.order)))
        }
    }
    let patch = Q3NURBPatchData(
        uOrder: Int(data.uOrder), vOrder: Int(data.vOrder), numRows: Int(data.numRows), numColumns: Int(data.numColumns),
        controlPoints: elements(data.controlPoints, data.numRows * data.numColumns).map(\.q3),
        uKnots: Array(elements(data.uKnots, data.numColumns + data.uOrder)),
        vKnots: Array(elements(data.vKnots, data.numRows + data.vOrder)), trimLoops: loops)
    return (patch, try setObject(data.patchAttributeSet))
}

/// The control point at a row and column: `kQ3ErrorParameterOutOfRange` for one the patch doesn't have.
private func patchPoint(_ data: Q3NURBPatchData, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32) throws(Q3Error) -> Int {
    let point = try checked(rowIndex, below: data.numRows) * data.numColumns + checked(columnIndex, below: data.numColumns)
    guard point < data.controlPoints.count else { throw .parameterOutOfRange }
    return point
}

@c @implementation
public func Q3NURBPatch_New(_ nurbPatchData: UnsafePointer<TQ3NURBPatchData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try nurbPatch(nurbPatchData.pointee) }
}

@c @implementation
public func Q3NURBPatch_Submit(_ nurbPatchData: UnsafePointer<TQ3NURBPatchData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try nurbPatch(nurbPatchData.pointee) }
}

@c @implementation
public func Q3NURBPatch_SetData(_ nurbPatch: TQ3GeometryObject,
                                _ nurbPatchData: UnsafePointer<TQ3NURBPatchData>) -> TQ3Status {
    setData(nurbPatch) { () throws(Q3Error) in try SceneQuickDraw3DABI.nurbPatch(nurbPatchData.pointee) }
}

@c @implementation
public func Q3NURBPatch_GetData(_ nurbPatch: TQ3GeometryObject,
                                _ nurbPatchData: UnsafeMutablePointer<TQ3NURBPatchData>) -> TQ3Status {
    getData(nurbPatch, Q3NURBPatchData.self) { data, set in
        let loops = data.trimLoops.map { loop in
            TQ3NURBPatchTrimLoopData(numTrimCurves: TQ3Uns32(loop.count), trimCurves: allocate(loop.map { curve in
                TQ3NURBPatchTrimCurveData(order: TQ3Uns32(curve.order), numPoints: TQ3Uns32(curve.controlPoints.count),
                                          controlPoints: allocate(curve.controlPoints.map(TQ3RationalPoint3D.init)),
                                          knots: allocate(curve.knots))
            }))
        }
        nurbPatchData.pointee = TQ3NURBPatchData(
            uOrder: TQ3Uns32(data.uOrder), vOrder: TQ3Uns32(data.vOrder),
            numRows: TQ3Uns32(data.numRows), numColumns: TQ3Uns32(data.numColumns),
            controlPoints: allocate(data.controlPoints.map(TQ3RationalPoint4D.init)),
            uKnots: allocate(data.uKnots), vKnots: allocate(data.vKnots),
            numTrimLoops: TQ3Uns32(loops.count), trimLoops: allocateIfAny(loops), patchAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3NURBPatch_EmptyData(_ nurbPatchData: UnsafeMutablePointer<TQ3NURBPatchData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let data = nurbPatchData.pointee
    free(data.controlPoints)
    free(data.uKnots)
    free(data.vKnots)
    if let loops = data.trimLoops {
        for loop in elements(loops, data.numTrimLoops) {
            if unsafeBitCast(loop.trimCurves, to: UInt.self) != 0 {
                for curve in elements(loop.trimCurves, loop.numTrimCurves) {
                    free(curve.controlPoints)
                    free(curve.knots)
                }
            }
            free(loop.trimCurves)
        }
        loops.deallocate()
    }
    dispose(data.patchAttributeSet)
    zero(nurbPatchData)
    return kQ3Success
}

@c @implementation
public func Q3NURBPatch_SetControlPoint(_ nurbPatch: TQ3GeometryObject, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32,
                                        _ point4D: UnsafePointer<TQ3RationalPoint4D>) -> TQ3Status {
    change(nurbPatch, Q3NURBPatchData.self) { data throws(Q3Error) in
        data.controlPoints[try patchPoint(data, rowIndex, columnIndex)] = point4D.pointee.q3
    }
}

@c @implementation
public func Q3NURBPatch_GetControlPoint(_ nurbPatch: TQ3GeometryObject, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32,
                                        _ point4D: UnsafeMutablePointer<TQ3RationalPoint4D>) -> TQ3Status {
    read(nurbPatch, Q3NURBPatchData.self) { data throws(Q3Error) in
        point4D.pointee = TQ3RationalPoint4D(data.controlPoints[try patchPoint(data, rowIndex, columnIndex)])
    }
}

@c @implementation
public func Q3NURBPatch_SetUKnot(_ nurbPatch: TQ3GeometryObject, _ knotIndex: TQ3Uns32, _ knotValue: Float) -> TQ3Status {
    change(nurbPatch, Q3NURBPatchData.self) { data throws(Q3Error) in
        data.uKnots[try checked(knotIndex, below: data.uKnots.count)] = knotValue
    }
}

@c @implementation
public func Q3NURBPatch_SetVKnot(_ nurbPatch: TQ3GeometryObject, _ knotIndex: TQ3Uns32, _ knotValue: Float) -> TQ3Status {
    change(nurbPatch, Q3NURBPatchData.self) { data throws(Q3Error) in
        data.vKnots[try checked(knotIndex, below: data.vKnots.count)] = knotValue
    }
}

@c @implementation
public func Q3NURBPatch_GetUKnot(_ nurbPatch: TQ3GeometryObject, _ knotIndex: TQ3Uns32,
                                 _ knotValue: UnsafeMutablePointer<Float>) -> TQ3Status {
    read(nurbPatch, Q3NURBPatchData.self) { data throws(Q3Error) in
        knotValue.pointee = data.uKnots[try checked(knotIndex, below: data.uKnots.count)]
    }
}

@c @implementation
public func Q3NURBPatch_GetVKnot(_ nurbPatch: TQ3GeometryObject, _ knotIndex: TQ3Uns32,
                                 _ knotValue: UnsafeMutablePointer<Float>) -> TQ3Status {
    read(nurbPatch, Q3NURBPatchData.self) { data throws(Q3Error) in
        knotValue.pointee = data.vKnots[try checked(knotIndex, below: data.vKnots.count)]
    }
}
