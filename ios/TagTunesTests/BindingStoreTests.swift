import XCTest
@testable import TagTunes

@MainActor
final class BindingStoreTests: XCTestCase {

    private var tempDirectory: URL!
    private var storeURL: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        storeURL = tempDirectory.appendingPathComponent("bindings.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        try await super.tearDown()
    }

    private func makeRef(_ title: String) -> MusicRef {
        MusicRef(kind: .playlist, identifier: "pl.\(title)", title: title,
                 subtitle: nil, artworkURL: nil, isLibraryItem: true)
    }

    func testUpsertAndRead() {
        let store = BindingStore(fileURL: storeURL)
        let id = TagIdentifier.written(id: UUID())

        store.setAction(.music(makeRef("Bedtime")), for: id)

        XCTAssertEqual(store.bindings.count, 1)
        XCTAssertEqual(store.binding(for: id)?.action, .music(makeRef("Bedtime")))
    }

    func testPersistsAcrossInstances() {
        let id = TagIdentifier.hardware(uid: "04A1B2C3D4E5F6")
        do {
            let store = BindingStore(fileURL: storeURL)
            store.setAction(.joke(category: .space), for: id)
            store.setNickname("Rocket card", for: id)
        }

        let reloaded = BindingStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.binding(for: id)?.action, .joke(category: .space))
        XCTAssertEqual(reloaded.binding(for: id)?.nickname, "Rocket card")
        XCTAssertEqual(reloaded.binding(for: id)?.displayName, "Rocket card")
    }

    func testRegisterIfNeededIsIdempotent() {
        let store = BindingStore(fileURL: storeURL)
        let id = TagIdentifier.written(id: UUID())

        store.setAction(.joke(category: .animals), for: id)
        let existing = store.registerIfNeeded(id)

        XCTAssertEqual(store.bindings.count, 1)
        XCTAssertEqual(existing.action, .joke(category: .animals), "Re-scanning must not wipe an assignment")
    }

    func testRecordPlay() {
        let store = BindingStore(fileURL: storeURL)
        let id = TagIdentifier.written(id: UUID())
        store.setAction(.joke(category: .any), for: id)

        store.recordPlay(of: id)
        store.recordPlay(of: id)

        XCTAssertEqual(store.binding(for: id)?.playCount, 2)
        XCTAssertNotNil(store.binding(for: id)?.lastPlayedAt)
    }

    func testAssignedBindingsExcludesUnassigned() {
        let store = BindingStore(fileURL: storeURL)
        let assigned = TagIdentifier.written(id: UUID())
        let blank = TagIdentifier.written(id: UUID())

        store.setAction(.joke(category: .food), for: assigned)
        store.registerIfNeeded(blank)

        XCTAssertEqual(store.bindings.count, 2)
        XCTAssertEqual(store.assignedBindings.map(\.tagID), [assigned])
    }

    func testRemove() {
        let store = BindingStore(fileURL: storeURL)
        let id = TagIdentifier.written(id: UUID())
        store.setAction(.joke(category: .any), for: id)

        store.remove(id)

        XCTAssertTrue(store.bindings.isEmpty)
        XCTAssertTrue(BindingStore(fileURL: storeURL).bindings.isEmpty)
    }

    /// One unreadable row must not take the rest of the box with it.
    func testUnparseableKeysAreSkippedNotFatal() throws {
        let good = TagIdentifier.written(id: UUID())
        let store = BindingStore(fileURL: storeURL)
        store.setAction(.joke(category: .any), for: good)

        var json = try JSONSerialization.jsonObject(with: Data(contentsOf: storeURL)) as! [String: Any]
        var rows = json["bindings"] as! [String: Any]
        rows["garbage-key"] = rows[good.rawValue]
        json["bindings"] = rows
        try JSONSerialization.data(withJSONObject: json).write(to: storeURL)

        let reloaded = BindingStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.bindings.count, 1)
        XCTAssertNotNil(reloaded.binding(for: good))
    }

    /// A corrupt file is preserved for recovery rather than silently replaced.
    func testCorruptStoreIsArchived() throws {
        try Data("this is not json".utf8).write(to: storeURL)

        let store = BindingStore(fileURL: storeURL)

        XCTAssertTrue(store.bindings.isEmpty)
        XCTAssertNotNil(store.loadError)
        let backup = tempDirectory.appendingPathComponent("bindings.corrupt.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
    }
}
