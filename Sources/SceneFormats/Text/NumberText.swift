import SceneCore

extension Float {

    /// The value as C's `%g` writes it: six significant digits, trailing zeros dropped, and an exponent below 1e-4 or
    /// from 1e6. Negative zero keeps its sign, as `%g` does. FoundationEssentials has no `String(format:)`, and text
    /// formats written for other tools expect this.
    package var gText: String {
        Double(self).gText
    }
}

extension Double {

    /// See `Float.gText`.
    package var gText: String {
        if isNaN { return "nan" }
        if isInfinite { return self < 0 ? "-inf" : "inf" }
        if self == 0 { return sign == .minus ? "-0" : "0" }
        let negative = self < 0
        let magnitude = Swift.abs(self)
        var exponent = Int((Elementary.log10(magnitude)).rounded(.down))
        // Six significant digits, rounded half away from zero as printf does on the decimal.
        var digits = (magnitude / Elementary.pow(10, Double(exponent - 5))).rounded(.toNearestOrAwayFromZero)
        if digits >= 1_000_000 {
            digits = (digits / 10).rounded(.toNearestOrAwayFromZero)
            exponent += 1
        } else if digits < 100_000 {
            exponent -= 1
            digits = (magnitude / Elementary.pow(10, Double(exponent - 5))).rounded(.toNearestOrAwayFromZero)
        }
        var text = String(Int(digits))
        let body: String
        if exponent < -4 || exponent >= 6 {
            text.insert(".", at: text.index(after: text.startIndex))
            body = Self.trimmed(text) + "e" + (exponent < 0 ? "-" : "+") + (Swift.abs(exponent) < 10 ? "0" : "")
                + String(Swift.abs(exponent))
        } else if exponent >= 0 {
            text.insert(".", at: text.index(text.startIndex, offsetBy: exponent + 1))
            body = Self.trimmed(text)
        } else {
            body = Self.trimmed("0." + String(repeating: "0", count: -exponent - 1) + text)
        }
        return negative ? "-" + body : body
    }

    private static func trimmed(_ text: String) -> String {
        guard text.contains(".") else { return text }
        var text = Substring(text)
        while text.last == "0" { text = text.dropLast() }
        if text.last == "." { text = text.dropLast() }
        return String(text)
    }
}
