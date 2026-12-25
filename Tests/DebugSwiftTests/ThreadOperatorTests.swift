import XCTest
@testable import DebugSwift

@MainActor
final class ThreadOperatorTests: XCTestCase {
    func testCallbacksKeepTheirOwnValuesInSubmissionOrder() async {
        let dispatcher = ThreadOperator()
        let finished = expectation(description: "Last callback delivered")
        var observed: [Int] = []
        for value in 0..<100 {
            dispatcher.execute {
                XCTAssertTrue(Thread.isMainThread)
                observed.append(value)
                if value == 99 { finished.fulfill() }
            }
        }
        XCTAssertTrue(observed.isEmpty)
        let result = await XCTWaiter.fulfillment(of: [finished], timeout: 5)
        XCTAssertEqual(result, .completed)
        XCTAssertEqual(observed, Array(0..<100))
    }
}
