/// Serializes a JSON document built from Swift values: dictionaries with `String` keys (written with sorted keys),
/// arrays, strings, `Bool`, the integer types, `Float` and `Double`. Output is compact UTF-8, and the same on every
/// platform, with or without Foundation.
package enum JSONWriter {
    package enum Failure: Error, Equatable {
        case nonfiniteNumber
        case unsupportedValue(String)
    }

    package static func serialize(_ value: Any) throws(Failure) -> [UInt8] {
        var output: [UInt8] = []
        try write(value, to: &output)
        return output
    }

    private static func write(_ value: Any, to output: inout [UInt8]) throws(Failure) {
        switch value {
        case let string as String:
            writeString(string, to: &output)
        case let bool as Bool:
            output += Array((bool ? "true" : "false").utf8)
        case let number as Int: output += Array(String(number).utf8)
        case let number as Int8: output += Array(String(number).utf8)
        case let number as Int16: output += Array(String(number).utf8)
        case let number as Int32: output += Array(String(number).utf8)
        case let number as Int64: output += Array(String(number).utf8)
        case let number as UInt: output += Array(String(number).utf8)
        case let number as UInt8: output += Array(String(number).utf8)
        case let number as UInt16: output += Array(String(number).utf8)
        case let number as UInt32: output += Array(String(number).utf8)
        case let number as UInt64: output += Array(String(number).utf8)
        case let number as Float:
            guard number.isFinite else { throw .nonfiniteNumber }
            output += Array(number.description.utf8)
        case let number as Double:
            guard number.isFinite else { throw .nonfiniteNumber }
            output += Array(number.description.utf8)
        case let dictionary as [String: Any]:
            output.append(UInt8(ascii: "{"))
            for (index, key) in dictionary.keys.sorted().enumerated() {
                if index > 0 { output.append(UInt8(ascii: ",")) }
                writeString(key, to: &output)
                output.append(UInt8(ascii: ":"))
                try write(dictionary[key]!, to: &output)
            }
            output.append(UInt8(ascii: "}"))
        case let array as [Any]:
            output.append(UInt8(ascii: "["))
            for (index, element) in array.enumerated() {
                if index > 0 { output.append(UInt8(ascii: ",")) }
                try write(element, to: &output)
            }
            output.append(UInt8(ascii: "]"))
        default:
            throw .unsupportedValue(String(describing: type(of: value)))
        }
    }

    private static func writeString(_ string: String, to output: inout [UInt8]) {
        let hex = Array("0123456789abcdef".utf8)
        output.append(UInt8(ascii: "\""))
        for byte in string.utf8 {
            switch byte {
            case UInt8(ascii: "\""): output += Array("\\\"".utf8)
            case UInt8(ascii: "\\"): output += Array("\\\\".utf8)
            case 0x0A: output += Array("\\n".utf8)
            case 0x0D: output += Array("\\r".utf8)
            case 0x09: output += Array("\\t".utf8)
            case 0..<0x20: output += Array("\\u00".utf8) + [hex[Int(byte >> 4)], hex[Int(byte & 0xF)]]
            default: output.append(byte)
            }
        }
        output.append(UInt8(ascii: "\""))
    }
}
