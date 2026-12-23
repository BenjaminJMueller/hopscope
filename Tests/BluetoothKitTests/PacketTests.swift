import XCTest
@testable import BluetoothKit

final class PacketTests: XCTestCase {
    // MARK: Hilfen

    private func hex(_ text: String) -> [UInt8] {
        guard let bytes = Hex.bytes(text) else {
            XCTFail("Ungültiger Hexwert: \(text)")
            return []
        }
        return bytes
    }

    private func packet(_ kind: PacketKind, _ bytes: [UInt8]) -> LoggedPacket {
        LoggedPacket(id: 0, time: Date(timeIntervalSince1970: 0), kind: kind, payload: bytes)
    }

    private func decode(_ decoder: HCIDecoder, _ kind: PacketKind, _ text: String) -> DecodedPacket {
        decoder.decode(packet(kind, hex(text)))
    }

    private func find(_ name: String, _ fields: [DecodedField]) -> DecodedField? {
        for field in fields {
            if field.name == name { return field }
            if let match = find(name, field.children) { return match }
        }
        return nil
    }

    // MARK: Dateiformate

    private let resetComplete = "0E 04 01 03 0C 00"

    func testPacketLoggerBigEndian() throws {
        let bytes = hex("0000000F 5F5E1000 0007A120 01") + hex(resetComplete)
        let packets = try PacketLog.read(Data(bytes))
        XCTAssertEqual(packets.count, 1)
        XCTAssertEqual(packets.first?.kind, .event)
        XCTAssertEqual(packets.first?.payload, hex(resetComplete))
        XCTAssertEqual(packets.first?.time.timeIntervalSince1970 ?? 0, 1_600_000_000.5, accuracy: 0.000_01)
    }

    func testPacketLoggerLittleEndian() throws {
        let bytes = hex("0F000000 00105E5F 20A10700 01") + hex(resetComplete)
        let packets = try PacketLog.read(Data(bytes))
        XCTAssertEqual(packets.count, 1)
        XCTAssertEqual(packets.first?.payload, hex(resetComplete))
        XCTAssertEqual(packets.first?.time.timeIntervalSince1970 ?? 0, 1_600_000_000.5, accuracy: 0.000_01)
    }

    func testTruncatedFileKeepsEarlierPackets() throws {
        let record = hex("0000000F 5F5E1000 0007A120 01") + hex(resetComplete)
        let bytes: [UInt8] = record + record + Array(record.dropLast(3))
        let packets = try PacketLog.read(Data(bytes))
        XCTAssertEqual(packets.count, 2)
        XCTAssertEqual(packets.map { $0.id }, [0, 1])
    }

    func testDataSliceIsRead() throws {
        let record = hex("0000000F 5F5E1000 0007A120 01") + hex(resetComplete)
        let padding: [UInt8] = [0xFF, 0xFF]
        let data = Data(padding + record)
        XCTAssertEqual(try PacketLog.read(data.dropFirst(2)).count, 1)
    }

    func testSnoopH4() throws {
        let header = hex("6274736E6F6F7000 00000001 000003EA")
        // 7 Bytes, Flags 3 (empfangen, Event), keine Verluste, 1.6 Mrd. s nach 1970 plus 0.5 s
        let record = hex("00000007 00000007 00000003 00000000 00E28CE416DB2120 04") + hex(resetComplete)
        let packets = try PacketLog.read(Data(header + record))
        XCTAssertEqual(packets.count, 1)
        XCTAssertEqual(packets.first?.kind, .event)
        XCTAssertEqual(packets.first?.payload, hex(resetComplete))
        XCTAssertEqual(packets.first?.time.timeIntervalSince1970 ?? 0, 1_600_000_000.5, accuracy: 0.000_01)
    }

    func testSnoopUnencapsulated() throws {
        let header = hex("6274736E6F6F7000 00000001 000003E9")
        let record = hex("00000003 00000003 00000002 00000000 00E28CE416DB2120 030C00")
        let packets = try PacketLog.read(Data(header + record))
        XCTAssertEqual(packets.first?.kind, .command)
        XCTAssertEqual(packets.first?.payload, [0x03, 0x0C, 0x00])
    }

    func testUnknownFormatThrows() {
        XCTAssertThrowsError(try PacketLog.read(Data("Dies ist keine Aufzeichnung.".utf8)))
        XCTAssertThrowsError(try PacketLog.read(Data()))
        XCTAssertThrowsError(try PacketLog.read(Data(hex("6274736E6F6F7000 00000001 00000001"))))
    }

    func testWriterRoundTrip() throws {
        let time = Date(timeIntervalSince1970: 1_700_000_000.123_456)
        let kinds: [PacketKind] = [
            .command, .event, .aclSent, .aclReceived, .scoSent, .scoReceived, .isoSent, .isoReceived,
            .note("Power"), .note("New Controller"), .other(0x0A), .other(0x0B),
        ]
        var packets: [LoggedPacket] = []
        for (index, kind) in kinds.enumerated() {
            packets.append(LoggedPacket(id: index, time: time, kind: kind, payload: [UInt8(index), 1, 2]))
        }
        let result = try PacketLog.read(PacketLog.writePacketLogger(packets))
        XCTAssertEqual(result.map { $0.kind }, kinds)
        XCTAssertEqual(result.map { $0.payload }, packets.map { $0.payload })
        for packet in result {
            XCTAssertEqual(packet.time.timeIntervalSince1970, time.timeIntervalSince1970, accuracy: 0.000_002)
        }
    }

    // MARK: HCI

    /// Ein Schreibfehler in den Tabellen ließe Parameter sonst stillschweigend weg.
    func testTablesParse() {
        for row in HCITables.rows(HCITableText.commands) {
            for column in row.dropFirst(2) { XCTAssertNotNil(HCITables.parameters(column), row[0] + ": " + column) }
        }
        for row in HCITables.rows(HCITableText.events) + HCITables.rows(HCITableText.leEvents) {
            for column in row.dropFirst(2) { XCTAssertNotNil(HCITables.parameters(column), row[0] + ": " + column) }
        }
        XCTAssertGreaterThan(HCITables.commands.count, 350)
        XCTAssertEqual(HCITables.commands[0x1405]?.name, "Read RSSI")
        XCTAssertEqual(HCITables.enumerations["role"]?[1], "Peripheral")
    }

    func testCommandComplete() {
        let result = decode(HCIDecoder(), .event, resetComplete)
        XCTAssertEqual(result.proto, "HCI")
        XCTAssertEqual(result.title, "Command Complete [0C03] - Reset - Success")
        XCTAssertFalse(result.isError)
    }

    func testFailedCommandComplete() {
        // Nur der Status, Handle und RSSI fehlen: erlaubt, aber ein Fehler
        let result = decode(HCIDecoder(), .event, "0E 04 01 05 14 02")
        XCTAssertTrue(result.isError)
        XCTAssertNil(find("Malformed", result.fields))
        XCTAssertEqual(result.title, "Command Complete [1405] - Read RSSI - Unknown Connection Identifier")
    }

    func testReadRSSI() {
        let decoder = HCIDecoder()
        let command = decode(decoder, .command, "05 14 02 0B 00")
        XCTAssertEqual(command.title, "[1405] Read RSSI - Connection Handle: 0x000B")
        XCTAssertEqual(command.handle, 0x000B)

        let result = decode(decoder, .event, "0E 07 01 05 14 00 0B 00 C8")
        XCTAssertEqual(find("RSSI", result.fields)?.value, "-56 dBm")
        XCTAssertEqual(result.title,
                       "Command Complete [1405] - Read RSSI - Success - Connection Handle: 0x000B - RSSI: -56 dBm")
    }

    func testCompletedPacketsRepeat() {
        let result = decode(HCIDecoder(), .event, "13 09 02 0B 00 01 00 0C 00 03 00")
        XCTAssertFalse(result.isError)
        XCTAssertEqual(find("[2]", result.fields)?.children.last?.value, "3")
    }

    // MARK: Verbindung, L2CAP und SDP

    private let sdpResponse = """
        1D 00 41 00 07 00 01 00 18 00 15 35 13 35 11 09 00 01 35 03 19 11 0B 09 01 00 25 04 54 65 73 74 00
        """

    /// Verbindet und öffnet den SDP-Kanal (hier 0x0041, dort 0x0060).
    private func connectedDecoder() -> HCIDecoder {
        let decoder = HCIDecoder()
        let connection = decode(decoder, .event, "03 0B 00 0B 00 22 11 00 CC BB AA 01 00")
        XCTAssertEqual(connection.address?.description, "aa-bb-cc-00-11-22")
        XCTAssertFalse(connection.isError)

        let request = decode(decoder, .aclSent, "0B 20 0C 00 08 00 01 00 02 01 04 00 01 00 41 00")
        XCTAssertEqual(request.title, "L2CAP Connection Request - PSM: SDP (0x0001), Source CID: 0x0041")
        XCTAssertEqual(request.address?.description, "aa-bb-cc-00-11-22")

        let response = decode(decoder, .aclReceived, "0B 20 10 00 0C 00 01 00 03 01 08 00 60 00 41 00 00 00 00 00")
        XCTAssertFalse(response.isError)
        return decoder
    }

    func testSDPOnDynamicChannel() {
        let decoder = connectedDecoder()
        let request = decode(decoder, .aclSent, """
            0B 20 18 00 14 00 60 00 06 00 01 00 0F 35 03 19 11 0B 03 F0 35 05 0A 00 00 FF FF 00
            """)
        XCTAssertEqual(request.proto, "SDP")
        XCTAssertEqual(find("Attribute ID List", request.fields)?.value, "0x0000 to 0xFFFF")
        XCTAssertFalse(request.isError)

        let response = decoder.decode(packet(.aclReceived, hex("0B 20 21 00") + hex(sdpResponse)))
        XCTAssertEqual(response.title, "SDP Service Search Attribute Response - Test")
        XCTAssertEqual(response.handle, 0x000B)
        XCTAssertNotNil(find("ServiceClassIDList (0x0001)", response.fields))
        XCTAssertFalse(response.isError)
    }

    func testFragmentedACL() {
        let decoder = connectedDecoder()
        let whole = hex(sdpResponse)
        XCTAssertEqual(whole.count, 33)
        let first = decoder.decode(packet(.aclReceived, hex("0B 20 0A 00") + Array(whole[0 ..< 10])))
        XCTAssertEqual(first.title, "ACL Fragment - Channel ID: 0x0041 - 10 of 33 bytes")
        let last = decoder.decode(packet(.aclReceived, hex("0B 10 17 00") + Array(whole[10...])))
        XCTAssertEqual(last.title, "SDP Service Search Attribute Response - Test")

        let orphan = decode(decoder, .aclReceived, "0B 10 01 00 FF")
        XCTAssertTrue(orphan.isError)
    }

    func testDisconnectForgetsHandle() {
        let decoder = connectedDecoder()
        let result = decode(decoder, .event, "05 04 00 0B 00 13")
        XCTAssertEqual(result.address?.description, "aa-bb-cc-00-11-22")
        XCTAssertNil(decoder.address(forHandle: 0x000B))
    }

    func testDataElements() {
        XCTAssertEqual(DataElement.parse(hex("35 03 19 11 0B")), .sequence([.uuid(BluetoothUUID(0x110B))]))
        XCTAssertEqual(DataElement.parse(hex("10 FF")), .signed(-1, size: 1))
        XCTAssertEqual(DataElement.parse(hex("0A 00 01 00 00")), .unsigned(65_536, size: 4))
        XCTAssertNil(DataElement.parse(hex("35 05 19 11 0B")))

        var nested: [UInt8] = []
        for _ in 0 ..< 40 { nested = [0x35, UInt8(nested.count)] + nested }
        XCTAssertNil(DataElement.parse(nested))
    }

    // MARK: ATT

    func testAttributeNames() {
        let decoder = HCIDecoder()
        let connection = decode(decoder, .event, "3E 13 01 00 40 00 00 01 06 05 04 03 02 C1 18 00 00 00 48 00 00")
        XCTAssertEqual(connection.address?.description, "c1-02-03-04-05-06")
        XCTAssertEqual(find("Connection Interval", connection.fields)?.value, "24 (30 ms)")

        _ = decode(decoder, .aclSent, "40 00 0B 00 07 00 04 00 08 01 00 FF FF 03 28")
        let declaration = decode(decoder, .aclReceived, "40 20 0D 00 09 00 04 00 09 07 02 00 12 03 00 19 2A")
        XCTAssertTrue(declaration.title.contains("Battery Level (0x2A19), Value Handle: 0x0003, Read | Notify"))

        let request = decode(decoder, .aclSent, "40 00 07 00 03 00 04 00 0A 03 00")
        XCTAssertEqual(request.title, "ATT Read Request - Handle: 0x0003 (Battery Level)")
        let response = decode(decoder, .aclReceived, "40 20 06 00 02 00 04 00 0B 55")
        XCTAssertEqual(response.title, "ATT Read Response - Handle: 0x0003 (Battery Level), Value: 55 (85%)")
        let notification = decode(decoder, .aclReceived, "40 20 08 00 04 00 04 00 1B 03 00 54")
        XCTAssertEqual(notification.title,
                       "ATT Handle Value Notification - Handle: 0x0003 (Battery Level), Value: 54 (84%)")
        XCTAssertEqual(notification.address?.description, "c1-02-03-04-05-06")
    }

    // MARK: Advertising

    func testAdvertisingReportWithBeacon() {
        let result = decode(HCIDecoder(), .event, """
            3E 2A 02 01 00 01 06 05 04 03 02 C1 1E 02 01 06 1A FF 4C 00 02 15
            E2 C5 6D B5 DF FB 48 D2 B0 60 D0 F5 A7 10 96 E0 00 01 00 02 C5 B0
            """)
        XCTAssertFalse(result.isError)
        XCTAssertEqual(result.address?.description, "c1-02-03-04-05-06")
        XCTAssertEqual(find("RSSI", result.fields)?.value, "-80 dBm")
        let beacon = find("iBeacon", result.fields)
        XCTAssertEqual(beacon?.value, "Major 1, Minor 2")
        XCTAssertEqual(beacon?.children.first?.value, "E2C56DB5-DFFB-48D2-B060-D0F5A71096E0")
        XCTAssertEqual(beacon?.children.last?.value, "-59 dBm")
    }

    func testEddystoneAndName() {
        // Name „Kerze“, danach Eddystone-URL https://example.com
        let bytes = hex("06 09 4B 65 72 7A 65 03 03 AA FE 0E 16 AA FE 10 EE 03 65 78 61 6D 70 6C 65 07 00 00")
        XCTAssertEqual(AdvertisingData.localName(bytes), "Kerze")
        XCTAssertEqual(find("URL", AdvertisingData.parse(bytes))?.value, "https://example.com")
    }

    // MARK: Zugewiesene Nummern

    func testClassOfDevice() {
        let headset = ClassOfDevice(0x240404)
        XCTAssertEqual(headset.majorDevice, "Audio/Video")
        XCTAssertEqual(headset.minorDevice, "Wearable Headset Device")
        XCTAssertEqual(headset.services, ["Rendering", "Audio"])
        XCTAssertEqual(ClassOfDevice(0x38010C).minorDevice, "Laptop")
        let keyboard = ClassOfDevice(0x002540)
        XCTAssertEqual(keyboard.majorDevice, "Peripheral")
        XCTAssertEqual(keyboard.minorDevice, "Keyboard")
        XCTAssertEqual(ClassOfDevice(0x040680).minorDevice, "Printer")
    }

    func testAssignedNumbers() {
        XCTAssertEqual(AssignedNumbers.company(0x004C), "Apple, Inc.")
        XCTAssertEqual(AssignedNumbers.company(0x0006), "Microsoft")
        XCTAssertEqual(AssignedNumbers.characteristic16(0x2A19), "Battery Level")
        XCTAssertEqual(AssignedNumbers.descriptor16(0x2902), "Client Characteristic Configuration")
        XCTAssertEqual(AssignedNumbers.protocol16(0x0100), "L2CAP")
        XCTAssertEqual(AssignedNumbers.hciError(0x08), "Connection Timeout")
        XCTAssertEqual(AssignedNumbers.hciError(0x3E), "Connection Failed to be Established / Synchronization Timeout")
        XCTAssertEqual(AssignedNumbers.lmpVersion(0x0C), "5.3")
        XCTAssertNil(AssignedNumbers.hciVersion(0xFF))
    }

    // MARK: Audio

    func testCodecBitrates() {
        XCTAssertEqual(AudioCodec.parse([0x00, 0x00, 0x21, 0x15, 0x02, 0x35])?.summary,
                       "SBC, 44.1 kHz, Joint Stereo, up to 328 kbit/s")
        XCTAssertEqual(AudioCodec.parse([0x00, 0x02, 0x80, 0x01, 0x04, 0x83, 0xE8, 0x00])?.summary,
                       "AAC, MPEG-2 AAC LC, 44.1 kHz, 2 Channels, up to 256 kbit/s")
        // Rahmenkopf: 44.1 kHz, 16 Blöcke, Joint Stereo, Loudness, 8 Bänder, Bitpool 53
        let frame = AudioCodec.sbcFrameRate([0x9C, 0xBD, 0x35])
        XCTAssertEqual(frame?.bitpool, 53)
        XCTAssertEqual(frame?.bitrate ?? 0, 327_993.75, accuracy: 0.01)
    }

    func testMediaChannel() {
        let link = ACLLink(address: nil)
        // Zwei Kanäle auf PSM 0x0019: erst Signalisierung, dann Medien
        _ = L2CAPDecoder.decode(hex("08 00 01 00 02 01 04 00 19 00 41 00"), link: link, sent: true)
        _ = L2CAPDecoder.decode(hex("0C 00 01 00 03 01 08 00 60 00 41 00 00 00 00 00"), link: link, sent: false)
        let configuration = L2CAPDecoder.decode(
            hex("0E 00 60 00 10 03 04 08 01 00 07 06 00 00 21 15 02 35"), link: link, sent: true)
        XCTAssertEqual(configuration.title,
                       "AVDTP Set Configuration Command - ACP SEID: 1, INT SEID: 2, SBC, 44.1 kHz, Joint Stereo, up to 328 kbit/s")
        XCTAssertFalse(configuration.isError)

        _ = L2CAPDecoder.decode(hex("08 00 01 00 02 02 04 00 19 00 42 00"), link: link, sent: true)
        _ = L2CAPDecoder.decode(hex("0C 00 01 00 03 02 08 00 61 00 42 00 00 00 00 00"), link: link, sent: false)
        let media = L2CAPDecoder.decode(
            hex("10 00 61 00 80 60 00 07 00 00 00 00 00 00 00 01 05 9C BD 35"), link: link, sent: true)
        XCTAssertEqual(media.title, "AVDTP Media - SBC - Sequence: 7 - 4 bytes")
        XCTAssertEqual(media.mediaPayloadSize, 4)
        XCTAssertEqual(find("Bitrate", media.fields)?.value, "328 kbit/s")
    }

    func testRFCOMMText() {
        // UIH, DLCI 2, Länge 5
        let result = RFCOMMDecoder.decode(hex("0B EF 0B 41 54 2B 58 0D 9A"))
        XCTAssertEqual(result.title, "RFCOMM UIH - DLCI: 2 - AT+X")
        XCTAssertFalse(result.isError)
    }

    // MARK: Zufallsdaten

    private struct Generator {
        var state: UInt64

        mutating func next(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(limit))
        }

        mutating func bytes(_ count: Int) -> [UInt8] {
            var result: [UInt8] = []
            for _ in 0 ..< count { result.append(UInt8(next(256))) }
            return result
        }
    }

    func testRandomPackets() {
        var random = Generator(state: 1)
        let kinds: [PacketKind] = [
            .command, .event, .aclSent, .aclReceived, .scoSent, .scoReceived, .isoSent, .isoReceived,
            .note("Note"), .other(0x0A), .other(0x77),
        ]
        let decoder = HCIDecoder()
        for _ in 0 ..< 20_000 {
            let kind = kinds[random.next(kinds.count)]
            var bytes = random.bytes(random.next(60))
            // Die Hälfte bekommt gültige Köpfe, sonst käme fast nichts über die erste Prüfung hinaus
            if bytes.count >= 6 && random.next(2) == 0 {
                switch kind {
                case .command:
                    let groups: [Int] = [0x04, 0x08, 0x0C, 0x10, 0x14, 0x20]
                    bytes[1] = UInt8(groups[random.next(groups.count)])
                    bytes[2] = UInt8(bytes.count - 3)
                case .event:
                    let codes: [Int] = [0x0E, 0x3E, 0x03, 0x05, 0x13, 0x2F, random.next(0x5A)]
                    bytes[0] = UInt8(codes[random.next(codes.count)])
                    bytes[1] = UInt8(bytes.count - 2)
                    bytes[2] = UInt8(random.next(0x40))
                case .aclSent, .aclReceived:
                    let head: [UInt8] = [UInt8(random.next(4)), 0x20, UInt8(bytes.count + 4), 0]
                    let channel: [UInt8] = [UInt8(bytes.count), 0, UInt8(random.next(8)), 0]
                    bytes = head + channel + bytes
                default:
                    break
                }
            }
            let result = decoder.decode(packet(kind, bytes))
            XCTAssertFalse(result.title.isEmpty)
        }
    }

    func testRandomChannelData() {
        var random = Generator(state: 7)
        let services: [UInt16] = [0x01, 0x03, 0x0F, 0x11, 0x13, 0x17, 0x19, 0x1B, 0x1F, 0x27, 0x1001]
        let modes: [L2CAPChannel.Mode] = [.basic, .enhanced, .credit]
        for round in 0 ..< 20_000 {
            let link = ACLLink(address: nil)
            let mode = modes[random.next(modes.count)]
            let role: L2CAPChannel.Role = round % 2 == 0 ? .normal : .avdtpMedia
            link.open(L2CAPChannel(psm: services[random.next(services.count)], localCID: 0x40, remoteCID: 0x40,
                                   role: role, mode: mode))
            for _ in 0 ..< 3 {
                var bytes = random.bytes(random.next(40))
                // Kleine Werte am Anfang treffen eher gültige Befehle
                if let first = bytes.first, random.next(2) == 0 { bytes[0] = first & 0x1F }
                let pdu: [UInt8] = [UInt8(bytes.count), 0, 0x40, 0] + bytes
                let result = L2CAPDecoder.decode(pdu, link: link, sent: random.next(2) == 0)
                XCTAssertFalse(result.title.isEmpty)
            }
        }
    }

    func testRandomElementsAndAdvertising() {
        var random = Generator(state: 42)
        for _ in 0 ..< 20_000 {
            let bytes = random.bytes(random.next(40))
            _ = DataElement.parse(bytes)?.summary
            _ = AdvertisingData.parse(bytes)
            _ = AudioCodec.parse(bytes)
            _ = SMPDecoder.decode(bytes)
        }
    }
}
