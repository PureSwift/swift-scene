// QuickDraw 3D's Error Manager, following Apple's "Error Manager" chapter and Quesa's QuesaErrors.h.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import Synchronization

/// `TQ3Error`: why a QuickDraw 3D call failed, with Quesa's codes.
///
/// Calls in Swift throw these; the C provider returns `kQ3Failure` and posts what was thrown to the Error Manager.
public enum Q3Error: Int32, Error, Hashable, Sendable {
    /// Internal error.
    case internalError = -28500
    /// No recovery.
    case noRecovery = -28499
    /// Last fatal error.
    case lastFatalError = -28498
    /// Not initialized.
    case notInitialized = -28490
    /// Already initialized.
    case alreadyInitialized = -28489
    /// Unimplemented.
    case unimplemented = -28488
    /// Registration failed.
    case registrationFailed = -28487
    /// Unix error.
    case unixError = -28486
    /// Macintosh error.
    case macintoshError = -28485
    /// X11 error.
    case x11Error = -28484
    /// Memory leak.
    case memoryLeak = -28483
    /// Out of memory.
    case outOfMemory = -28482
    /// nullptr parameter.
    case nullParameter = -28481
    /// Parameter out of range.
    case parameterOutOfRange = -28480
    /// Invalid parameter.
    case invalidParameter = -28479
    /// Invalid data.
    case invalidData = -28478
    /// Accelerator already set.
    case acceleratorAlreadySet = -28477
    /// Vector3D not unit length.
    case vector3DNotUnitLength = -28476
    /// Vector3D zero length.
    case vector3DZeroLength = -28475
    /// Invalid object.
    case invalidObject = -28474
    /// Invalid object class.
    case invalidObjectClass = -28473
    /// Invalid object type.
    case invalidObjectType = -28472
    /// Invalid object name.
    case invalidObjectName = -28471
    /// Object class in use.
    case objectClassInUse = -28470
    /// Access restricted.
    case accessRestricted = -28469
    /// Meta handler required.
    case metaHandlerRequired = -28468
    /// Need required methods.
    case needRequiredMethods = -28467
    /// No sub class type.
    case noSubClassType = -28466
    /// Unknown element type.
    case unknownElementType = -28465
    /// Not supported.
    case notSupported = -28464
    /// No extensions folder.
    case noExtensionsFolder = -28463
    /// Extension error.
    case extensionError = -28462
    /// Private extension error.
    case privateExtensionError = -28461
    /// Degenerate geometry detected.
    case degenerateGeometry = -28460
    /// Geometry has an insufficient number of points.
    case geometryInsufficientNumberOfPoints = -28459
    /// No storage set for file.
    case noStorageSetForFile = -28458
    /// End of file.
    case endOfFile = -28457
    /// File cancelled.
    case fileCancelled = -28456
    /// Invalid metafile.
    case invalidMetafile = -28455
    /// Invalid metafile primitive.
    case invalidMetafilePrimitive = -28454
    /// Invalid metafile label.
    case invalidMetafileLabel = -28453
    /// Invalid metafile object.
    case invalidMetafileObject = -28452
    /// Invalid metafile sub object.
    case invalidMetafileSubObject = -28451
    /// Invalid sub object for object.
    case invalidSubObjectForObject = -28450
    /// Unresolvable reference.
    case unresolvableReference = -28449
    /// Unknown object.
    case unknownObject = -28448
    /// Storage in use.
    case storageInUse = -28447
    /// Storage already open.
    case storageAlreadyOpen = -28446
    /// Storage not open.
    case storageNotOpen = -28445
    /// Storage is open.
    case storageIsOpen = -28444
    /// File already open.
    case fileAlreadyOpen = -28443
    /// File not open.
    case fileNotOpen = -28442
    /// File is open.
    case fileIsOpen = -28441
    /// Begin write already called.
    case beginWriteAlreadyCalled = -28440
    /// Begin write not called.
    case beginWriteNotCalled = -28439
    /// End write not called.
    case endWriteNotCalled = -28438
    /// Read state inactive.
    case readStateInactive = -28437
    /// State unavailable.
    case stateUnavailable = -28436
    /// Write state inactive.
    case writeStateInactive = -28435
    /// Size not long aligned.
    case sizeNotLongAligned = -28434
    /// File mode restriction.
    case fileModeRestriction = -28433
    /// Invalid hex string.
    case invalidHexString = -28432
    /// Wrote more than size.
    case wroteMoreThanSize = -28431
    /// Wrote less than size.
    case wroteLessThanSize = -28430
    /// Read less than size.
    case readLessThanSize = -28429
    /// Read more than size.
    case readMoreThanSize = -28428
    /// No begin group.
    case noBeginGroup = -28427
    /// Size mismatch.
    case sizeMismatch = -28426
    /// String exceeds maximum length.
    case stringExceedsMaximumLength = -28425
    /// Value exceeds maximum size.
    case valueExceedsMaximumSize = -28424
    /// Non unique label.
    case nonUniqueLabel = -28423
    /// End of container.
    case endOfContainer = -28422
    /// Unmatched end group.
    case unmatchedEndGroup = -28421
    /// File version exists.
    case fileVersionExists = -28420
    /// View not started.
    case viewNotStarted = -28419
    /// View is started.
    case viewIsStarted = -28418
    /// Renderer not set.
    case rendererNotSet = -28417
    /// Rendering is active.
    case renderingIsActive = -28416
    /// Immediate mode underflow.
    case immediateModeUnderflow = -28415
    /// Display not set.
    case displayNotSet = -28414
    /// Camera not set.
    case cameraNotSet = -28413
    /// Draw context not set.
    case drawContextNotSet = -28412
    /// Non invertible matrix.
    case nonInvertibleMatrix = -28411
    /// Rendering not started.
    case renderingNotStarted = -28410
    /// Picking not started.
    case pickingNotStarted = -28409
    /// Bounds not started.
    case boundsNotStarted = -28408
    /// Data not available.
    case dataNotAvailable = -28407
    /// Nothing to pop.
    case nothingToPop = -28406
    /// Unknown studio type.
    case unknownStudioType = -28405
    /// Already rendering.
    case alreadyRendering = -28404
    /// Start group range.
    case startGroupRange = -28403
    /// Unsupported geometry type.
    case unsupportedGeometryType = -28402
    /// Invalid geometry type.
    case invalidGeometryType = -28401
    /// Unsupported functionality.
    case unsupportedFunctionality = -28400
    /// Invalid position for group.
    case invalidPositionForGroup = -28399
    /// Invalid object for group.
    case invalidObjectForGroup = -28398
    /// Invalid object for position.
    case invalidObjectForPosition = -28397
    /// Scale of zero.
    case scaleOfZero = -28396
    /// Bad string type.
    case badStringType = -28395
    /// Attribute not contained.
    case attributeNotContained = -28394
    /// Attribute invalid type.
    case attributeInvalidType = -28393
    /// Invalid camera values.
    case invalidCameraValues = -28392
    /// Bad draw context type.
    case badDrawContextType = -28391
    /// Bad draw context flag.
    case badDrawContextFlag = -28390
    /// Bad draw context.
    case badDrawContext = -28389
    /// Unsupported pixel depth.
    case unsupportedPixelDepth = -28388
    /// Controller error.
    case controller = -28387
    /// Tracker error.
    case tracker = -28386
    /// Windows error.
    case win32Error = -28385
    /// Type already exists and has subclasses.
    case typeAlreadyExistsAndHasSubclasses = -28384
    /// Type already exists and other classes depend on it.
    case typeAlreadyExistsAndOtherClassesDependOnIt = -28383
    /// Type already exists and has object instances.
    case typeAlreadyExistsAndHasObjectInstances = -28382
    /// Picking loop failed.
    case pickingLoopFailed = -28381
    /// Rendering loop failed.
    case renderingLoopFailed = -28380
    /// Writing loop failed.
    case writingLoopFailed = -28379
    /// Bounding loop failed.
    case boundingLoopFailed = -28378
    /// Platform-specific error. Not available in QD3D.
    case platformError = -28377
    /// Infinite rational point. Not available in QD3D.
    case infiniteRationalPoint = -28376
    /// Bad point index in TriMesh data. Not available in QD3D.
    case triMeshPointIndexOutOfRange = -28375

    /// Whether the code is fatal by itself, as `Q3Error_IsFatalError` counts it: an internal error, or no recovery.
    public var isFatal: Bool { self == .internalError || self == .noRecovery }
}

/// `TQ3Warning`: a condition that didn't make a call fail, but might make a later one, with Quesa's codes.
public enum Q3Warning: Int32, Hashable, Sendable {
    /// Internal exception.
    case internalException = -28300
    /// No object support for duplicate method.
    case noObjectSupportForDuplicateMethod = -28299
    /// No object support for draw method.
    case noObjectSupportForDrawMethod = -28298
    /// No object support for write method.
    case noObjectSupportForWriteMethod = -28297
    /// No object support for read method.
    case noObjectSupportForReadMethod = -28296
    /// Unknown element type.
    case unknownElementType = -28295
    /// Type and method already defined.
    case typeAndMethodAlreadyDefined = -28294
    /// Type is out of range.
    case typeIsOutOfRange = -28293
    /// Type has not been registered.
    case typeHasNotBeenRegistered = -28292
    /// Vector3D not unit length.
    case vector3DNotUnitLength = -28291
    /// Invalid sub object for object.
    case invalidSubObjectForObject = -28290
    /// Invalid hex string.
    case invalidHexString = -28289
    /// Unknown object.
    case unknownObject = -28288
    /// Invalid metafile object.
    case invalidMetafileObject = -28287
    /// Unmatched begin group.
    case unmatchedBeginGroup = -28286
    /// Unmatched end group.
    case unmatchedEndGroup = -28285
    /// Invalid table of contents.
    case invalidTableOfContents = -28284
    /// Unresolvable reference.
    case unresolvableReference = -28283
    /// No attach method.
    case noAttachMethod = -28282
    /// Inconsistent data.
    case inconsistentData = -28281
    /// Read less than size.
    case readLessThanSize = -28280
    /// File pointer resolution failed.
    case filePointerResolutionFailed = -28279
    /// File pointer redefined.
    case filePointerRedefined = -28278
    /// String exceeds maximum length.
    case stringExceedsMaximumLength = -28277
    /// Low memory.
    case lowMemory = -28276
    /// Possible memory leak.
    case possibleMemoryLeak = -28275
    /// View traversal in progress.
    case viewTraversalInProgress = -28274
    /// Non invertible matrix.
    case nonInvertibleMatrix = -28273
    /// Quaternion entries are zero.
    case quaternionEntriesAreZero = -28272
    /// Functionality not supported.
    case functionalityNotSupported = -28271
    /// Invalid pane dimensions.
    case invalidPaneDimensions = -28270
    /// Pick param outside.
    case pickParamOutside = -28269
    /// Scale entries all zero.
    case scaleEntriesAllZero = -28268
    /// Scale contains negative entries.
    case scaleContainsNegativeEntries = -28267
    /// Parameter out of range.
    case parameterOutOfRange = -28266
    /// Extension not loading.
    case extensionNotLoading = -28265
    /// Type already registered.
    case typeAlreadyRegistered = -28264
    /// Type same version already registered.
    case typeSameVersionAlreadyRegistered = -28263
    /// Type newer version already registered.
    case typeNewerVersionAlreadyRegistered = -28262
    /// Invalid object in group metafile.
    case invalidObjectInGroupMetafile = -28261
    /// Quaternion is not normalized. Not available in QD3D.
    case quaternionNotNormalized = -28260
    /// Normal can not be flipped as they would under QD3D. Not available in QD3D.
    case normalCanNotBeFlipped = -28259
    /// Triangle normal is not normalized. Not available in QD3D.
    case triangleNotNormalized = -28258
    /// Vertex normal is not normalized. Not available in QD3D.
    case vertexNotNormalized = -28257
    /// Floating-point number read from file was
    case readInfiniteFloatingPointNumber = -28256
    /// A supposed normal vector has components so
    case readBadNormalVector = -28255
    /// A geometry does not support the current subdivision style.
    case unsupportedSubdivisionStyle = -28254
    /// Per-pixel lighting failed because the vertex shader
    case vertexShaderCompileFailed = -28253
    /// Per-pixel lighting is not fully functional because
    case fragmentShaderCompileFailed = -28252
    /// Per-pixel lighting failed because the shader program
    case shaderProgramLinkFailed = -28251
    /// It was not possible to set up the requested hardware-accelerated
    case cannotAcceleratePixmap = -28250
    /// It was not possible to set up a stencil buffer (needed for
    case noOffscreenHardwareStencil = -28249
    /// Bad triangle index in TriMesh data.
    case triMeshTriangleIndexOutOfBounds = -28248
}

/// `TQ3Notice`: a condition that likely causes no problem, such as an inefficiency, with Quesa's codes.
public enum Q3Notice: Int32, Hashable, Sendable {
    /// Data already empty.
    case dataAlreadyEmpty = -28100
    /// Method not supported.
    case methodNotSupported = -28099
    /// Object already set.
    case objectAlreadySet = -28098
    /// Parameter out of range.
    case parameterOutOfRange = -28097
    /// File alias was changed.
    case fileAliasWasChanged = -28096
    /// Mesh vertex has no component.
    case meshVertexHasNoComponent = -28095
    /// Mesh invalid vertex face pair.
    case meshInvalidVertexFacePair = -28094
    /// Mesh edge vertex do not correspond.
    case meshEdgeVertexDoNotCorrespond = -28093
    /// Mesh edge is not boundary.
    case meshEdgeIsNotBoundary = -28092
    /// Draw context not set using internal defaults.
    case drawContextNotSetUsingInternalDefaults = -28091
    /// Invalid attenuation type using internal defaults.
    case invalidAttenuationTypeUsingInternalDefaults = -28090
    /// Brightness greater than 1.0.
    case brightnessGreaterThanOne = -28089
    /// Scale contains zero entries.
    case scaleContainsZeroEntries = -28088
    /// System already initialized.
    case systemAlreadyInitialized = -28087
    /// View sync called again.
    case viewSyncCalledAgain = -28086
    /// File cancelled.
    case fileCancelled = -28085
    /// Brightness less than 0.0. Not available in QD3D.
    case brightnessLessThanZero = -28084
}

// MARK: - The Error Manager

/// QuickDraw 3D's Error Manager: the errors, warnings and notices posted, and the handlers told of them.
///
/// For each of the three it keeps the first code posted since it was last cleared, which Apple calls sticky, and
/// the most recent. A handler, if one is registered, is told both each time one is posted. `error()`, `warning()`
/// and `notice()` report them, as `Q3Error_Get` and the others do, and what they report is cleared at the next
/// call that isn't the Error Manager's: the C provider marks each call with `bottleneck()`.
///
/// Calls in Swift throw their errors rather than post them; the C provider posts what they throw. Warnings and
/// notices don't fail a call, so Swift code posts them here: an infinite number read from a 3DMF file, a TriMesh
/// edge naming a triangle the mesh hasn't, a quaternion that isn't of unit length in a debug build.
///
/// The state is the process's, as QuickDraw 3D's is, and safe to use from any thread.
public enum Q3ErrorManager {

    /// `TQ3ErrorMethod`, `TQ3WarningMethod` and `TQ3NoticeMethod`: told the first code since the last clearing and
    /// the latest. The application's reference is whatever the closure captures. A handler mustn't call into
    /// QuickDraw 3D, though an error handler may ask `isFatal`.
    public typealias Handler<Code: Sendable> = @Sendable (_ first: Code, _ latest: Code) -> Void

    /// What `Q3Error_Get` and the others report: the oldest unreported code and the most recent.
    public struct Report<Code: Hashable & Sendable>: Hashable, Sendable {
        public var first: Code
        public var latest: Code

        public init(first: Code, latest: Code) {
            self.first = first
            self.latest = latest
        }
    }

    private struct Channel<Code: Hashable & Sendable>: Sendable {
        var report: Report<Code>?
        var clearsAtNextCall = false
        var handler: Handler<Code>?

        /// Records the code, and returns the call to make to the handler, made once the lock is let go.
        mutating func post(_ code: Code) -> (@Sendable () -> Void)? {
            let report = Report(first: self.report?.first ?? code, latest: code)
            self.report = report
            guard let handler else { return nil }
            return { handler(report.first, report.latest) }
        }

        mutating func get() -> Report<Code>? {
            clearsAtNextCall = true
            return report
        }

        mutating func bottleneck() {
            guard clearsAtNextCall else { return }
            report = nil
            clearsAtNextCall = false
        }
    }

    private struct State: Sendable {
        var errors = Channel<Q3Error>()
        var warnings = Channel<Q3Warning>()
        var notices = Channel<Q3Notice>()
        /// The system's own codes, which an error carries: an `OSErr` on the Mac.
        var platformErrors = Channel<Int32>()
        /// Whether the latest error was posted as fatal.
        var latestIsFatal = false
    }

    private final class Store: Sendable {
        let state = Mutex(State())
    }

    private static let process = Store()

    /// State of its own for a task and the tasks it makes, which tests use so that others' posts don't reach them.
    @TaskLocal private static var scoped: Store?

    private static var store: Store { scoped ?? process }

    /// Runs the body with an Error Manager of its own: no handlers, nothing posted.
    static func withOwnState<R>(_ body: () throws -> R) rethrows -> R {
        try $scoped.withValue(Store(), operation: body)
    }

    static func withOwnState<R>(_ body: () async throws -> R) async rethrows -> R {
        try await $scoped.withValue(Store(), operation: body)
    }

    // MARK: Handlers

    /// `Q3Error_Register`: nil to stop being told.
    public static func setErrorHandler(_ handler: Handler<Q3Error>?) {
        store.state.withLock { $0.errors.handler = handler }
    }

    /// `Q3Warning_Register`.
    public static func setWarningHandler(_ handler: Handler<Q3Warning>?) {
        store.state.withLock { $0.warnings.handler = handler }
    }

    /// `Q3Notice_Register`.
    public static func setNoticeHandler(_ handler: Handler<Q3Notice>?) {
        store.state.withLock { $0.notices.handler = handler }
    }

    // MARK: Posting

    /// `Q3XError_Post`: an error, fatal if it is so by itself or the poster says so.
    public static func post(_ error: Q3Error, isFatal: Bool = false) {
        let call = store.state.withLock { state in
            state.latestIsFatal = isFatal || error.isFatal
            return state.errors.post(error)
        }
        call?()
    }

    /// `Q3XMacintoshError_Post`: a system's own error code, kept for `platformError()`, and the error that carries it,
    /// `.macintoshError` as QuickDraw 3D posts an `OSErr` or `.platformError` as Quesa posts others.
    public static func post(platformError code: Int32, as error: Q3Error = .platformError) {
        store.state.withLock { _ = $0.platformErrors.post(code) }
        post(error)
    }

    /// `Q3XWarning_Post`.
    public static func post(_ warning: Q3Warning) {
        store.state.withLock { $0.warnings.post(warning) }?()
    }

    /// `Q3XNotice_Post`.
    public static func post(_ notice: Q3Notice) {
        store.state.withLock { $0.notices.post(notice) }?()
    }

    // MARK: Reporting

    /// `Q3Error_Get`: the first error since the last clearing and the latest, or nil if none was posted. They're
    /// cleared at the next `bottleneck()`.
    public static func error() -> Report<Q3Error>? {
        store.state.withLock { $0.errors.get() }
    }

    /// The latest error posted since the last clearing, left for `error()` to report.
    public static var postedError: Q3Error? { store.state.withLock { $0.errors.report?.latest } }

    /// `Q3Warning_Get`.
    public static func warning() -> Report<Q3Warning>? {
        store.state.withLock { $0.warnings.get() }
    }

    /// `Q3Notice_Get`.
    public static func notice() -> Report<Q3Notice>? {
        store.state.withLock { $0.notices.get() }
    }

    /// `Q3MacintoshError_Get`: the first and latest of the system's own codes posted since the last clearing.
    public static func platformError() -> Report<Int32>? {
        store.state.withLock { $0.platformErrors.get() }
    }

    /// `Q3Error_IsFatalError`: whether the code is fatal by itself, or the latest error was posted as fatal.
    /// After a fatal error, no other QuickDraw 3D call should be made.
    public static func isFatal(_ error: Q3Error) -> Bool {
        error.isFatal || store.state.withLock { $0.latestIsFatal }
    }

    /// What Quesa's `E3System_Bottleneck` does at the start of every call but the Error Manager's: clears what the
    /// last `error()`, `warning()` or `notice()` reported.
    public static func bottleneck() {
        store.state.withLock { state in
            state.errors.bottleneck()
            state.warnings.bottleneck()
            state.notices.bottleneck()
            state.platformErrors.bottleneck()
        }
    }
}
