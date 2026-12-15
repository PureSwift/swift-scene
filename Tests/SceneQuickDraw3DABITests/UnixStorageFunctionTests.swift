import CQuickDraw3D
import Foundation
import Testing
import SceneQuickDraw3DABI

/// QD3DStorage.h's Unix storage: a model written to a file and read back, by its path and through a stream.
@Suite struct UnixStorageFunctionTests {

    private func temporaryPath() -> String {
        FileManager.default.temporaryDirectory.appendingPathComponent("qd3d-\(UUID().uuidString).3dmf").path
    }

    private func write(to storage: TQ3StorageObject) throws {
        let file = try #require(Q3File_New()), view = try #require(Q3View_New()), box = try #require(unitBox())
        defer { for object in [file, view, box] { _ = Q3Object_Dispose(object) } }
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        #expect(Q3File_OpenWrite(file, TQ3FileMode(kQ3FileModeNormal.rawValue)) == kQ3Success)
        #expect(Q3View_StartWriting(view, file) == kQ3Success)
        #expect(Q3Object_Submit(box, view) == kQ3Success)
        #expect(Q3View_EndWriting(view) == kQ3ViewStatusDone)
        #expect(Q3File_Close(file) == kQ3Success)
    }

    private func readType(from storage: TQ3StorageObject) throws -> TQ3ObjectType {
        let file = try #require(Q3File_New())
        defer { _ = Q3Object_Dispose(file) }
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        var mode: TQ3FileMode = 0
        #expect(Q3File_OpenRead(file, &mode) == kQ3Success)
        let object = try #require(Q3File_ReadObject(file))
        defer { _ = Q3Object_Dispose(object) }
        #expect(Q3File_Close(file) == kQ3Success)
        return Q3Geometry_GetType(object)
    }

    @Test func aPathNamesTheFile() throws {
        let path = temporaryPath()
        defer { try? FileManager.default.removeItem(atPath: path) }
        let storage = try #require(Q3UnixPathStorage_New(path))
        defer { _ = Q3Object_Dispose(storage) }
        #expect(Q3Storage_GetType(storage) == kQ3StorageTypeUnix)
        #expect(Q3UnixStorage_GetType(storage) == kQ3UnixStorageTypePath)
        var back = [CChar](repeating: 0, count: 1024)
        #expect(Q3UnixPathStorage_Get(storage, &back) == kQ3Success && back.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } == path)
        try write(to: storage)
        #expect(try Data(contentsOf: URL(fileURLWithPath: path)).count > 24)
        #expect(try readType(from: storage) == kQ3GeometryTypeBox)
    }

    @Test func aStreamStaysItsOpeners() throws {
        let path = temporaryPath()
        defer { try? FileManager.default.removeItem(atPath: path) }
        let stream = try #require(fopen(path, "w+b"))
        defer { fclose(stream) }
        let storage = try #require(Q3UnixStorage_New(stream))
        defer { _ = Q3Object_Dispose(storage) }
        var back: UnixFile?
        #expect(Q3UnixStorage_Get(storage, &back) == kQ3Success && back == stream)
        try write(to: storage)
        #expect(try readType(from: storage) == kQ3GeometryTypeBox)

        // The storage's own data functions see the same bytes.
        var size: TQ3Uns32 = 0, magic = [UInt8](repeating: 0, count: 4), read: TQ3Uns32 = 0
        #expect(Q3Storage_GetSize(storage, &size) == kQ3Success && size > 24)
        #expect(Q3Storage_GetData(storage, 0, 4, &magic, &read) == kQ3Success)
        // Normal mode writes in the machine's own byte order.
        #expect(read == 4 && (magic == Array("3DMF".utf8) || magic == Array("FMD3".utf8)))
    }
}
