import Testing
@testable import SceneFormats

@Suite struct PortableTextTests {
    @Test func percentEncodingKeepsOnlyAllowedASCII() {
        #expect("a b/c.png".percentEncoded(allowing: .unreservedAndSlash) == "a%20b/c.png")
        #expect("a b/c.png".percentEncoded(allowing: .unreserved) == "a%20b%2Fc.png")
        #expect("x:y@z;w".percentEncoded(allowing: .urlPath) == "x:y@z;w")
        #expect("50%".percentEncoded(allowing: .urlPath) == "50%25")
        // Non-ASCII text is encoded byte by byte, in uppercase hex.
        #expect("é".percentEncoded(allowing: .urlPath) == "%C3%A9")
    }

    @Test func percentDecodingRejectsMalformedInput() {
        #expect("a%20b%2fc".percentDecoded == "a b/c")
        #expect("%C3%A9".percentDecoded == "é")
        #expect("plain".percentDecoded == "plain")
        #expect("bad%2".percentDecoded == nil)
        #expect("bad%zz".percentDecoded == nil)
        // A lone continuation byte isn't UTF-8.
        #expect("%80".percentDecoded == nil)
    }

    @Test func percentEncodingRoundTrips() {
        for text in ["", "textures/albedo map.png", "ünïcödé/路径.jpg", "100% done"] {
            #expect(text.percentEncoded(allowing: .unreservedAndSlash).percentDecoded == text)
        }
    }

    @Test func trimmingWhitespace() {
        #expect("  Y_UP\n\t".trimmingWhitespace == "Y_UP")
        #expect("a b".trimmingWhitespace == "a b")
        #expect(" \n ".trimmingWhitespace == "")
        #expect("".trimmingWhitespace == "")
    }

    @Test func substringSearch() throws {
        let text = "<a>value</a> tail"[...]
        let range = try #require(text.firstRange(ofText: "</a>"))
        #expect(text[..<range.lowerBound] == "<a>value")
        #expect(text[range.upperBound...] == " tail")
        #expect(text.firstRange(ofText: "missing") == nil)
        #expect("aab"[...].firstRange(ofText: "ab").map { "aab"[$0] } == "ab")
    }

    @Test func jsonWriterSortsKeysAndEscapes() throws {
        let document: [String: Any] = [
            "b": [1, 2.5, Float(0.1)] as [Any],
            "a": ["nested": true, "text": "quote \" slash \\ newline \n tab \t bell \u{07}"],
            "c": "/path",
        ]
        let json = String(decoding: try JSONWriter.serialize(document), as: UTF8.self)
        #expect(json == #"{"a":{"nested":true,"text":"quote \" slash \\ newline \n tab \t bell \u0007"},"b":[1,2.5,0.1],"c":"/path"}"#)
    }

    @Test func jsonWriterRejectsWhatJSONCannotHold() {
        #expect(throws: JSONWriter.Failure.nonfiniteNumber) { try JSONWriter.serialize([Double.nan]) }
        #expect(throws: JSONWriter.Failure.nonfiniteNumber) { try JSONWriter.serialize(["x": Float.infinity]) }
        #expect(throws: JSONWriter.Failure.self) { try JSONWriter.serialize([SIMD2<Float>(1, 2)]) }
    }
}
