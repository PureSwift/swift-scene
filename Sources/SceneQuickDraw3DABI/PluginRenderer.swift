// QD3DRenderer.h's plug-in renderers: renderer classes a C program registers below `kQ3SharedTypeRenderer`.
//
// The view hands a plug-in what it hands the engine's own renderers, as the class's methods take it. The state a
// plug-in asks for, through its update metahandlers, is sent just before what needs it, and only what has changed.
// Geometry it has no method for reaches it as triangles, lines and points, or as TriMeshes if it takes those.

import CQuickDraw3D
import SceneQuickDraw3D

/// The metahandlers for the parts of a plug-in, which take a geometry's, light's, style's or other type.
private typealias PartMetaHandler = @convention(c) (TQ3ObjectType) -> TQ3XFunctionPointer?

/// An update method, whatever its data: NULL for an attribute that the state no longer has.
private typealias UpdateMethod = @convention(c) (TQ3ViewObject, UnsafeMutableRawPointer, UnsafeRawPointer?) -> TQ3Status

/// A submit method for a geometry, camera or light.
private typealias SubmitMethod = @convention(c) (TQ3ViewObject, UnsafeMutableRawPointer, TQ3Object?, UnsafeRawPointer) -> TQ3Status

/// A renderer of a C class.
final class CRendererInstance: Q3Renderer, CInstance, Q3MetafileCodable {
    let cClass: CClass
    let privateData: [Q3ObjectType: UnsafeMutableRawPointer]

    /// The state a plug-in can ask for, each by its metahandler and type.
    private struct Part: Hashable {
        var metaHandler: TQ3XMethodTypeRenderer.RawValue
        var type: TQ3ObjectType
    }

    /// A value sent to the plug-in, in memory that stays put for it until the next of its kind at its depth of pushes,
    /// or that depth's pop, as QuickDraw 3D promises.
    private final class Sent {
        static let size = 64
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        /// How much of `bytes` is the value, or nil when the state had none.
        var count: Int?
        /// The object the value is a handle to, or is kept in.
        var object: AnyObject?
        init() { bytes.initializeMemory(as: UInt8.self, repeating: 0, count: Self.size) }
        deinit { bytes.deallocate() }
    }

    /// The plug-in's methods, as its metahandlers gave them, each looked up once a frame.
    private var methods: [Part: TQ3XFunctionPointer?] = [:]
    /// What the plug-in has now.
    private var current: [Part: Sent] = [:]
    /// What's been sent at each depth of pushes.
    private var levels: [[Part: Sent]] = [[:]]
    /// `current` at each push, for a plug-in that keeps a stack of its own.
    private var saved: [[Part: Sent]] = []
    /// State whose last value went with a pop, to send again whatever it is.
    private var forgotten: Set<Part> = []
    private let scratch = UnsafeMutableRawPointer.allocate(byteCount: Sent.size, alignment: 16)
    /// The illumination shader of the view's state, which keeps only its model.
    private var illumination: Q3IlluminationShader?

    init(_ cClass: CClass) {
        self.cClass = cClass
        privateData = privateBlocks(cClass)
    }

    deinit {
        for block in privateData.values { block.deallocate() }
        scratch.deallocate()
    }

    override var leafType: Q3ObjectType { cClass.type }
    override func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || cClass.line.contains { $0.type == type } }
    override func disposeContents() {
        deletePrivateData()
        super.disposeContents()
    }
    override func duplicate() throws(Q3Error) -> Q3Object {
        let copy = CRendererInstance(cClass)
        try copyPrivateData(to: copy)
        return copy
    }
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) { try writeData(to: &writer) }
    static func read(from reader: inout Q3MetafileReader) throws(Q3Error) -> Self { throw .invalidObjectClass }

    // MARK: Methods

    /// The class's own block, or for a class without one, something that isn't NULL.
    var rendererPrivate: UnsafeMutableRawPointer { privateData[cClass.type] ?? UnsafeMutableRawPointer(unownedHandle) }

    func method<F>(_ type: TQ3XMethodTypeRenderer, as function: F.Type) -> F? { cClass.method(type.rawValue, as: function) }

    private func part(_ metaHandler: TQ3XMethodTypeRenderer, _ type: TQ3ObjectType) -> TQ3XFunctionPointer? {
        let part = Part(metaHandler: metaHandler.rawValue, type: type)
        if let known = methods[part] { return known }
        let method = self.method(metaHandler, as: PartMetaHandler.self)?(type)
        methods[part] = .some(method)
        return method
    }

    /// A failed method fails the view's call with the error it posted, or one that says only that.
    private func check(_ status: TQ3Status) throws(Q3Error) {
        guard status != kQ3Success else { return }
        throw Q3ErrorManager.postedError ?? .invalidObject
    }

    private func handle(of view: Q3View) -> TQ3ViewObject { OpaquePointer(Unmanaged.passUnretained(view).toOpaque()) }

    private func handle(of object: Q3Object) -> OpaquePointer { OpaquePointer(Unmanaged.passUnretained(object).toOpaque()) }

    override var isInteractive: Bool { (cClass.value(kQ3XMethodTypeRendererIsInteractive.rawValue) ?? 0) & 0xFF != 0 }

    override var drawsItself: Bool { true }

    // MARK: Frames

    override func startFrame(_ view: Q3View, drawContext: Q3DrawContext) throws(Q3Error) {
        methods = [:]
        guard let start = method(kQ3XMethodTypeRendererStartFrame, as: TQ3XRendererStartFrameMethod.self) else { return }
        try check(start(handle(of: view), rendererPrivate, handle(of: drawContext)))
    }

    /// The state a pass starts with, then the pass, its camera and its lights.
    override func startPass(_ view: Q3View, camera: Q3Camera, lights: [Q3Light]) throws(Q3Error) {
        current = [:]
        levels = [[:]]
        saved = []
        forgotten = []
        try update(view)
        if let start = method(kQ3XMethodTypeRendererStartPass, as: TQ3XRendererStartPassMethod.self) {
            try check(start(handle(of: view), rendererPrivate, handle(of: camera), view.lightGroup.map(handle(of:))))
        }
        if let submit = part(kQ3XMethodTypeRendererSubmitCameraMetaHandler, camera.leafType.rawValue) {
            try self.submit(camera, with: submit, to: view)
        }
        for light in lights {
            if let submit = part(kQ3XMethodTypeRendererSubmitLightMetaHandler, light.leafType.rawValue) {
                try self.submit(light, with: submit, to: view)
            }
        }
    }

    override func endPass(_ view: Q3View) throws(Q3Error) -> Q3ViewStatus {
        guard let end = method(kQ3XMethodTypeRendererEndPass, as: TQ3XRendererEndPassMethod.self) else { return .done }
        return Q3ViewStatus(rawValue: end(handle(of: view), rendererPrivate).rawValue) ?? .error
    }

    override func endFrame(_ view: Q3View) throws(Q3Error) {
        guard let drawContext = view.drawContext,
              let end = method(kQ3XMethodTypeRendererEndFrame, as: TQ3XRendererEndFrameMethod.self) else { return }
        try check(end(handle(of: view), rendererPrivate, handle(of: drawContext)))
    }

    override func cancelFrame(_ view: Q3View) {
        method(kQ3XMethodTypeRendererCancel, as: TQ3XRendererCancelMethod.self)?(handle(of: view), rendererPrivate)
    }

    override func flushFrame(_ view: Q3View) throws(Q3Error) {
        guard let drawContext = view.drawContext,
              let flush = method(kQ3XMethodTypeRendererFlushFrame, as: TQ3XRendererFlushFrameMethod.self) else { return }
        try check(flush(handle(of: view), rendererPrivate, handle(of: drawContext)))
    }

    override func isBoundingBoxVisible(_ box: Q3BoundingBox, view: Q3View) -> Bool? {
        guard let isVisible = method(kQ3XMethodTypeRendererIsBoundingBoxVisible, as: TQ3XRendererIsBoundingBoxVisibleMethod.self),
              (try? update(view)) != nil else { return nil }
        var bounds = TQ3BoundingBox(box)
        return isVisible(handle(of: view), rendererPrivate, &bounds).isTrue
    }

    // MARK: Pushes

    /// A plug-in's push and pop methods, when it has both: it then puts its state back itself.
    private var stackMethods: (push: TQ3XRendererPushMethod, pop: TQ3XRendererPopMethod)? {
        guard let push = method(kQ3XMethodTypeRendererPush, as: TQ3XRendererPushMethod.self),
              let pop = method(kQ3XMethodTypeRendererPop, as: TQ3XRendererPopMethod.self) else { return nil }
        return (push, pop)
    }

    override func push(_ view: Q3View) throws(Q3Error) {
        levels.append([:])
        saved.append(current)
        if let stackMethods { try check(stackMethods.push(handle(of: view), rendererPrivate)) }
    }

    override func pop(_ view: Q3View) throws(Q3Error) {
        guard let before = saved.popLast(), levels.count > 1 else { return }
        // Kept until the method returns, as the plug-in may still look at it.
        let popped = levels.removeLast()
        defer { withExtendedLifetime(popped) {} }
        if let stackMethods {
            current = before
            try check(stackMethods.pop(handle(of: view), rendererPrivate))
        } else {
            for part in popped.keys {
                current[part] = nil
                forgotten.insert(part)
            }
        }
    }

    // MARK: State

    /// Sends a value if the plug-in asks for it and hasn't it already. `write` writes it and says its size, or nil
    /// when the state has none.
    private func send(_ metaHandler: TQ3XMethodTypeRenderer, _ type: TQ3ObjectType, to view: Q3View, object: AnyObject? = nil,
                      _ write: (UnsafeMutableRawPointer) -> Int?) throws(Q3Error) {
        guard let method = part(metaHandler, type) else { return }
        let part = Part(metaHandler: metaHandler.rawValue, type: type)
        let count = write(scratch)
        let isForgotten = forgotten.remove(part) != nil
        if !isForgotten {
            if let sent = current[part] {
                if sent.count == count, sent.object === object, memcmpEqual(sent.bytes, scratch, count ?? 0) { return }
            } else if count == nil {
                return
            }
        }
        let sent = levels[levels.count - 1][part] ?? Sent()
        levels[levels.count - 1][part] = sent
        current[part] = sent
        sent.count = count
        sent.object = object
        sent.bytes.copyMemory(from: scratch, byteCount: count ?? 0)
        let update = unsafeBitCast(method, to: UpdateMethod.self)
        try check(update(handle(of: view), rendererPrivate, count == nil ? nil : UnsafeRawPointer(sent.bytes)))
    }

    private func memcmpEqual(_ a: UnsafeMutableRawPointer, _ b: UnsafeMutableRawPointer, _ count: Int) -> Bool {
        UnsafeRawBufferPointer(start: a, count: count).elementsEqual(UnsafeRawBufferPointer(start: b, count: count))
    }

    private func send<T>(_ value: T, _ metaHandler: TQ3XMethodTypeRenderer, _ type: TQ3ObjectType, to view: Q3View) throws(Q3Error) {
        try send(metaHandler, type, to: view) { bytes in
            bytes.storeBytes(of: value, as: T.self)
            return MemoryLayout<T>.size
        }
    }

    /// Sends a pointer to the object's handle, which is NULL for none.
    private func send(object: Q3Object?, _ metaHandler: TQ3XMethodTypeRenderer, _ type: TQ3ObjectType, to view: Q3View) throws(Q3Error) {
        try send(metaHandler, type, to: view, object: object) { bytes in
            bytes.storeBytes(of: object.map(handle(of:)), as: OpaquePointer?.self)
            return MemoryLayout<OpaquePointer?>.size
        }
    }

    /// Sends what's changed in the view's state, in the order Quesa does: matrices, shaders, styles, attributes.
    private func update(_ view: Q3View) throws(Q3Error) {
        let state = view.state
        try updateMatrices(view, state)
        let shader = kQ3XMethodTypeRendererUpdateShaderMetaHandler
        if part(shader, kQ3ShaderTypeIllumination) != nil {
            if illumination?.model != state.illumination { illumination = Q3IlluminationShader(state.illumination) }
            try send(object: illumination, shader, kQ3ShaderTypeIllumination, to: view)
        }
        try send(object: state.attributes.surfaceShader, shader, kQ3ShaderTypeSurface, to: view)
        try updateStyles(view, state)
        try updateAttributes(view, state.attributes)
    }

    private func updateMatrices(_ view: Q3View, _ state: Q3ViewState) throws(Q3Error) {
        let handler = kQ3XMethodTypeRendererUpdateMatrixMetaHandler
        guard method(handler, as: PartMetaHandler.self) != nil, let camera = view.camera else { return }
        let localToWorld = state.localToWorld
        func send(_ type: TQ3XMethodTypeRenderer, _ matrix: () -> Q3Matrix4x4) throws(Q3Error) {
            let type = TQ3ObjectType(bitPattern: type.rawValue)
            guard part(handler, type) != nil else { return }
            try self.send(TQ3Matrix4x4(matrix()), handler, type, to: view)
        }
        // A matrix with no inverse is sent as the identity.
        try send(kQ3XMethodTypeRendererUpdateMatrixLocalToWorld) { localToWorld }
        try send(kQ3XMethodTypeRendererUpdateMatrixLocalToWorldInverse) { localToWorld.inverse ?? .identity }
        try send(kQ3XMethodTypeRendererUpdateMatrixLocalToWorldInverseTranspose) { (localToWorld.inverse ?? .identity).transpose }
        try send(kQ3XMethodTypeRendererUpdateMatrixLocalToCamera) { localToWorld * camera.worldToView }
        try send(kQ3XMethodTypeRendererUpdateMatrixLocalToFrustum) { localToWorld * camera.worldToFrustum }
        try send(kQ3XMethodTypeRendererUpdateMatrixWorldToFrustum) { camera.worldToFrustum }
    }

    private func updateStyles(_ view: Q3View, _ state: Q3ViewState) throws(Q3Error) {
        let style = kQ3XMethodTypeRendererUpdateStyleMetaHandler
        guard method(style, as: PartMetaHandler.self) != nil else { return }
        try send(TQ3BackfacingStyle(rawValue: state.backfacing.rawValue), style, kQ3StyleTypeBackfacing, to: view)
        try send(TQ3InterpolationStyle(rawValue: state.interpolation.rawValue), style, kQ3StyleTypeInterpolation, to: view)
        try send(TQ3FillStyle(rawValue: state.fill.rawValue), style, kQ3StyleTypeFill, to: view)
        try send(object: state.highlight, style, kQ3StyleTypeHighlight, to: view)
        try send(TQ3SubdivisionStyleData(state.subdivision), style, kQ3StyleTypeSubdivision, to: view)
        try send(TQ3OrientationStyle(rawValue: state.orientation.rawValue), style, kQ3StyleTypeOrientation, to: view)
        try send(TQ3Boolean(state.receiveShadows), style, kQ3StyleTypeReceiveShadows, to: view)
        try send(TQ3Uns32(state.pickID), style, kQ3StyleTypePickID, to: view)
        try send(TQ3Uns32(state.pickParts), style, kQ3StyleTypePickParts, to: view)
        try send(TQ3AntiAliasStyleData(state.antiAlias), style, kQ3StyleTypeAntiAlias, to: view)
        try send(TQ3FogStyleData(state.fog), style, kQ3StyleTypeFog, to: view)
    }

    private func updateAttributes(_ view: Q3View, _ attributes: Q3AttributeState) throws(Q3Error) {
        let handler = kQ3XMethodTypeRendererUpdateAttributeMetaHandler
        guard method(handler, as: PartMetaHandler.self) != nil else { return }
        func send(_ type: Q3AttributeType, _ value: Q3Attribute?) throws(Q3Error) {
            try self.send(handler, type.rawValue, to: view) { bytes in
                guard let value else { return nil }
                store(value, in: bytes)
                return attributeSize(type)
            }
        }
        try send(.surfaceUV, attributes.surfaceUV.map { .surfaceUV($0) })
        try send(.shadingUV, attributes.shadingUV.map { .shadingUV($0) })
        try send(.normal, attributes.normal.map { .normal($0) })
        try send(.ambientCoefficient, .ambientCoefficient(attributes.ambientCoefficient))
        try send(.diffuseColor, .diffuseColor(attributes.diffuseColor))
        try send(.specularColor, .specularColor(attributes.specularColor))
        try send(.specularControl, .specularControl(attributes.specularControl))
        try send(.transparencyColor, .transparencyColor(attributes.transparencyColor))
        try send(.surfaceTangent, attributes.surfaceTangent.map { .surfaceTangent($0) })
        try send(.highlightState, .highlightState(attributes.highlightState))
        try send(.solidGeometryID, attributes.solidGeometryID.map { .solidGeometryID($0) })
        // Its handle, with no reference for the plug-in.
        if attributes.surfaceShader != nil || current[Part(metaHandler: handler.rawValue, type: Q3AttributeType.surfaceShader.rawValue)] != nil {
            try self.send(object: attributes.surfaceShader, handler, Q3AttributeType.surfaceShader.rawValue, to: view)
        }
        try updateCustomAttributes(view, attributes)
    }

    /// A C program's attributes, whose data a plug-in is given where it is.
    private func updateCustomAttributes(_ view: Q3View, _ attributes: Q3AttributeState) throws(Q3Error) {
        let handler = kQ3XMethodTypeRendererUpdateAttributeMetaHandler
        for (type, attribute) in attributes.customAttributes {
            guard let data = (attribute as? CAttribute)?.data, let method = part(handler, type.rawValue) else { continue }
            let part = Part(metaHandler: handler.rawValue, type: type.rawValue)
            if !forgotten.contains(part), current[part]?.object === data { continue }
            forgotten.remove(part)
            let sent = levels[levels.count - 1][part] ?? Sent()
            levels[levels.count - 1][part] = sent
            current[part] = sent
            sent.object = data
            let update = unsafeBitCast(method, to: UpdateMethod.self)
            try check(update(handle(of: view), rendererPrivate, UnsafeRawPointer(data.bytes)))
        }
    }

    // MARK: Submitting

    /// Gives a method an object, as NULL in immediate mode, and a pointer to its `TQ3…Data`.
    private func submit(_ object: Q3Object, with method: TQ3XFunctionPointer, to view: Q3View,
                        isImmediate: Bool = false) throws(Q3Error) {
        let submit = unsafeBitCast(method, to: SubmitMethod.self)
        let view = handle(of: view), objectHandle = handle(of: object)
        guard let publicData = PublicData.types[object.leafType] else { throw .invalidObjectType }
        try check(publicData(objectHandle) { data in submit(view, rendererPrivate, isImmediate ? nil : objectHandle, data) })
    }

    override func submitGeometry(_ geometry: Q3Geometry, view: Q3View) throws(Q3Error) {
        let handler = kQ3XMethodTypeRendererSubmitGeometryMetaHandler
        try update(view)
        if PublicData.types[geometry.leafType] != nil, let submit = part(handler, geometry.leafType.rawValue) {
            return try self.submit(geometry, with: submit, to: view, isImmediate: view.isImmediate)
        }
        // A marker draws as nothing but a marker.
        guard geometry.leafType != .marker, geometry.leafType != .pixmapMarker else { return }
        let decomposition = geometry.decompose(view.decompositionContext)
        guard !decomposition.isEmpty else { return }
        if decomposition.primitive == .triangles, let submit = part(handler, Q3ObjectType.triMesh.rawValue) {
            for mesh in triMeshes(decomposition, geometry.attributeSet) {
                defer { mesh.dispose() }
                try self.submit(mesh, with: submit, to: view, isImmediate: true)
            }
            return
        }
        try submitPrimitives(decomposition, geometry.attributeSet, to: view)
    }

    /// Submits each triangle, line or point as the immediate mode geometry it is.
    private func submitPrimitives(_ d: Q3Decomposition, _ geometrySet: Q3AttributeSet?, to view: Q3View) throws(Q3Error) {
        let type: Q3ObjectType = switch d.primitive {
        case .triangles: .triangle
        case .lines: .line
        case .points: .point
        }
        guard let method = part(kQ3XMethodTypeRendererSubmitGeometryMetaHandler, type.rawValue) else { return }
        let submit = unsafeBitCast(method, to: SubmitMethod.self), view = handle(of: view)
        let vertexSets = d.values.map(attributeSet)
        var faces = FaceSets(geometrySet)
        defer {
            for set in vertexSets { set?.dispose() }
            faces.dispose()
        }
        func vertex(_ index: Int) -> TQ3Vertex3D {
            TQ3Vertex3D(point: TQ3Point3D(d.points[index]), attributeSet: vertexSets[index].map(handle(of:)))
        }
        for p in 0..<d.primitiveCount {
            let v = d.indices[p * d.primitive.vertexCount ..< (p + 1) * d.primitive.vertexCount].map { $0 }
            let set = faces.set(d.faceSet(p), normal: d.faceNormal(p))
            let status: TQ3Status
            switch d.primitive {
            case .triangles:
                var data = TQ3TriangleData(vertices: (vertex(v[0]), vertex(v[1]), vertex(v[2])),
                                           triangleAttributeSet: set.map(handle(of:)))
                status = submit(view, rendererPrivate, nil, &data)
            case .lines:
                var data = TQ3LineData(vertices: (vertex(v[0]), vertex(v[1])), lineAttributeSet: set.map(handle(of:)))
                status = submit(view, rendererPrivate, nil, &data)
            case .points:
                // A point's own colour is its set's.
                let own = vertexSets[v[0]] ?? set
                var data = TQ3PointData(point: TQ3Point3D(d.points[v[0]]), pointAttributeSet: own.map(handle(of:)))
                status = submit(view, rendererPrivate, nil, &data)
            }
            try check(status)
        }
    }

    /// The attributes a decomposed vertex has of its own, or nil for none. The caller disposes of it.
    private func attributeSet(_ values: Q3VertexValues) -> Q3AttributeSet? {
        let attributes = Self.attributes(values)
        return attributes.isEmpty ? nil : Q3AttributeSet(attributes)
    }

    private static func attributes(_ values: Q3VertexValues) -> [Q3Attribute] {
        [values.normal.map { .normal($0) }, values.uv.map { .surfaceUV($0) }, values.diffuseColor.map { .diffuseColor($0) },
         values.transparencyColor.map { .transparencyColor($0) }, values.specularColor.map { .specularColor($0) }]
            .compactMap { $0 }
    }

    /// The decomposed geometry as TriMeshes, one for each set its faces have. The caller disposes of them.
    private func triMeshes(_ d: Q3Decomposition, _ geometrySet: Q3AttributeSet?) -> [Q3TriMesh] {
        var order: [ObjectIdentifier?] = []
        var groups: [ObjectIdentifier?: (set: Q3AttributeSet?, triangles: [SIMD3<Int>], normals: [Q3Vector3D?])] = [:]
        for p in 0..<d.primitiveCount {
            let set = d.faceSet(p), key = set.map { ObjectIdentifier($0) }
            if groups[key] == nil {
                order.append(key)
                groups[key] = (set, [], [])
            }
            groups[key]?.triangles.append(SIMD3(d.indices[p * 3], d.indices[p * 3 + 1], d.indices[p * 3 + 2]))
            groups[key]?.normals.append(d.faceNormal(p))
        }
        let vertexAttributes = Self.arrays(d.values.map(Self.attributes))
        var faces = FaceSets(geometrySet)
        defer { faces.dispose() }
        return order.compactMap { key in
            guard let group = groups[key] else { return nil }
            let normals = Self.arrays(group.normals.map { $0.map { [.normal($0)] } ?? [] })
            let data = Q3TriMeshData(triangles: group.triangles, triangleAttributeTypes: normals, points: d.points,
                                     vertexAttributeTypes: vertexAttributes)
            return Q3TriMesh(data, attributeSet: faces.set(group.set, normal: nil))
        }
    }

    /// The elements' attributes as a TriMesh's arrays, one for each type any of them has.
    private static func arrays(_ elements: [[Q3Attribute]]) -> [Q3TriMeshAttributeData] {
        var arrays: [Q3TriMeshAttributeData] = []
        for type in Q3AttributeType.allCases {
            let values = elements.map { element in element.first { $0.type == type } }
            guard let filler = values.compactMap({ $0 }).first else { continue }
            let isUsed = values.map { $0 != nil }
            arrays.append(Q3TriMeshAttributeData(attributeType: type, values: values.map { $0 ?? filler },
                                                 isUsed: isUsed.contains(false) ? isUsed : nil))
        }
        return arrays
    }
}

/// The sets a decomposed geometry's primitives are submitted with: the geometry's own, with their face's over it.
private struct FaceSets {
    let geometrySet: Q3AttributeSet?
    private var merged: [ObjectIdentifier: Q3AttributeSet] = [:]
    /// The last primitive's, which is its own when it has a normal.
    private var last: Q3AttributeSet?

    init(_ geometrySet: Q3AttributeSet?) { self.geometrySet = geometrySet }

    mutating func set(_ face: Q3AttributeSet?, normal: Q3Vector3D?) -> Q3AttributeSet? {
        let set = merge(face)
        guard let normal else { return set }
        last?.dispose()
        let own = set?.inheriting(from: nil) ?? Q3AttributeSet()
        own.add(.normal(normal))
        last = own
        return own
    }

    private mutating func merge(_ face: Q3AttributeSet?) -> Q3AttributeSet? {
        guard let face, let geometrySet else { return face ?? geometrySet }
        if let set = merged[ObjectIdentifier(face)] { return set }
        let set = face.inheriting(from: geometrySet)
        merged[ObjectIdentifier(face)] = set
        return set
    }

    func dispose() {
        last?.dispose()
        for set in merged.values { set.dispose() }
    }
}

/// An object's `TQ3…Data`, got and emptied around a call that's given a pointer to it.
private enum PublicData {
    typealias Call = (OpaquePointer, (UnsafeRawPointer) -> TQ3Status) -> TQ3Status

    private static func data<D>(_ get: @escaping (OpaquePointer, UnsafeMutablePointer<D>) -> TQ3Status,
                                _ empty: ((UnsafeMutablePointer<D>) -> TQ3Status)? = nil) -> Call {
        { object, body in
            let data = UnsafeMutablePointer<D>.allocate(capacity: 1)
            defer { data.deallocate() }
            zero(data)
            guard get(object, data) == kQ3Success else { return kQ3Failure }
            let status = body(UnsafeRawPointer(data))
            _ = empty?(data)
            return status
        }
    }

    /// Every type with such a structure. A mesh has none, so it's always decomposed.
    nonisolated(unsafe) static let types: [Q3ObjectType: Call] = [
        .box: data(Q3Box_GetData, Q3Box_EmptyData),
        .cone: data(Q3Cone_GetData, Q3Cone_EmptyData),
        .cylinder: data(Q3Cylinder_GetData, Q3Cylinder_EmptyData),
        .disk: data(Q3Disk_GetData, Q3Disk_EmptyData),
        .ellipse: data(Q3Ellipse_GetData, Q3Ellipse_EmptyData),
        .ellipsoid: data(Q3Ellipsoid_GetData, Q3Ellipsoid_EmptyData),
        .generalPolygon: data(Q3GeneralPolygon_GetData, Q3GeneralPolygon_EmptyData),
        .line: data(Q3Line_GetData, Q3Line_EmptyData),
        .marker: data(Q3Marker_GetData, Q3Marker_EmptyData),
        .nurbCurve: data(Q3NURBCurve_GetData, Q3NURBCurve_EmptyData),
        .nurbPatch: data(Q3NURBPatch_GetData, Q3NURBPatch_EmptyData),
        .pixmapMarker: data(Q3PixmapMarker_GetData, Q3PixmapMarker_EmptyData),
        .point: data(Q3Point_GetData, Q3Point_EmptyData),
        .polyhedron: data(Q3Polyhedron_GetData, Q3Polyhedron_EmptyData),
        .polygon: data(Q3Polygon_GetData, Q3Polygon_EmptyData),
        .polyLine: data(Q3PolyLine_GetData, Q3PolyLine_EmptyData),
        .torus: data(Q3Torus_GetData, Q3Torus_EmptyData),
        .triangle: data(Q3Triangle_GetData, Q3Triangle_EmptyData),
        .triGrid: data(Q3TriGrid_GetData, Q3TriGrid_EmptyData),
        .triMesh: data(Q3TriMesh_GetData, Q3TriMesh_EmptyData),
        .orthographicCamera: data(Q3OrthographicCamera_GetData),
        .viewPlaneCamera: data(Q3ViewPlaneCamera_GetData),
        .viewAngleAspectCamera: data(Q3ViewAngleAspectCamera_GetData),
        .ambientLight: data(Q3AmbientLight_GetData),
        .directionalLight: data(Q3DirectionalLight_GetData),
        .pointLight: data(Q3PointLight_GetData),
        .spotLight: data(Q3SpotLight_GetData),
    ]
}
