import CQuickDraw3D
import Testing
import SceneQuickDraw3DABI

/// A box one unit each way from the origin.
func unitBox() -> TQ3GeometryObject? {
    var data = TQ3BoxData(origin: TQ3Point3D(), orientation: TQ3Vector3D(x: 1, y: 0, z: 0), majorAxis: TQ3Vector3D(x: 0, y: 1, z: 0),
                          minorAxis: TQ3Vector3D(x: 0, y: 0, z: 1), faceAttributeSet: nil, boxAttributeSet: nil)
    return Q3Box_New(&data)
}

/// QD3DCustomElements.h: a shape's name, URL and QuickTime wiring, and all three written and read back.
@Suite struct CustomElementFunctionTests {

    private func name(of object: TQ3Object) -> String? {
        var name: UnsafeMutablePointer<CChar>?
        guard CENameElement_GetData(object, &name) == kQ3Success, var found = name else { return nil }
        defer { _ = CENameElement_EmptyData(&found) }
        return String(cString: found)
    }

    private func setURL(_ object: TQ3Object, _ url: String, _ description: String?) -> TQ3Status {
        var url = Array(url.utf8CString), description = description.map { Array($0.utf8CString) }
        return url.withUnsafeMutableBufferPointer { url in
            func set(_ description: UnsafeMutablePointer<CChar>?) -> TQ3Status {
                var data = TCEUrlData(url: url.baseAddress!, description: description, options: kCEUrlOptionUseMap)
                return CEUrlElement_SetData(object, &data)
            }
            return description?.withUnsafeMutableBufferPointer { set($0.baseAddress) } ?? set(nil)
        }
    }

    /// An atom container: its header, and a root atom with no children.
    private let atoms: [UInt8] = Array(repeating: 0, count: 12) + [0, 0, 0, 20] + Array("sean".utf8) + (1...12)

    @Test func aNameIsSetReplacedAndTakenAway() throws {
        let box = try #require(unitBox())
        defer { _ = Q3Object_Dispose(box) }
        #expect(name(of: box) == nil)
        #expect(CENameElement_SetData(box, "crate") == kQ3Success && name(of: box) == "crate")
        #expect(CENameElement_SetData(box, "barrel") == kQ3Success && name(of: box) == "barrel")
        #expect(CENameElement_SetData(box, nil) == kQ3Success && name(of: box) == nil)

        // A set can hold one as well as a shape can.
        let set = try #require(Q3Set_New())
        defer { _ = Q3Object_Dispose(set) }
        #expect(CENameElement_SetData(set, "set") == kQ3Success && name(of: set) == "set")
    }

    @Test func allThreeAreWrittenAndRead() throws {
        let box = try #require(unitBox())
        defer { _ = Q3Object_Dispose(box) }
        #expect(CENameElement_SetData(box, "crate") == kQ3Success)
        #expect(setURL(box, "https://example.com/", "An example") == kQ3Success)
        var bytes = atoms.map { CChar(bitPattern: $0) }
        bytes.withUnsafeMutableBufferPointer { block in
            var master: UnsafeMutablePointer<CChar>? = block.baseAddress
            #expect(CEWireElement_SetData(box, &master) == kQ3Success)
        }

        let storage = try #require(Q3MemoryStorage_New(nil, 0)), file = try #require(Q3File_New()), view = try #require(Q3View_New())
        defer { for object in [storage, file, view] { _ = Q3Object_Dispose(object) } }
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        #expect(Q3File_OpenWrite(file, TQ3FileMode(kQ3FileModeNormal.rawValue)) == kQ3Success)
        #expect(Q3View_StartWriting(view, file) == kQ3Success)
        #expect(Q3Object_Submit(box, view) == kQ3Success)
        #expect(Q3View_EndWriting(view) == kQ3ViewStatusDone && Q3File_Close(file) == kQ3Success)
        var mode: TQ3FileMode = 0
        #expect(Q3File_OpenRead(file, &mode) == kQ3Success)
        let read = try #require(Q3File_ReadObject(file))
        defer { _ = Q3Object_Dispose(read) }
        #expect(Q3File_Close(file) == kQ3Success)

        #expect(name(of: read) == "crate")
        var url: UnsafeMutablePointer<TCEUrlData>?
        #expect(CEUrlElement_GetData(read, &url) == kQ3Success)
        let found = try #require(url).pointee
        #expect(String(cString: found.url) == "https://example.com/" && found.options == kCEUrlOptionUseMap)
        #expect(found.description.map { String(cString: $0) } == "An example")
        #expect(CEUrlElement_EmptyData(&url) == kQ3Success && url == nil)

        var wire: QTAtomContainer?
        #expect(CEWireElement_GetData(read, &wire) == kQ3Success)
        let container = try #require(wire)
        let block = try #require(container.pointee)
        #expect(Array(UnsafeRawBufferPointer(start: block, count: atoms.count)) == atoms)
        #expect(CEWireElement_EmptyData(&wire) == kQ3Success && wire == nil)
    }
}
