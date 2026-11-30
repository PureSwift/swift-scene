// String operations the codecs need that FoundationEssentials lacks, written over UTF-8 so they behave the same on
// every platform, with or without Foundation.

/// ASCII bytes a percent-encoded URI component keeps literally.
package struct URIAllowedBytes: Sendable {
    private let allowed: [Bool]

    package init(_ characters: String) {
        var allowed = [Bool](repeating: false, count: 128)
        for byte in characters.utf8 where byte < 128 { allowed[Int(byte)] = true }
        self.allowed = allowed
    }

    package func contains(_ byte: UInt8) -> Bool { byte < 128 && allowed[Int(byte)] }

    /// RFC 3986 unreserved characters: letters, digits and `-._~`.
    package static let unreserved = URIAllowedBytes(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    /// Unreserved characters and `/`.
    package static let unreservedAndSlash = URIAllowedBytes(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")
    /// The characters a URL path keeps literally: unreserved, sub-delimiters, `:`, `@` and `/`.
    package static let urlPath = URIAllowedBytes(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~!$&'()*+,;=:@/")
}

extension String {
    /// The string's UTF-8 with every byte outside `allowed` written as `%XX` (uppercase hex).
    package func percentEncoded(allowing allowed: URIAllowedBytes) -> String {
        let hex = Array("0123456789ABCDEF".utf8)
        var output: [UInt8] = []
        output.reserveCapacity(utf8.count)
        for byte in utf8 {
            if allowed.contains(byte) {
                output.append(byte)
            } else {
                output += [UInt8(ascii: "%"), hex[Int(byte >> 4)], hex[Int(byte & 0xF)]]
            }
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// The string with `%XX` sequences decoded, or nil if one is malformed or the result isn't valid UTF-8.
    package var percentDecoded: String? {
        func value(_ byte: UInt8) -> UInt8? {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
            case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
            case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
            default: nil
            }
        }
        let bytes = Array(utf8)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%") {
                guard index + 2 < bytes.count, let high = value(bytes[index + 1]), let low = value(bytes[index + 2]) else {
                    return nil
                }
                output.append(high << 4 | low)
                index += 3
            } else {
                output.append(bytes[index])
                index += 1
            }
        }
        // Decoding replaces invalid UTF-8, so a result that doesn't re-encode to the same bytes was invalid.
        let decoded = String(decoding: output, as: UTF8.self)
        return decoded.utf8.elementsEqual(output) ? decoded : nil
    }

    /// The string without leading and trailing Unicode whitespace and newlines.
    package var trimmingWhitespace: String {
        let isSpace: (Character) -> Bool = { $0.isWhitespace || $0.isNewline }
        guard let start = firstIndex(where: { !isSpace($0) }), let end = lastIndex(where: { !isSpace($0) }) else {
            return ""
        }
        return String(self[start...end])
    }
}

extension Substring {
    /// The first range of `target`'s characters in the substring, or nil.
    package func firstRange(ofText target: String) -> Range<Index>? {
        guard !target.isEmpty else { return startIndex..<startIndex }
        let first = target.first!
        var candidate = startIndex
        while let start = self[candidate...].firstIndex(of: first) {
            if self[start...].hasPrefix(target) {
                return start..<index(start, offsetBy: target.count)
            }
            candidate = index(after: start)
        }
        return nil
    }
}
