import XCTest
@testable import HelloSwiftUI

final class HelloSwiftUITests: XCTestCase {
    func testIncrementUpdatesCountAndButtonTitle() {
        var counter = TapCounter()
        XCTAssertEqual(counter.count, 0)
        XCTAssertEqual(counter.buttonTitle, "Tapped 0 times")

        counter.increment()
        counter.increment()

        XCTAssertEqual(counter.count, 2)
        XCTAssertEqual(counter.buttonTitle, "Tapped 2 times")
    }
}
