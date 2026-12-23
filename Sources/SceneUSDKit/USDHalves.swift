#if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
import SceneCore

/// A `half`, `GfVec2h`, `GfVec3h`, `GfVec4h` or `GfQuath` by its components' bit patterns, where Swift has no
/// `Float16`. Apple's USDKit has no half-precision types there either, but a layer's half values are kept exactly. A
/// quaternion's real part comes first, as `USDValue.Quath` keeps it.
struct _USDHalves: Hashable, Sendable {
    /// The C++ type OpenUSD keeps the value as.
    var typeName: String
    var bits: [UInt16]

    init(typeName: String, bits: [UInt16]) {
        self.typeName = typeName
        self.bits = bits
    }

    /// Each component rounded to half precision, as `Float16(_:)` rounds it.
    init(typeName: String, _ values: [Double]) { self.init(typeName: typeName, bits: values.map(HalfFloat.bits(from:))) }

    var isScalar: Bool { typeName == "pxr_half::half" }

    /// The components, exactly.
    var values: [Double] { bits.map { Double(HalfFloat.float(fromBits: $0)) } }

    /// The components spelled as Swift spells a `Float16`.
    var descriptions: [String] { bits.map(HalfFloat.description(fromBits:)) }

    /// As `Float16` compares: a zero equals the other zero, and NaN equals nothing.
    static func == (lhs: _USDHalves, rhs: _USDHalves) -> Bool { lhs.typeName == rhs.typeName && lhs.values == rhs.values }

    func hash(into hasher: inout Hasher) {
        hasher.combine(typeName)
        hasher.combine(values)
    }

    /// The value as `USDValue` keeps it.
    static func stored(_ typeName: String, _ values: [Double]) -> USDValue._Stored {
        USDValue._Stored(typeName: typeName, value: _USDHalves(typeName: typeName, values))
    }
}

extension _USDHalves: _VtStreamable {
    var _vtText: String {
        let numbers = values.map(_CPP.number)
        return isScalar ? numbers[0] : "(" + numbers.joined(separator: ", ") + ")"
    }
}
#endif
