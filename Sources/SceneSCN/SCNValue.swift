import Foundation

// SceneKit's vectors and matrices in Foundation's `NSValue`, which its API takes arrays of.

extension NSValue {

    private func read<T>(_ initial: T, type: String) -> T {
        guard String(cString: objCType) == type else { return initial }
        var value = initial
        withUnsafeMutableBytes(of: &value) { bytes in
            // As many bytes as its type has; Foundation outside Apple's platforms hasn't the form that takes a size.
            getValue(bytes.baseAddress!)
        }
        return value
    }

    public convenience init(scnVector3 value: SCNVector3) {
        let floats = (value.x, value.y, value.z)
        self.init(floats: floats, type: "[3f]")
    }

    public convenience init(scnVector4 value: SCNVector4) {
        let floats = (value.x, value.y, value.z, value.w)
        self.init(floats: floats, type: "[4f]")
    }

    public convenience init(scnMatrix4 value: SCNMatrix4) {
        self.init(floats: value, type: "[16f]")
    }

    /// Its type is an array of floats, whose size `NSValue` knows on every platform, where it may not a structure's.
    private convenience init<T>(floats: T, type: String) {
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
        pointer.initialize(to: floats)
        defer { pointer.deallocate() }
        self.init(bytes: pointer, objCType: type)
    }

    /// The vector it was made with; zero for a value of anything else.
    public var scnVector3Value: SCNVector3 {
        let floats = read((Float(0), Float(0), Float(0)), type: "[3f]")
        return SCNVector3(floats.0, floats.1, floats.2)
    }

    /// The vector it was made with; zero for a value of anything else.
    public var scnVector4Value: SCNVector4 {
        let floats = read((Float(0), Float(0), Float(0), Float(0)), type: "[4f]")
        return SCNVector4(floats.0, floats.1, floats.2, floats.3)
    }

    /// The matrix it was made with; the identity for a value of anything else.
    public var scnMatrix4Value: SCNMatrix4 {
        read(SCNMatrix4Identity, type: "[16f]")
    }
}
