import Foundation
import XCTest
@testable import SecureTrashCore

final class SecureEraserTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("SecureTrashTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot, FileManager.default.fileExists(atPath: tempRoot.path) {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testEraseRegularFileMultiPass() async throws {
        let fileURL = tempRoot.appendingPathComponent("secret-notes.txt")
        let payload = Data(repeating: 0x41, count: 64 * 1024) // 64 KiB
        try payload.write(to: fileURL)

        let eraser = SecureEraser()
        let report = await eraser.erase(urls: [fileURL], method: .threePassDoD)

        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertFalse(report.wasCancelled)
        XCTAssertEqual(report.erasedItems, [fileURL.standardizedFileURL])
        XCTAssertEqual(report.filesShredded, 1)
        XCTAssertEqual(report.bytesOverwritten, Int64(payload.count * 3))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testEraseEmptyFile() async throws {
        let emptyURL = tempRoot.appendingPathComponent("empty.bin")
        FileManager.default.createFile(atPath: emptyURL.path, contents: Data())

        let eraser = SecureEraser()
        let report = await eraser.erase(urls: [emptyURL], method: .onePassRandom)

        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertEqual(report.filesShredded, 1)
        XCTAssertEqual(report.bytesOverwritten, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: emptyURL.path))
    }

    func testEraseNestedDirectoryWithUnicodeNames() async throws {
        let folder = tempRoot.appendingPathComponent("Archive 📁", isDirectory: true)
        let subFolder = folder.appendingPathComponent("nested/sub", isDirectory: true)
        try FileManager.default.createDirectory(at: subFolder, withIntermediateDirectories: true)

        let f1 = folder.appendingPathComponent("top secret.pdf")
        let f2 = subFolder.appendingPathComponent("inner résumé.txt")
        try Data(repeating: 0xAA, count: 4096).write(to: f1)
        try Data(repeating: 0xBB, count: 2048).write(to: f2)

        let inspected = try PathSafety.inspect(url: folder)
        XCTAssertTrue(inspected.isDirectory)
        XCTAssertEqual(inspected.sizeBytes, 6144)
        XCTAssertEqual(inspected.fileCount, 2)

        let eraser = SecureEraser()
        let report = await eraser.erase(urls: [folder], method: .onePassZero)

        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertEqual(report.filesShredded, 2)
        XCTAssertEqual(report.bytesOverwritten, 6144)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testEraseSymlinkDoesNotDeleteTarget() async throws {
        let targetURL = tempRoot.appendingPathComponent("keep-me.txt")
        try Data("important".utf8).write(to: targetURL)

        let linkURL = tempRoot.appendingPathComponent("link-to-delete")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetURL)

        let eraser = SecureEraser()
        let report = await eraser.erase(urls: [linkURL], method: .sevenPass)

        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertEqual(report.filesShredded, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: linkURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetURL.path))
        let contents = try Data(contentsOf: targetURL)
        XCTAssertEqual(String(data: contents, encoding: .utf8), "important")
    }

    func testProtectedPathsAreRejected() async {
        let protectedURLs = [
            URL(fileURLWithPath: "/"),
            URL(fileURLWithPath: "/System"),
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: NSHomeDirectory()),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop"),
            tempRoot.appendingPathComponent("does-not-exist")
        ]

        for url in protectedURLs {
            XCTAssertNotNil(PathSafety.rejectionReason(for: url), "Expected rejection for \(url.path)")
        }

        let eraser = SecureEraser()
        let report = await eraser.erase(urls: [URL(fileURLWithPath: "/System")], method: .onePassZero)
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertTrue(report.erasedItems.isEmpty)
    }
}
