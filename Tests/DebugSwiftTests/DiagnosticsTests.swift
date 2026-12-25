import XCTest
@testable import DebugSwift

final class DiagnosticsTests: XCTestCase {
    func testRedactionAndRequestProjection() throws {
        let url = try XCTUnwrap(URL(string: "https://listener:password@example.org/private?token=secret#song"))
        let summary = DiagnosticsReport.request(method: "GET", url: url, status: "503", duration: "1.2 s")
        XCTAssertEqual(summary, "GET example.org · 503 · 1.2 s")
        let cancelled = DiagnosticsReport.request(method: "GET", url: url, status: "0", duration: nil)
        XCTAssertTrue(cancelled.contains("no HTTP response"))
        let log = DiagnosticsReport.log(["retry", "Authorization: Bearer abc", url.absoluteString,
                                         "user@example.org", "cookie=loggedIn", "api_key:xyz", "Finished"])
        for secret in ["abc", "secret", "private", "user@", "loggedIn", "xyz"] {
            XCTAssertFalse(log.contains(secret))
        }
        XCTAssertTrue(log.hasPrefix("retry"))
        XCTAssertTrue(log.hasSuffix("Finished"))
        let tail = DiagnosticsReport.log([String(repeating: "A", count: 150_000), "newest"])
        XCTAssertTrue(tail.hasSuffix("newest"))
        XCTAssertFalse(tail.contains("AAA"))
    }

    @MainActor
    func testSelectionsUseOnlyRequestedSections() async throws {
        let optional = Set(DiagnosticsReport.Section.allCases.filter { !$0.includedByDefault })
        XCTAssertEqual(optional, [.history, .store, .screenshot])
        let report = try await DiagnosticsReport.snapshot(including: [.environment], screenshot: Data([1]))
        XCTAssertEqual(Set(report.sections.keys), [.environment])
        XCTAssertNil(report.screenshot)
        let image = try await DiagnosticsReport.snapshot(including: [.screenshot], screenshot: Data([1]))
        XCTAssertEqual(image.screenshot, Data([1]))
        XCTAssertTrue(image.sections.isEmpty)
    }

    func testArchiveIsPrivateToEachShareAndRemovedAfterwards() throws {
        let source = DiagnosticsReport(sections: [.console: "Reviewed text"])
        let first = try source.archive()
        defer { try? first.remove() }
        var modified = source
        modified.screenshot = Data([1])
        let second = try modified.archive()
        defer { try? second.remove() }
        XCTAssertNotEqual(first.url, second.url)
        let bytes = try Data(contentsOf: first.url)
        XCTAssertEqual(Array(bytes.prefix(4)), [0x50, 0x4b, 3, 4])
        XCTAssertNotNil(bytes.range(of: Data("Report.txt".utf8)))
        XCTAssertNil(bytes.range(of: Data("Screenshot.png".utf8)))
        XCTAssertNotNil(try Data(contentsOf: second.url).range(of: Data("Screenshot.png".utf8)))
        try first.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.url.path))
    }
}
