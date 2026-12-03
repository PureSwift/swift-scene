import SceneFormats
import Testing
@testable import SceneQuickDraw3D

/// String objects, as Apple's "String Objects" chapter gives them, and the info groups that hold them.
@Suite struct StringTests {

    @Test func cStringsAreSharedObjects() throws {
        let string = Q3CString("Bugdom")
        #expect(string.leafType == .cString && string.isType(.string) && string.isType(.shared))
        #expect(Q3ObjectHierarchy.name(of: .cString) == "CString" && Q3ObjectHierarchy.name(of: .string) == "String")
        let edit = string.editIndex
        string.string = "Nanosaur"
        #expect(string.editIndex != edit)
        let copy = try #require(try string.duplicate() as? Q3CString)
        #expect(copy !== string && copy.string == "Nanosaur")
    }

    @Test func infoGroupsHoldOnlyStrings() throws {
        let group = Q3InfoGroup()
        group.add("Made by hand")
        let string = Q3CString("1997")
        try group.add(string)
        #expect(string.referenceCount == 2)
        #expect(group.strings == ["Made by hand", "1997"] && group.objects.count == 2)
        #expect(throws: Q3Error.self) { try group.add(Q3Box(Q3BoxData())) }

        let copy = try #require(try group.duplicate() as? Q3InfoGroup)
        #expect(copy.strings == ["Made by hand", "1997"] && copy.objects[1] !== string)
        #expect(group.dispose())
        #expect(string.referenceCount == 1)
    }

    @Test(arguments: MetafileTests.encodings)
    func stringsAreReadAndWritten(_ encoding: Metafile3D.Encoding) throws {
        let info = Q3InfoGroup()
        info.add("Info")
        let objects = try Q3Metafile.read(Q3Metafile.write([Q3CString("Alone"), info], encoding: encoding))
        try #require(objects.count == 2)
        #expect((objects[0] as? Q3CString)?.string == "Alone")
        let group = try #require(objects[1] as? Q3InfoGroup)
        #expect(group.strings == ["Info"] && group.objects.first is Q3CString)
    }
}
