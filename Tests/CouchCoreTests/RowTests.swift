import XCTest
@testable import CouchCore

final class RowTests: XCTestCase {
    func w(_ id: UInt32, _ pid: Int32 = 1, x: Int = 0) -> WindowOrder.Window { .init(id: id, pid: pid, frame: [x, 0, 10, 10]) }

    func testWindowKeepsItsPlaceWhenItsTabChanges() {
        var o = WindowOrder()
        XCTAssertEqual(o.sort([w(1, x: 0), w(5, x: 50), w(7, x: 90)]), [0, 1, 2])
        // First window switched to a tab whose window ID is higher than all the others.
        XCTAssertEqual(o.sort([w(5, x: 50), w(9, x: 0), w(7, x: 90)]), [1, 0, 2])
        // And back again, after moving on screen.
        XCTAssertEqual(o.sort([w(7, x: 90), w(5, x: 50), w(1, x: 30)]), [2, 1, 0])
    }

    func testNewWindowGoesLastAndClosedOneLeaves() {
        var o = WindowOrder()
        _ = o.sort([w(5, 1), w(6, 2)])
        XCTAssertEqual(o.sort([w(2, 3), w(6, 2), w(5, 1)]), [2, 1, 0])
        XCTAssertEqual(o.sort([w(2, 3), w(6, 2)]), [1, 0])
    }

    func testRowStopsAtEnds() {
        XCTAssertEqual(Row.next(0, 1, count: 3), 1); XCTAssertNil(Row.next(2, 1, count: 3))
        XCTAssertNil(Row.next(0, -1, count: 3)); XCTAssertNil(Row.next(0, 1, count: 0))
    }
}
