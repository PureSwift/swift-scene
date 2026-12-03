import Testing
import SceneFormats
@testable import SceneQuickDraw3D

/// A custom element: a label and a count.
private struct Tag: Q3CustomElement, Equatable {
    static let elementName = "SceneTests:Tag"
    var label: String
    var count: UInt32

    init(label: String, count: UInt32) {
        self.label = label
        self.count = count
    }

    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        writer.string(label)
        writer.uint32(count)
    }

    init(from reader: inout Q3MetafileReader) throws(Q3Error) {
        label = try reader.string()
        count = try reader.uint32()
    }
}

/// An element never registered.
private struct Stray: Q3CustomElement {
    static let elementName = "SceneTests:Stray"
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {}
    init(from reader: inout Q3MetafileReader) throws(Q3Error) {}
    init() {}
}

/// A custom shape: a size, read and written by its name.
private final class Widget: Q3Shape, Q3MetafileCodable {
    static let type = Q3ObjectType("Twdg")
    var size: Float

    init(size: Float) {
        self.size = size
    }

    override class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, type] }

    override func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Widget(size: size)
        try copyShape(to: copy)
        return copy
    }

    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        writer.float32(size)
    }

    static func read(from reader: inout Q3MetafileReader) throws(Q3Error) -> Widget {
        Widget(size: try reader.float32())
    }
}

/// A custom attribute that passes down, counting how many times it has.
private struct Shade: Q3CustomAttribute, Equatable {
    static let elementName = "SceneTests:Shade"
    var level: UInt32
    var depth: UInt32 = 0

    init(level: UInt32) {
        self.level = level
    }

    func inheritedCopy() -> Shade {
        var copy = self
        copy.depth += 1
        return copy
    }

    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        writer.uint32(level)
    }

    init(from reader: inout Q3MetafileReader) throws(Q3Error) {
        level = try reader.uint32()
    }
}

/// A custom attribute that stays with its own set.
private struct Pin: Q3CustomAttribute {
    static let elementName = "SceneTests:Pin"
    static var inherits: Bool { false }
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {}
    init(from reader: inout Q3MetafileReader) throws(Q3Error) {}
    init() {}
}

/// A class below one that isn't registered.
private final class Orphan: Q3Shape {
    override class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, Q3ObjectType("Tnon"), Q3ObjectType("Torp")] }
}

/// The custom classes, registered once for the process.
private let registered: Void = {
    try! Q3ObjectHierarchy.register(Widget.self, name: "SceneTests:Widget") { Widget(size: 1) }
    try! Q3ObjectHierarchy.register(element: Tag.self)
    try! Q3ObjectHierarchy.register(element: Shade.self)
    try! Q3ObjectHierarchy.register(element: Pin.self)
}()

/// The class tree with QuickDraw 3D's classes and custom ones, custom elements in sets, and both in 3DMF.
@Suite struct CustomClassTests {

    init() {
        _ = registered
    }

    // MARK: The tree

    @Test func holdsQuickDraw3DsClasses() throws {
        #expect(Q3ObjectHierarchy.name(of: .box) == "Box" && Q3ObjectHierarchy.type(named: "TriMesh") == .triMesh)
        #expect(Q3ObjectHierarchy.isRegistered(.viewHints) && Q3ObjectHierarchy.isRegistered(name: "WireFrame"))
        #expect(!Q3ObjectHierarchy.isRegistered(name: "NoSuchClass") && Q3ObjectHierarchy.type(named: "NoSuchClass") == nil)
        #expect(Q3ObjectHierarchy.subclasses(of: .light).count == 4)
        #expect(Q3ObjectHierarchy.subclasses(of: .displayGroup).sorted { $0.rawValue < $1.rawValue }
            == [Q3ObjectType.ioProxyDisplayGroup, .orderedDisplayGroup].sorted { $0.rawValue < $1.rawValue })
        // QuickDraw 3D's classes can't be made or taken out through the tree.
        #expect(throws: Q3Error.invalidObjectClass) { try Q3ObjectHierarchy.newObject(ofType: .box) }
        #expect(throws: Q3Error.invalidObjectClass) { try Q3ObjectHierarchy.unregister(.box) }

        // The tree agrees with each class's own hierarchy.
        let objects: [Q3SharedObject] = [
            Q3Box(Q3BoxData()), Q3OrderedDisplayGroup(), Q3LightGroup(), Q3Style(.fill(.edges)), Q3IlluminationShader(.phong),
            Q3Transform(.scale(Q3Vector3D(1, 1, 1))), Q3Light(.ambient), Q3Camera.viewDefault(aspectRatio: 1),
            Q3StateOperator(.push), Q3AttributeSet(), Q3Set(), Q3InteractiveRenderer(), Q3WireFrameRenderer(),
            Q3MemoryStorage(), Q3PathStorage(path: "x"), Q3File(), Q3ViewHints(), Q3EndGroup(),
            Q3UnknownText(objectName: "X", contents: ""), Q3InfoGroup(),
        ]
        for object in objects {
            let hierarchy = Q3ObjectHierarchy.hierarchy(of: object.leafType)
            #expect(hierarchy.last == object.leafType && hierarchy.first == .shared, "\(object.leafType)")
            #expect(hierarchy.allSatisfy(object.isType), "\(object.leafType): \(hierarchy)")
        }
    }

    @Test func addsCustomClasses() throws {
        #expect(Q3ObjectHierarchy.type(named: "SceneTests:Widget") == Widget.type)
        let info = try #require(Q3ObjectHierarchy.classInfo(of: Widget.type))
        #expect(info.isCustom && info.parent == .shape && info.name == "SceneTests:Widget")
        #expect(Q3ObjectHierarchy.hierarchy(of: Widget.type) == [.shared, .shape, Widget.type])
        #expect(Q3ObjectHierarchy.subclasses(of: .shape).contains(Widget.type))
        let made = try #require(try Q3ObjectHierarchy.newObject(ofType: Widget.type) as? Widget)
        #expect(made.size == 1 && made.referenceCount == 1)

        // A type or a name can be registered once, and a parent must be in the tree.
        #expect(throws: Q3Error.invalidObjectType) {
            try Q3ObjectHierarchy.register(Widget.self, name: "SceneTests:Widget2") { Widget(size: 2) }
        }
        #expect(throws: Q3Error.invalidObjectClass) {
            try Q3ObjectHierarchy.register(Orphan.self, name: "SceneTests:Orphan") { Orphan() }
        }
        #expect(throws: Q3Error.invalidObjectName) {
            try Q3ObjectHierarchy.register(Q3ObjectHierarchy.ClassInfo(type: Q3ObjectType("Tzzz"), name: "Box"))
        }
    }

    @Test func takesOutCustomClassesNothingDerivesFrom() throws {
        let parent = Q3ObjectType("Tpar"), child = Q3ObjectType("Tchl")
        try Q3ObjectHierarchy.register(Q3ObjectHierarchy.ClassInfo(type: parent, name: "SceneTests:Parent", parent: .shape))
        try Q3ObjectHierarchy.register(Q3ObjectHierarchy.ClassInfo(type: child, name: "SceneTests:Child", parent: parent))
        #expect(throws: Q3Error.objectClassInUse) { try Q3ObjectHierarchy.unregister(parent) }
        try Q3ObjectHierarchy.unregister(child)
        try Q3ObjectHierarchy.unregister(parent)
        #expect(!Q3ObjectHierarchy.isRegistered(parent) && !Q3ObjectHierarchy.isRegistered(name: "SceneTests:Child"))
        #expect(throws: Q3Error.invalidObjectType) { try Q3ObjectHierarchy.unregister(parent) }
    }

    // MARK: Elements

    @Test func setsHoldCustomElements() throws {
        let type = try Q3ObjectHierarchy.register(element: Tag.self)
        #expect(type.rawValue < 0 && Q3ObjectHierarchy.name(of: type) == Tag.elementName)
        #expect(Q3ObjectHierarchy.classInfo(of: type)?.parent == .element)

        let set = Q3Set()
        #expect(set.leafType == .set)
        #expect(throws: Q3Error.unknownElementType) { try set.add(Stray()) }
        try set.add(Tag(label: "a", count: 1))
        try set.add(Tag(label: "b", count: 2))
        #expect(set.element(Tag.self) == Tag(label: "b", count: 2))
        #expect(set.contains(elementOfType: type) && set.elementTypes == [type])
        #expect(set.element(ofType: type) is Tag)

        let copy = try #require(try set.duplicate() as? Q3Set)
        set.clear(Tag.self)
        #expect(set.element(Tag.self) == nil && copy.element(Tag.self)?.label == "b")
        try set.add(Tag(label: "c", count: 3))
        set.empty()
        #expect(set.elementTypes.isEmpty)
    }

    /// An element type known only by its name, as a C program registers one; its elements say for themselves how
    /// they're copied and whether a metafile holds them.
    @Test func elementTypesAreRegisteredByName() throws {
        struct Counter: Q3CustomElement {
            static let elementName = ""
            var copies = 0
            var isWritten: Bool { false }
            func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {}
            init(from reader: inout Q3MetafileReader) throws(Q3Error) {}
            init() {}
            func duplicate() -> Counter { var copy = self; copy.copies += 1; return copy }
        }
        let type = try Q3ObjectHierarchy.register(elementNamed: "SceneTests:Counter", isAttribute: false, read: nil)
        #expect(Q3ObjectHierarchy.isCustomElement(type) && !Q3ObjectHierarchy.isCustomElement(.box))
        #expect(throws: Q3Error.invalidObjectName) {
            try Q3ObjectHierarchy.register(elementNamed: "SceneTests:Counter", isAttribute: true, read: nil)
        }
        let set = Q3Set()
        #expect(throws: Q3Error.unknownElementType) { try set.add(Counter(), ofType: .box) }
        try set.add(Counter(), ofType: type)
        let copy = try #require(try set.duplicate() as? Q3Set)
        #expect((copy.element(ofType: type) as? Counter)?.copies == 1)

        // A metafile leaves it out.
        let box = Q3Box(Q3BoxData())
        box.set = set
        let read = try Q3Metafile.read(Q3Metafile.write([box]))
        #expect((read.first as? Q3Shape)?.set?.elementTypes.isEmpty ?? true)
    }

    /// Every width of number a C program's read and write methods use, and the objects written inside an element.
    @Test(arguments: MetafileTests.encodings)
    func numbersOfEveryWidthTravel(_ encoding: Metafile3D.Encoding) throws {
        struct Wide: Q3CustomElement, Equatable {
            static let elementName = "SceneTests:Wide"
            var small: Int8 = -3, short: Int16 = -300, big: UInt64 = 0x1_0000_0002, precise: Double = 1.0 / 3
            var inner: String?
            init() {}
            func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
                writer.int8(small)
                writer.int16(short)
                writer.uint64(big)
                writer.int64(-5)
                writer.float64(precise)
                try writer.subObject(.cString) { (inner: inout Q3MetafileWriter) throws(Q3Error) in inner.string("inside") }
            }
            init(from reader: inout Q3MetafileReader) throws(Q3Error) {
                small = try reader.int8()
                short = try reader.int16()
                big = try reader.uint64()
                guard try reader.int64() == -5 else { throw .invalidMetafilePrimitive }
                precise = try reader.float64()
                #expect(reader.nextSubObjectType == .cString && !reader.isAtEndOfSubObjects)
                inner = (try reader.readSubObject() as? Q3CString)?.string
                #expect(reader.isAtEndOfSubObjects)
            }
        }
        try Q3ObjectHierarchy.register(element: Wide.self)
        let box = Q3Box(Q3BoxData())
        try box.add(element: Wide())
        let read = try #require(try Q3Metafile.read(Q3Metafile.write([box], encoding: encoding)).first as? Q3Box)
        let wide = try #require(read.element(Wide.self))
        #expect(wide.small == -3 && wide.short == -300 && wide.big == 0x1_0000_0002 && wide.precise == 1.0 / 3)
        #expect(wide.inner == "inside")
    }

    /// A class known only by its name, as a C program registers one.
    @Test func classesAreRegisteredByName() throws {
        let type = try Q3ObjectHierarchy.register(className: "SceneTests:Named", parent: .shape, read: nil)
        #expect(Q3ObjectHierarchy.hierarchy(of: type) == [.shared, .shape, type])
        #expect(throws: Q3Error.invalidObjectName) {
            try Q3ObjectHierarchy.register(className: "SceneTests:Named", parent: .shape, read: nil)
        }
        #expect(throws: Q3Error.invalidObjectClass) {
            try Q3ObjectHierarchy.register(className: "SceneTests:Orphan", parent: Q3ObjectType("none"), read: nil)
        }
        try Q3ObjectHierarchy.unregister(type)
    }

    @Test func attributeSetsAndShapesHoldThemToo() throws {
        let attributes = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        try attributes.add(Tag(label: "set", count: 4))
        #expect(!attributes.isEmpty && attributes.duplicateSet().element(Tag.self)?.count == 4)
        #expect(attributes.inheriting(from: nil).element(Tag.self)?.label == "set")
        attributes.empty()
        #expect(attributes.isEmpty)

        let shape = Q3Style(.fill(.edges))
        #expect(shape.set == nil && !shape.contains(element: Tag.self))
        try shape.add(element: Tag(label: "shape", count: 5))
        #expect(shape.set?.leafType == .set && shape.element(Tag.self)?.count == 5)
        let copy = try #require(try shape.duplicate() as? Q3Style)
        #expect(copy.element(Tag.self)?.label == "shape" && copy.set !== shape.set)
        shape.clear(element: Tag.self)
        #expect(!shape.contains(element: Tag.self))
    }

    // MARK: Custom attributes

    @Test func customAttributesAreBelowAttribute() throws {
        #expect(Q3ObjectHierarchy.name(of: .attribute) == "Attribute")
        let shade = try #require(Q3ObjectHierarchy.type(named: Shade.elementName))
        #expect(shade.rawValue < 0)
        #expect(Q3ObjectHierarchy.hierarchy(of: shade) == [.element, .attribute, shade])
        let tag = try #require(Q3ObjectHierarchy.type(named: Tag.elementName))
        #expect(Q3ObjectHierarchy.hierarchy(of: tag) == [.element, tag])
        #expect(Q3ObjectHierarchy.subclasses(of: .attribute).contains(shade))
    }

    @Test func customAttributesPassDownWhenTheyInherit() throws {
        let parent = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        try parent.add(Shade(level: 1))
        try parent.add(Pin())
        try parent.add(Tag(label: "parent", count: 1))
        let child = Q3AttributeSet()
        try child.add(Tag(label: "child", count: 2))

        // The parent's Shade passes as its inherited copy; Pin doesn't inherit and Tag isn't an attribute.
        let result = child.inheriting(from: parent)
        #expect(result.element(Shade.self) == Shade(level: 1).inheritedCopy())
        #expect(result.element(Pin.self) == nil)
        #expect(result.element(Tag.self)?.label == "child")
        #expect(Q3AttributeSet().inheriting(from: parent).element(Tag.self) == nil)

        // The child's own attributes win, and one that doesn't inherit stays behind even from the child.
        try child.add(Shade(level: 7))
        try child.add(Pin())
        let again = child.inheriting(from: parent)
        #expect(again.element(Shade.self)?.level == 7 && again.element(Shade.self)?.depth == 1)
        #expect(again.element(Pin.self) == nil)
        #expect(again.diffuseColor == Q3ColorRGB(1, 0, 0))
    }

    @Test func viewsCarryCustomAttributes() throws {
        let view = Q3View()
        let set = Q3AttributeSet()
        try set.add(Shade(level: 3))
        try set.add(Pin())
        try view.startBoundingBox()
        #expect(view.state.attributes.custom(Shade.self) == nil)
        try view.push()
        try view.submit(set)
        #expect(view.state.attributes.custom(Shade.self)?.level == 3)
        #expect(view.state.attributes.custom(Pin.self) == nil)
        try view.pop()
        #expect(view.state.attributes.custom(Shade.self) == nil)
        _ = try view.endBoundingBox()
    }

    // MARK: 3DMF

    @Test(arguments: MetafileTests.encodings)
    func travelThrough3DMF(_ encoding: Metafile3D.Encoding) throws {
        let widget = Widget(size: 2.5)
        widget.name = "Gadget"
        try widget.add(element: Tag(label: "on the widget", count: 6))
        let attributes = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 0, 1))])
        try attributes.add(Tag(label: "in a set", count: 7))
        let box = Q3Box(Q3BoxData(), attributeSet: attributes)
        try box.add(element: Tag(label: "on the box", count: 8))
        let group = Q3DisplayGroup()
        _ = try group.add(box)
        try group.add(element: Tag(label: "on the group", count: 9))

        let bytes = try Q3Metafile.write([widget, group], encoding: encoding)
        let read = try Q3Metafile.read(bytes)
        let readWidget = try #require(read.first as? Widget)
        #expect(readWidget.size == 2.5 && readWidget.name == "Gadget")
        #expect(readWidget.element(Tag.self) == Tag(label: "on the widget", count: 6))
        let readGroup = try #require(read.last as? Q3DisplayGroup)
        #expect(readGroup.element(Tag.self)?.count == 9 && readGroup.objects.count == 1)
        let readBox = try #require(readGroup.objects.first as? Q3Box)
        #expect(readBox.element(Tag.self)?.label == "on the box")
        #expect(readBox.attributeSet?.element(Tag.self) == Tag(label: "in a set", count: 7))
        #expect(readBox.attributeSet?.diffuseColor == Q3ColorRGB(0, 0, 1))

        // Reading objects in groups, the group's element stays with it rather than coming as one of its contents.
        let file = Q3File()
        try file.setStorage(Q3MemoryStorage(bytes))
        try file.openRead()
        file.readGroupState = .objectsInGroup
        var types: [Q3ObjectType] = []
        while let object = try file.readObject() { types.append(object.leafType) }
        #expect(types == [Widget.type, .displayGroup, .box, .endGroup])
    }
}

private extension Q3ObjectHierarchy.ClassInfo {
    init(type: Q3ObjectType, name: String, parent: Q3ObjectType? = .shape) {
        self.init(type: type, name: name, parent: parent, isCustom: true, make: nil, codable: nil, element: nil)
    }
}
