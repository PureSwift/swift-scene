import SceneCore
import SceneFormats
import SceneGraph

enum USDTransform {
    /// The prim's local transform at `timeCode`: its operations' samples there, or their defaults when they have
    /// none. Without a time code, the defaults, or the first samples when there are none.
    static func matrix(_ prim: USDPrim, at timeCode: Double? = nil) throws(SceneFormatError) -> (matrix: Matrix4x4, reset: Bool) {
        let (operations, reset) = try USDTransformOperation.operations(prim)
        var matrix = Matrix4x4.identity
        for operation in operations {
            matrix *= try operation.matrix(timeCode.map(operation.components) ?? operation.staticValue)
            guard matrix.columnMajorElements.allSatisfy({ $0.isFinite }) else { throw USDRead.invalid("USD transform overflow") }
        }
        return (matrix, reset)
    }

    static func assign(_ matrix: Matrix4x4, to node: Node) throws(SceneFormatError) {
        guard matrix.columnMajorElements.allSatisfy({ $0.isFinite }) else { throw USDRead.invalid("Non-finite USD transform") }
        let decomposed = Transform(matrix: matrix)
        let matches = zip(matrix.columnMajorElements, decomposed.matrix.columnMajorElements).allSatisfy {
            abs($0 - $1) <= 1e-5 * max(1, abs($0))
        }
        if matches { node.localTransform = LocalTransform(transform: decomposed) }
        else {
            // LocalTransform multiplies by inverse(pivot); preserve shear/reflections without lossy TRS decomposition.
            guard let inverse = matrix.inverted, inverse.columnMajorElements.allSatisfy({ $0.isFinite }) else {
                throw .unsupported("Singular USD matrix cannot be represented by SceneGraph")
            }
            node.localTransform = LocalTransform(pivot: inverse)
        }
    }
}
