import XCTest
@testable import TagTunes

final class LibbyBridgeTests: XCTestCase {

    func testAcceptsLibbyLinks() {
        XCTAssertNotNil(LibbyBridge.validate("https://libbyapp.com/library/kingcounty/similar-search/query"))
        XCTAssertNotNil(LibbyBridge.validate("https://share.libbyapp.com/title/12345"))
        XCTAssertNotNil(LibbyBridge.validate("  https://libbyapp.com/shelf  "))
    }

    /// A pasted link is the one place a parent's typo becomes a card that
    /// fails at bedtime, so anything off-host is refused at setup time.
    func testRejectsEverythingElse() {
        let rejected = [
            "",
            "libbyapp.com/shelf",                       // no scheme
            "http://libbyapp.com/shelf",                // plaintext
            "https://libbyapp.com.evil.example/shelf",  // suffix confusion
            "https://example.com/libbyapp.com",
            "javascript:alert(1)",
            "not a url at all",
        ]
        for string in rejected {
            XCTAssertNil(LibbyBridge.validate(string), "Expected to reject: \(string)")
        }
    }

    func testSearchURLIncludesTitleAndAuthor() throws {
        let ref = LibbyRef(title: "The Wild Robot", author: "Peter Brown", shareURL: nil)
        let url = try XCTUnwrap(LibbyBridge.searchURL(for: ref))

        XCTAssertEqual(url.host, "libbyapp.com")
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "query" })?.value)
        XCTAssertTrue(query.contains("The Wild Robot"))
        XCTAssertTrue(query.contains("Peter Brown"))
    }

    func testSearchURLWorksWithoutAuthor() throws {
        let ref = LibbyRef(title: "Frog and Toad", author: nil, shareURL: nil)
        XCTAssertNotNil(LibbyBridge.searchURL(for: ref))
    }
}
