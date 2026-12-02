import Synchronization
import Testing
@testable import SceneQuickDraw3D

/// The Error Manager, each test with state of its own so that other tests' posts don't reach it.
@Suite struct ErrorManagerTests {

    /// Calls a handler receives, kept for checking.
    private final class Calls<Code: Sendable>: Sendable {
        let list = Mutex<[(Code, Code)]>([])
        var all: [(Code, Code)] { list.withLock { $0 } }
        var handler: Q3ErrorManager.Handler<Code> {
            { [self] first, latest in self.list.withLock { $0.append((first, latest)) } }
        }
    }

    @Test func codesAreQuesas() {
        #expect(Q3Error.internalError.rawValue == -28500 && Q3Error.platformError.rawValue == -28377)
        #expect(Q3Error.invalidParameter.rawValue == -28479 && Q3Error.triMeshPointIndexOutOfRange.rawValue == -28375)
        #expect(Q3Warning.readInfiniteFloatingPointNumber.rawValue == -28256)
        #expect(Q3Warning.triMeshTriangleIndexOutOfBounds.rawValue == -28248)
        #expect(Q3Notice.brightnessGreaterThanOne.rawValue == -28089)
        #expect(Q3Error.noRecovery.isFatal && !Q3Error.invalidData.isFatal)
    }

    @Test func errorsKeepTheFirstAndTheLatestUntilReportedAndCleared() {
        Q3ErrorManager.withOwnState {
            #expect(Q3ErrorManager.error() == nil)
            let calls = Calls<Q3Error>()
            Q3ErrorManager.setErrorHandler(calls.handler)
            // The next call begins, and posts.
            Q3ErrorManager.bottleneck()
            Q3ErrorManager.post(.invalidParameter)
            Q3ErrorManager.post(.invalidData)
            #expect(calls.all.map { [$0.0, $0.1] } == [[.invalidParameter, .invalidParameter], [.invalidParameter, .invalidData]])

            // A call that isn't the Error Manager's clears only what was reported.
            Q3ErrorManager.bottleneck()
            let report = Q3ErrorManager.error()
            #expect(report == Q3ErrorManager.Report(first: .invalidParameter, latest: .invalidData))
            #expect(Q3ErrorManager.error() == report)
            Q3ErrorManager.bottleneck()
            #expect(Q3ErrorManager.error() == nil)

            // A new first, then, and no handler once it's taken away.
            Q3ErrorManager.setErrorHandler(nil)
            Q3ErrorManager.post(.cameraNotSet)
            #expect(Q3ErrorManager.error() == Q3ErrorManager.Report(first: .cameraNotSet, latest: .cameraNotSet))
            #expect(calls.all.count == 2)
        }
    }

    @Test func fatalErrors() {
        Q3ErrorManager.withOwnState {
            #expect(Q3ErrorManager.isFatal(.internalError) && !Q3ErrorManager.isFatal(.invalidData))
            Q3ErrorManager.post(.invalidData, isFatal: true)
            #expect(Q3ErrorManager.isFatal(.invalidData))
            Q3ErrorManager.post(.invalidParameter)
            #expect(!Q3ErrorManager.isFatal(.invalidData))
            Q3ErrorManager.post(.noRecovery)
            #expect(Q3ErrorManager.isFatal(.invalidParameter))
        }
    }

    @Test func platformErrorsArePostedWithTheErrorThatCarriesThem() {
        Q3ErrorManager.withOwnState {
            Q3ErrorManager.post(platformError: -43, as: .macintoshError)
            Q3ErrorManager.post(platformError: -36, as: .macintoshError)
            #expect(Q3ErrorManager.platformError() == .init(first: -43, latest: -36))
            #expect(Q3ErrorManager.error() == .init(first: .macintoshError, latest: .macintoshError))
            Q3ErrorManager.bottleneck()
            #expect(Q3ErrorManager.platformError() == nil && Q3ErrorManager.error() == nil)
        }
    }

    @Test func warningsAndNoticesAreKeptApart() {
        Q3ErrorManager.withOwnState {
            let warnings = Calls<Q3Warning>(), notices = Calls<Q3Notice>()
            Q3ErrorManager.setWarningHandler(warnings.handler)
            Q3ErrorManager.setNoticeHandler(notices.handler)
            Q3ErrorManager.post(Q3Warning.unknownObject)
            Q3ErrorManager.post(Q3Notice.brightnessGreaterThanOne)
            Q3ErrorManager.post(Q3Warning.possibleMemoryLeak)
            #expect(warnings.all.count == 2 && notices.all.count == 1)
            #expect(Q3ErrorManager.warning() == Q3ErrorManager.Report(first: .unknownObject, latest: .possibleMemoryLeak))
            #expect(Q3ErrorManager.notice()?.latest == .brightnessGreaterThanOne)
            #expect(Q3ErrorManager.error() == nil)
        }
    }

    @Test func otherTasksHaveTheirOwnState() async {
        await Q3ErrorManager.withOwnState {
            Q3ErrorManager.post(Q3Warning.unknownObject)
            // A task made inside shares it; the process's is untouched by it.
            await Task { Q3ErrorManager.post(Q3Warning.lowMemory) }.value
            #expect(Q3ErrorManager.warning() == Q3ErrorManager.Report(first: .unknownObject, latest: .lowMemory))
        }
    }

    // MARK: What posts

    @Test func infiniteNumbersInAMetafileAreReadAsOne() throws {
        try Q3ErrorManager.withOwnState {
            let text = """
            3DMetafile ( 1 6 Normal 0 )
            Point ( 2 inf 3 )
            """
            let point = try #require(try Q3Metafile.read(Array(text.utf8)).first as? Q3Point)
            #expect(point.data.point == Q3Point3D(2, 1, 3))
            #expect(Q3ErrorManager.warning()?.latest == .readInfiniteFloatingPointNumber)
        }
    }

    private func triMesh(edges: [Q3TriMeshEdge], triangles: [SIMD3<Int>] = [SIMD3(0, 1, 2), SIMD3(1, 3, 2)]) -> Q3TriMeshData {
        Q3TriMeshData(triangles: triangles, edges: edges,
                      points: [Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(0, 1, 0), Q3Point3D(1, 1, 0)])
    }

    @Test func triMeshesAreCheckedAsQuesaChecksThem() throws {
        try Q3ErrorManager.withOwnState {
            #expect(throws: Q3Error.triMeshPointIndexOutOfRange) { try triMesh(edges: [], triangles: [SIMD3(0, 1, 4)]).validated() }
            #expect(throws: Q3Error.triMeshPointIndexOutOfRange) {
                try triMesh(edges: [Q3TriMeshEdge(pointIndices: SIMD2(0, 9))]).validated()
            }
            #expect(Q3ErrorManager.warning() == nil)

            // Triangles the mesh hasn't are let go, with one warning however many there are.
            let calls = Calls<Q3Warning>()
            Q3ErrorManager.setWarningHandler(calls.handler)
            let edges = [Q3TriMeshEdge(pointIndices: SIMD2(1, 2), triangleIndices: SIMD2(0, 1)),
                         Q3TriMeshEdge(pointIndices: SIMD2(0, 1), triangleIndices: SIMD2(0, 5)),
                         Q3TriMeshEdge(pointIndices: SIMD2(1, 3), triangleIndices: SIMD2(7, -1))]
            let valid = try triMesh(edges: edges).validated()
            #expect(valid.edges.map(\.triangleIndices) == [SIMD2(0, 1), SIMD2(0, -1), SIMD2(-1, -1)])
            #expect(calls.all.count == 1 && calls.all.first?.1 == .triMeshTriangleIndexOutOfBounds)
        }
    }

    @Test func metafileTriMeshesAreChecked() throws {
        try Q3ErrorManager.withOwnState {
            // Written as given, an edge naming a fifth triangle of two is read without it; one without is kept.
            let edges = [Q3TriMeshEdge(pointIndices: SIMD2(1, 2), triangleIndices: SIMD2(0, 1)),
                         Q3TriMeshEdge(pointIndices: SIMD2(0, 1), triangleIndices: SIMD2(4, -1))]
            let bytes = try Q3Metafile.write([Q3TriMesh(triMesh(edges: edges))])
            #expect(Q3ErrorManager.warning() == nil)
            let read = try #require(try Q3Metafile.read(bytes).first as? Q3TriMesh)
            #expect(read.data.edges.map(\.triangleIndices) == [SIMD2(0, 1), SIMD2(-1, -1)])
            #expect(Q3ErrorManager.warning()?.latest == .triMeshTriangleIndexOutOfBounds)
        }
    }

    #if DEBUG
    @Test func invertingAQuaternionOfOtherThanUnitLengthWarnsInDebugBuilds() {
        Q3ErrorManager.withOwnState {
            _ = Q3Quaternion(axis: Q3Vector3D(0, 0, 1), angle: 1).inverse
            #expect(Q3ErrorManager.warning() == nil)
            _ = Q3Quaternion(w: 2, x: 0, y: 0, z: 0).inverse
            #expect(Q3ErrorManager.warning()?.latest == .quaternionNotNormalized)
        }
    }
    #endif
}
