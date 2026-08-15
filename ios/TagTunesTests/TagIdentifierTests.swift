import XCTest
@testable import TagTunes

final class TagIdentifierTests: XCTestCase {

    func testRawValueRoundTrips() {
        let hardware = TagIdentifier.hardware(uid: "04A1B2C3D4E5F6")
        let written = TagIdentifier.written(id: UUID())

        XCTAssertEqual(TagIdentifier(rawValue: hardware.rawValue), hardware)
        XCTAssertEqual(TagIdentifier(rawValue: written.rawValue), written)
    }

    func testRejectsMalformedRawValues() {
        XCTAssertNil(TagIdentifier(rawValue: ""))
        XCTAssertNil(TagIdentifier(rawValue: "nope"))
        XCTAssertNil(TagIdentifier(rawValue: "tag:not-a-uuid"))
        XCTAssertNil(TagIdentifier(rawValue: "uid:XYZ"))
        XCTAssertNil(TagIdentifier(rawValue: "uid:04A"))   // odd number of hex digits
    }

    func testUIDNormalization() {
        XCTAssertEqual(TagIdentifier.normalizeUID("04:a1:b2"), "04A1B2")
        XCTAssertEqual(TagIdentifier.normalizeUID("04-a1-b2"), "04A1B2")
        XCTAssertEqual(TagIdentifier.normalizeUID("04 a1 b2"), "04A1B2")
        XCTAssertNil(TagIdentifier.normalizeUID("hello!"))
    }

    func testUIDFromBytes() {
        let bytes = Data([0x04, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6])
        XCTAssertEqual(TagIdentifier(uidBytes: bytes), .hardware(uid: "04A1B2C3D4E5F6"))
    }

    /// A short or absurd UID would let two physical stickers collide onto one
    /// binding, so it's refused rather than padded.
    func testRejectsImplausibleUIDLengths() {
        XCTAssertNil(TagIdentifier(uidBytes: Data([0x01, 0x02])))
        XCTAssertNil(TagIdentifier(uidBytes: Data(repeating: 0, count: 32)))
    }

    // MARK: - Deep links

    func testDeepLinkRoundTrip() {
        let id = TagIdentifier.written(id: UUID())
        let url = try! XCTUnwrap(TagDeepLink.url(for: id))
        XCTAssertEqual(url.scheme, "tagtunes")
        XCTAssertEqual(TagDeepLink.identifier(from: url), id)
    }

    func testDeepLinkRoundTripForHardwareID() {
        let id = TagIdentifier.hardware(uid: "04A1B2C3D4E5F6")
        let url = try! XCTUnwrap(TagDeepLink.url(for: id))
        XCTAssertEqual(TagDeepLink.identifier(from: url), id)
    }

    /// A tag is untrusted input: anyone can write a sticker and leave it in a
    /// toy box. A URL that isn't ours must resolve to nothing at all.
    func testForeignURLsAreRejected() {
        let hostile = [
            "https://example.com/tag/tag:1234",
            "tagtunes://play/something",
            "tagtunes://tag/",
            "tagtunes://tag/uid:NOTHEX",
            "othertagapp://tag/tag:1234",
            "javascript:alert(1)",
            "file:///etc/passwd",
        ]
        for string in hostile {
            let url = URL(string: string)
            XCTAssertNil(url.flatMap(TagDeepLink.identifier(from:)), "Expected nil for \(string)")
        }
    }

    func testSchemeIsCaseInsensitive() {
        let url = try! XCTUnwrap(URL(string: "TagTunes://TAG/tag:\(UUID().uuidString)"))
        XCTAssertNotNil(TagDeepLink.identifier(from: url))
    }
}
