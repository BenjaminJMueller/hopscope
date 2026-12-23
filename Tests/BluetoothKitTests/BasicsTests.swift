import XCTest
@testable import BluetoothKit

final class BasicsTests: XCTestCase {
    func testAddressForms() {
        let a = DeviceAddress("AA:BB:CC:00:11:22")
        XCTAssertEqual(a, DeviceAddress("aa-bb-cc-00-11-22"))
        XCTAssertEqual(a, DeviceAddress(littleEndian: [0x22, 0x11, 0x00, 0xCC, 0xBB, 0xAA]))
        XCTAssertEqual(a?.description, "aa-bb-cc-00-11-22")
        XCTAssertNil(DeviceAddress("aa-bb"))
        XCTAssertNil(DeviceAddress("zz-bb-cc-00-11-22"))
    }

    func testByteReaderStopsAtEnd() {
        var r = ByteReader([0x01, 0x02, 0x03])
        XCTAssertEqual(r.u16le(), 0x0201)
        XCTAssertNil(r.u16le())
        XCTAssertEqual(r.u8(), 3)
        XCTAssertNil(r.u8())
    }

    func testHex() {
        XCTAssertEqual(Hex.bytes("0x0A, 1b"), [0x0A, 0x1B])
        XCTAssertNil(Hex.bytes("0A1"))
        XCTAssertNil(Hex.bytes("+1"))
        XCTAssertEqual(Hex.string([1, 255]), "01 FF")
        XCTAssertTrue(Hex.dump(Array("Hallo".utf8)).hasSuffix("Hallo"))
    }

    func testLinkQualityLine() {
        let line = "2026-12-22 21:00:00.000 I bluetoothd[1:2] LMPv 12, AuLQ [{Time: 2026-12-22 20:59:59.500, DvNm 'Kopfhörer', BtRt 256 Kbps, Codc AAC-LC, Freq 2.4GHz, JtBf 120 ms, NsFl -92, RtmR 3%, RSSI -48, SNR 44},{DvNm 'Stumm', BtRt 0 Kbps, RSSI 0}]"
        let s = LinkQualityLog.parse(line: line)
        XCTAssertEqual(s.count, 2)
        XCTAssertEqual(s[0].bitrateKbps, 256)
        XCTAssertEqual(s[0].codec, "AAC-LC")
        XCTAssertEqual(s[0].retransmissionPercent, 3)
        XCTAssertEqual(s[0].rssi, -48)
        XCTAssertEqual(s[0].noiseFloor, -92)
        XCTAssertNotNil(s[0].timestamp)
        XCTAssertTrue(s[0].isStreaming)
        XCTAssertFalse(s[1].isStreaming)
        XCTAssertNil(s[1].rssi)
        XCTAssertTrue(LinkQualityLog.parse(line: "ohne Block").isEmpty)
    }

    func testSystemProfile() throws {
        let json = #"{"SPBluetoothDataType":[{"controller_properties":{"controller_chipset":"BCM_4388","controller_state":"attrib_on"},"device_connected":[{"Kopfhörer":{"device_address":"AA:BB:CC:00:11:22","device_rssi":"-50"}}],"device_not_connected":[{"Maus":{"device_address":"AA:BB:CC:00:11:23"}}]}]}"#
        let p = try XCTUnwrap(SystemProfile.parse(Data(json.utf8)))
        XCTAssertEqual(p.controller["controller_chipset"], "BCM_4388")
        XCTAssertEqual(p.devices.map(\.name), ["Kopfhörer", "Maus"])
        XCTAssertEqual(p.devices[0].rssi, -50)
        XCTAssertTrue(p.devices[0].isConnected)
        XCTAssertFalse(p.devices[1].isConnected)
        XCTAssertNil(SystemProfile.parse(Data("{}".utf8)))
    }

    func testTimeSeries() {
        var t = TimeSeries(capacity: 3)
        for v in [1.0, nil, 3, 5] { t.append(v) }
        XCTAssertEqual(t.points.count, 3)
        XCTAssertEqual(t.average, 4)
        XCTAssertEqual(t.minimum, 3)
        XCTAssertEqual(t.last, 5)
    }
}

final class NamesTests: XCTestCase {
    func testOpcodeParts() {
        XCTAssertEqual(HCINames.opcode(group: 0x05, command: 0x05), 0x1405)
        XCTAssertEqual(HCINames.group(0x1405), 5)
        XCTAssertEqual(HCINames.commandField(0x1405), 5)
        XCTAssertEqual(HCINames.command(0x1405), "Read RSSI")
        XCTAssertNotNil(HCINames.event(0x0E))
        XCTAssertNil(HCINames.command(0x7FFF))
    }

    func testFeatureBits() {
        XCTAssertEqual(LMPFeatures.names.count, 64)
        XCTAssertEqual(LMPFeatures.names[51], "Secure Simple Pairing")
        XCTAssertTrue(LMPFeatures.isSet(9, in: [0, 2]))
        XCTAssertFalse(LMPFeatures.isSet(20, in: [0, 2]))
    }

    func testAFHMap() throws {
        let a = try XCTUnwrap(AFHMap([1] + [UInt8](repeating: 0, count: 9)))
        let b = try XCTUnwrap(AFHMap([UInt8](repeating: 0, count: 9) + [0x40]))
        XCTAssertTrue(a.isUsed(0))
        XCTAssertTrue(b.isUsed(78))
        XCTAssertFalse(b.isUsed(79))
        XCTAssertEqual(AFHMap.composite([a, b])?.usedCount, 2)
        XCTAssertNil(AFHMap([1]))
        XCTAssertNil(AFHMap.composite([]))
    }
}
