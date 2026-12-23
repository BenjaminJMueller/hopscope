import XCTest
@testable import BluetoothKit

final class LinkPlausibilityTests: XCTestCase {
    func testHandleZeroIsPlaceholder() {
        XCTAssertFalse(ConnectionHandle.isValid(0))
        XCTAssertTrue(ConnectionHandle.isValid(0x0B))
        XCTAssertTrue(ConnectionHandle.isValid(0x0EFF))
        XCTAssertFalse(ConnectionHandle.isValid(0xFFFF))
    }

    func testManufacturerZeroIsNotEricssonOnModernDevices() {
        XCTAssertNil(AssignedNumbers.manufacturer(0, lmp: 12))
        XCTAssertNil(AssignedNumbers.manufacturer(0, lmp: 0))
        XCTAssertEqual(AssignedNumbers.manufacturer(0, lmp: 1), 0)
        XCTAssertEqual(AssignedNumbers.manufacturer(0x4C, lmp: 12), 0x4C)
    }

    func testVendor() {
        let apple = AssignedNumbers.company(0x004C)
        XCTAssertNotNil(apple)
        XCTAssertEqual(AssignedNumbers.vendor("0x004C", source: nil), apple)
        XCTAssertEqual(AssignedNumbers.vendor("0x05AC", source: nil), apple)
        XCTAssertEqual(AssignedNumbers.vendor("5ac", source: 2), apple)
        XCTAssertNil(AssignedNumbers.vendor("0x046D", source: nil))
        XCTAssertNil(AssignedNumbers.vendor("0x0000", source: 1))
        XCTAssertNil(AssignedNumbers.vendor(nil, source: 1))
    }

    func testByteCounter() {
        var counter = ByteCounter()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        for second in 0 ... 100 { counter.add(kilobitsPerSecond: 256, at: start.addingTimeInterval(Double(second))) }
        XCTAssertEqual(counter.bytes, 3_200_000, accuracy: 0.1)
        counter.add(kilobitsPerSecond: nil, at: start.addingTimeInterval(101))
        counter.add(kilobitsPerSecond: 256, at: start.addingTimeInterval(500))
        XCTAssertEqual(counter.bytes, 3_200_000, accuracy: 0.1)
        counter.add(kilobitsPerSecond: 256, at: start.addingTimeInterval(501))
        XCTAssertEqual(counter.bytes, 3_232_000, accuracy: 0.1)
        XCTAssertEqual(counter.last, start.addingTimeInterval(501))
    }

    func testLegendWraps() {
        XCTAssertEqual(LegendLayout.place([50, 60], in: 300).map(\.row), [0, 0])
        XCTAssertEqual(LegendLayout.place([150, 160], in: 300), [.init(x: 0, row: 0, width: 150), .init(x: 0, row: 1, width: 160)])
        XCTAssertEqual(LegendLayout.place([500], in: 300), [.init(x: 0, row: 0, width: 289)])
        XCTAssertTrue(LegendLayout.place([], in: 300).isEmpty)
    }

    func testRedaction() {
        let text = "Mein Kopfhörer aa:bb:cc:00:11:22 AABBCC001122 01234567-89ab-cdef-0123-456789abcdef handle 0x0B"
        XCTAssertEqual(Redaction.clean(text, names: ["Kopfhörer", "Mein Kopfhörer"]), "[Name 2] [Adresse] [Adresse] [UUID] handle 0x0B")
    }
}
