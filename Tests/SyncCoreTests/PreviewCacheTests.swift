import XCTest
@testable import SyncCore

extension CoreTests {
    private func previewCache(_ partition: URL, named name: String) throws {
        try atomicData(Data("rebuildable".utf8), partition.appendingPathComponent(name + ".noindex/entry"))
        try fm.createSymbolicLink(atPath: partition.appendingPathComponent(name).path,
                                  withDestinationPath: name + ".noindex")
    }

    func testAccountSnapshotAndSwitchRetainPartitionStorageWithoutCacheLinks() throws {
        try selectOfficial(a)
        let partitions = engine.first.appendingPathComponent("Partitions")
        let preview = partitions.appendingPathComponent("launch-preview-session-local_fixture")
        let marker = preview.appendingPathComponent("Local Storage/leveldb/entry")
        let body = Data("account A storage".utf8)
        try atomicData(body, marker)
        try previewCache(preview, named: "Cache")
        try previewCache(preview, named: "Code Cache")
        let ordinary = partitions.appendingPathComponent("launch-preview-older/Cache/entry")
        try atomicData(Data("legacy directory".utf8), ordinary)

        _ = try engine.saveAccount(name: "A")
        let account = try XCTUnwrap(engine.accounts().first)
        let id = try XCTUnwrap(account["id"] as? String)
        let snapshot = try XCTUnwrap(account["snapshot"] as? String)
        let saved = engine.state.appendingPathComponent("accounts/\(id)/\(snapshot)/Partitions")
        let savedPreview = saved.appendingPathComponent(preview.lastPathComponent)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: savedPreview.path), ["Local Storage"])
        XCTAssertEqual(try Data(contentsOf: savedPreview.appendingPathComponent("Local Storage/leveldb/entry")), body)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: preview.appendingPathComponent("Cache").path), "Cache.noindex")

        // Preparing a new login also needs a transaction backup of the live partition.
        _ = try engine.newLogin()
        try login(b, token: "B cookie")
        _ = try engine.saveAccount(name: "B")
        _ = try engine.switchProfile(id: id)
        XCTAssertEqual(try engine.accountID(), a)
        XCTAssertEqual(try Data(contentsOf: marker), body)
        XCTAssertEqual(try Data(contentsOf: ordinary), Data("legacy directory".utf8))
        XCTAssertEqual(try Data(contentsOf: engine.first.appendingPathComponent("Cookies")), Data("test-only".utf8))
        XCTAssertFalse(exists(engine.state.appendingPathComponent("pending.json")))
    }

    func testUndoBackupRestoresPartitionStorageAfterReplacement() throws {
        let live = engine.first.appendingPathComponent("Partitions")
        let partition = live.appendingPathComponent("cowork-file-preview")
        try previewCache(partition, named: "Code Cache")
        let kept = partition.appendingPathComponent("IndexedDB/entry")
        try atomicData(Data("original".utf8), kept)
        let tx = try Transaction(root: engine.state, operation: "fixture")
        try tx.replace(live, with: nil)
        XCTAssertFalse(exists(live))
        try tx.rollback()
        XCTAssertEqual(try Data(contentsOf: kept), Data("original".utf8))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: partition.path), ["IndexedDB"])
    }

    func testOtherLinksRemainRejectedEvenWithRecognizedCachePresent() throws {
        let live = engine.first.appendingPathComponent("Partitions")
        let preview = live.appendingPathComponent("launch-preview-static")
        try previewCache(preview, named: "Cache")
        for (scope, name, target) in [
            (preview, "Code Cache", "unrelated"),
            (preview, "Code Cache", "Code Cache.noindex"), // missing sibling
            (preview, "Preferences", "Cache.noindex"),
            (live.appendingPathComponent("ordinary"), "Cache", "Cache.noindex"),
            (preview.appendingPathComponent("nested"), "Cache", "Cache.noindex")
        ] {
            try privateDir(scope)
            if scope != preview { try privateDir(scope.appendingPathComponent("Cache.noindex")) }
            let link = scope.appendingPathComponent(name)
            try fm.createSymbolicLink(atPath: link.path, withDestinationPath: target)
            XCTAssertThrowsError(try copyLivePartitions(live, to: root.appendingPathComponent(UUID().uuidString)))
            try fm.removeItem(at: link)
        }
        // Strict copy is still used when verifying and restoring saved snapshots.
        XCTAssertThrowsError(try privateCopy(live, root.appendingPathComponent("strict-copy")))
    }
}
