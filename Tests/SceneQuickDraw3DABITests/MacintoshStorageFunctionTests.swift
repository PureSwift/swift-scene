#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import CQuickDraw3D
import Testing
import SceneQuickDraw3DABI

/// QuickDraw 3D's Macintosh storage: over a handle, an open file, and a file an FSSpec names.
struct MacintoshStorageFunctionTests {

    private typealias CHandle = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>

    /// A temporary file's path.
    private func temporaryPath(_ name: String) -> String {
        "/tmp/\(name)-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
    }

    /// Writes a string object to the storage through a file, and reads it back.
    private func roundTrip(_ storage: TQ3StorageObject) throws -> String? {
        let file = try #require(Q3File_New()), view = try #require(Q3View_New())
        let string = try #require(Q3CString_New("moved"))
        defer { for object in [file, view, string] { _ = Q3Object_Dispose(object) } }
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        #expect(Q3File_OpenWrite(file, TQ3FileMode(kQ3FileModeNormal.rawValue)) == kQ3Success)
        #expect(Q3View_StartWriting(view, file) == kQ3Success)
        #expect(Q3Object_Submit(string, view) == kQ3Success)
        #expect(Q3View_EndWriting(view) == kQ3ViewStatusDone)
        #expect(Q3File_Close(file) == kQ3Success)

        var mode: TQ3FileMode = 0
        #expect(Q3File_OpenRead(file, &mode) == kQ3Success)
        defer { _ = Q3File_Close(file) }
        let read = try #require(Q3File_ReadObject(file))
        defer { _ = Q3Object_Dispose(read) }
        var text: UnsafeMutablePointer<CChar>?
        guard Q3CString_GetString(read, &text) == kQ3Success, let string = text else { return nil }
        defer { _ = Q3CString_EmptyData(&text) }
        return String(cString: string)
    }

    @Test func aHandleStorageReadsTheHandlesBlockInPlace() throws {
        let block = UnsafeMutablePointer<CChar>.allocate(capacity: 4)
        "3DMF".utf8.enumerated().forEach { block[$0.offset] = CChar(bitPattern: $0.element) }
        let handle = CHandle.allocate(capacity: 1)
        handle.initialize(to: block)
        defer { block.deallocate(); handle.deallocate() }

        let storage = try #require(Q3HandleStorage_New(handle, 4))
        defer { _ = Q3Object_Dispose(storage) }
        #expect(Q3Storage_GetType(storage) == kQ3StorageTypeMemory)
        #expect(Q3MemoryStorage_GetType(storage) == kQ3MemoryStorageTypeHandle)
        var bytes = [UInt8](repeating: 0, count: 4), read: TQ3Uns32 = 0
        #expect(Q3Storage_GetData(storage, 0, 4, &bytes, &read) == kQ3Success)
        #expect(bytes == Array("3DMF".utf8) && read == 4)

        // Written in place, and handed back as the caller's.
        var written: TQ3Uns32 = 0
        #expect(Q3Storage_SetData(storage, 0, 1, [UInt8(ascii: "4")], &written) == kQ3Success && written == 1)
        #expect(block[0] == CChar(UInt8(ascii: "4")))
        var got: CHandle?, size: TQ3Uns32 = 0
        #expect(Q3HandleStorage_Get(storage, &got, &size) == kQ3Success)
        #expect(got == handle && size == 4)
    }

    @Test func aHandleStorageWithoutAHandleKeepsItsOwn() throws {
        let storage = try #require(Q3HandleStorage_New(nil, 0))
        defer { _ = Q3Object_Dispose(storage) }
        #expect(try roundTrip(storage) == "moved")
        var handle: CHandle?, size: TQ3Uns32 = 0
        #expect(Q3HandleStorage_Get(storage, &handle, &size) == kQ3Success)
        let block = try #require(handle?.pointee)
        // A binary metafile, in either byte order.
        let magic = String(decoding: UnsafeRawBufferPointer(start: block, count: 4), as: UTF8.self)
        #expect(size > 0 && (magic == "3DMF" || magic == "FMD3"))

        // Given the caller's handle afterwards, it's that handle's.
        let other = CHandle.allocate(capacity: 1)
        let otherBlock = UnsafeMutablePointer<CChar>.allocate(capacity: 2)
        other.initialize(to: otherBlock)
        defer { otherBlock.deallocate(); other.deallocate() }
        #expect(Q3HandleStorage_Set(storage, other, 2) == kQ3Success)
        #expect(Q3HandleStorage_Get(storage, &handle, &size) == kQ3Success)
        #expect(handle == other && size == 2)
    }

    @Test func aMacintoshStorageUsesTheOpenFile() throws {
        let path = temporaryPath("macintosh")
        let descriptor = open(path, O_RDWR | O_CREAT | O_TRUNC, 0o644)
        try #require(descriptor >= 0)
        defer { close(descriptor); unlink(path) }

        let storage = try #require(Q3MacintoshStorage_New(Int16(descriptor)))
        defer { _ = Q3Object_Dispose(storage) }
        #expect(Q3Storage_GetType(storage) == kQ3StorageTypeMacintosh)
        #expect(Q3MacintoshStorage_GetType(storage) == kQ3ObjectTypeInvalid)
        var refNum: Int16 = 0
        #expect(Q3MacintoshStorage_Get(storage, &refNum) == kQ3Success && refNum == Int16(descriptor))
        #expect(try roundTrip(storage) == "moved")
        var size: TQ3Uns32 = 0
        #expect(Q3Storage_GetSize(storage, &size) == kQ3Success && size > 0)
        // The file is still the caller's, open.
        #expect(fcntl(descriptor, F_GETFL) >= 0)
    }

    @Test func anFSSpecStorageOpensTheFileItNames() throws {
        let path = temporaryPath("fsspec")
        defer { unlink(path) }
        var spec = FSSpec()
        withUnsafeMutableBytes(of: &spec.name) { name in
            let bytes = Array(path.utf8)
            name[0] = UInt8(bytes.count)
            name.baseAddress!.advanced(by: 1).copyMemory(from: bytes, byteCount: bytes.count)
        }

        let storage = try #require(Q3FSSpecStorage_New(&spec))
        defer { _ = Q3Object_Dispose(storage) }
        #expect(Q3MacintoshStorage_GetType(storage) == kQ3MacintoshStorageTypeFSSpec)
        #expect(try roundTrip(storage) == "moved")
        #expect(access(path, F_OK) == 0)
        var size: TQ3Uns32 = 0
        #expect(Q3Storage_GetSize(storage, &size) == kQ3Success && size > 0)

        var got = FSSpec()
        #expect(Q3FSSpecStorage_Get(storage, &got) == kQ3Success)
        #expect(withUnsafeBytes(of: got.name) { Array($0) } == withUnsafeBytes(of: spec.name) { Array($0) })
        // Closed, it can't be given a file to use.
        #expect(Q3MacintoshStorage_Set(storage, 3) == kQ3Failure)
    }

    /// Laid out as the Mac's, so a program's own Toolbox headers and the library agree on it.
    @Test func anFSSpecIsLaidOutAsTheMacs() {
        #expect(MemoryLayout<FSSpec>.size == 70)
        #expect(MemoryLayout<FSSpec>.offset(of: \.parID) == 2)
        #expect(MemoryLayout<FSSpec>.offset(of: \.name) == 6)
    }
}
