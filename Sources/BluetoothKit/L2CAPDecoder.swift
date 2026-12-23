import Foundation

/// Vollständige L2CAP-PDUs: Signalisierung, feste Kanäle und die Protokolle auf dynamischen Kanälen.
enum L2CAPDecoder {
    static func decode(_ pdu: [UInt8], link: ACLLink, sent: Bool) -> DecodedPacket {
        var reader = ByteReader(pdu)
        guard let length = reader.u16le(), let cid = reader.u16le() else {
            return DecodedPacket(proto: "L2CAP", title: "L2CAP - Malformed", isError: true)
        }
        let payload = reader.rest
        var header: [DecodedField] = [
            DecodedField(name: "L2CAP Length", value: String(length)),
            DecodedField(name: "Channel ID", value: cidText(cid)),
        ]
        var result: DecodedPacket
        switch cid {
        case 0x0001, 0x0005:
            result = decodeSignaling(payload, link: link, sent: sent)
        case 0x0004:
            result = ATTDecoder.decode(payload, link: link, sent: sent)
        case 0x0006, 0x0007:
            result = SMPDecoder.decode(payload)
        default:
            if let channel = link.channel(cid, sent: sent) {
                let psm = FieldText.named(channel.psm, AssignedNumbers.psm(channel.psm))
                header.append(DecodedField(name: "PSM", value: psm))
                result = decodeChannel(payload, channel: channel, link: link, sent: sent)
            } else {
                result = data(payload, title: "L2CAP Data - Channel ID: " + FieldText.hex16(cid))
            }
        }
        result.fields = header + result.fields
        return result
    }

    private static func cidText(_ cid: UInt16) -> String {
        let name: String
        switch cid {
        case 0x0001: name = "Signaling"
        case 0x0002: name = "Connectionless"
        case 0x0003: name = "AMP Manager"
        case 0x0004: name = "Attribute Protocol"
        case 0x0005: name = "LE Signaling"
        case 0x0006: name = "Security Manager"
        case 0x0007: name = "BR/EDR Security Manager"
        default: return FieldText.hex16(cid)
        }
        return name + " (" + FieldText.hex16(cid) + ")"
    }

    private static func data(_ bytes: [UInt8], title: String) -> DecodedPacket {
        let fields: [DecodedField] = [DecodedField(name: "Data", value: FieldText.raw(bytes))]
        return DecodedPacket(proto: "L2CAP", title: title + " - \(bytes.count) bytes", fields: fields)
    }

    // MARK: Dynamische Kanäle

    private static func decodeChannel(_ bytes: [UInt8], channel: L2CAPChannel, link: ACLLink, sent: Bool) -> DecodedPacket {
        switch channel.mode {
        case .basic: return decodeService(bytes, channel: channel, link: link, sent: sent)
        case .credit: return decodeCredit(bytes, channel: channel, link: link, sent: sent)
        case .enhanced: return decodeEnhanced(bytes, channel: channel, link: link, sent: sent)
        }
    }

    private static func decodeService(_ bytes: [UInt8], channel: L2CAPChannel, link: ACLLink, sent: Bool) -> DecodedPacket {
        switch channel.psm {
        case 0x0001: return SDPDecoder.decode(bytes, link: link, sent: sent)
        case 0x0003: return RFCOMMDecoder.decode(bytes)
        case 0x0011, 0x0013: return HIDDecoder.decode(bytes)
        case 0x0017: return AVCTPDecoder.decode(bytes)
        case 0x001B: return AVCTPDecoder.decodeBrowsing(bytes)
        case 0x0019:
            if channel.role == .avdtpMedia { return AVDTPDecoder.decodeMedia(bytes, codec: link.codec) }
            return AVDTPDecoder.decode(bytes, link: link)
        case 0x001F, 0x0027: return ATTDecoder.decode(bytes, link: link, sent: sent)
        default:
            let name = FieldText.named(channel.psm, AssignedNumbers.psm(channel.psm))
            var result = data(bytes, title: "L2CAP Data - PSM: " + name)
            if channel.psm == 0x000F { result.proto = "BNEP" }
            return result
        }
    }

    /// LE Credit Based: Der erste Rahmen einer SDU beginnt mit ihrer Länge.
    private static func decodeCredit(_ bytes: [UInt8], channel: L2CAPChannel, link: ACLLink, sent: Bool) -> DecodedPacket {
        if let pending = channel.assembly[sent] {
            return append(bytes, to: pending, channel: channel, link: link, sent: sent)
        }
        var reader = ByteReader(bytes)
        guard let length = reader.u16le() else { return data(bytes, title: "L2CAP K-Frame") }
        let start = Reassembly(expected: Int(length), buffer: [])
        return append(reader.rest, to: start, channel: channel, link: link, sent: sent)
    }

    private static func append(_ bytes: [UInt8], to pending: Reassembly, channel: L2CAPChannel,
                               link: ACLLink, sent: Bool) -> DecodedPacket {
        let buffer = pending.buffer + bytes
        guard buffer.count >= pending.expected else {
            channel.assembly[sent] = Reassembly(expected: pending.expected, buffer: buffer)
            return data(bytes, title: "L2CAP Segment - \(buffer.count) of \(pending.expected) bytes")
        }
        channel.assembly[sent] = nil
        let sdu = Array(buffer[0 ..< pending.expected])
        var result = decodeService(sdu, channel: channel, link: link, sent: sent)
        result.fields.insert(DecodedField(name: "SDU Length", value: String(pending.expected)), at: 0)
        if buffer.count > pending.expected { result.isError = true }
        return result
    }

    /// Enhanced Retransmission und Streaming Mode: Steuerfeld vor und Prüfsumme hinter den Daten
    private static func decodeEnhanced(_ bytes: [UInt8], channel: L2CAPChannel, link: ACLLink, sent: Bool) -> DecodedPacket {
        var reader = ByteReader(bytes)
        let isSupervisory: Bool
        let segmentation: Int
        var fields: [DecodedField] = []
        if channel.hasExtendedControl {
            guard let control = reader.u32le() else { return data(bytes, title: "L2CAP Frame") }
            isSupervisory = control & 1 != 0
            segmentation = Int((control >> 16) & 3)
            fields.append(DecodedField(name: "Extended Control", value: FieldText.hex32(control)))
        } else {
            guard let control = reader.u16le() else { return data(bytes, title: "L2CAP Frame") }
            isSupervisory = control & 1 != 0
            segmentation = Int((control >> 14) & 3)
            fields.append(DecodedField(name: "Control", value: FieldText.hex16(control)))
            if !isSupervisory { fields.append(DecodedField(name: "TxSeq", value: String((control >> 1) & 0x3F))) }
            fields.append(DecodedField(name: "ReqSeq", value: String((control >> 8) & 0x3F)))
            if isSupervisory {
                let functions: [String] = ["RR", "REJ", "RNR", "SREJ"]
                let function = functions[Int((control >> 2) & 3)]
                return DecodedPacket(proto: "L2CAP", title: "L2CAP S-Frame - " + function, fields: fields)
            }
        }
        if isSupervisory { return DecodedPacket(proto: "L2CAP", title: "L2CAP S-Frame", fields: fields) }

        var content = reader.rest
        let withoutFCS = channel.disabledFCS[true] == true && channel.disabledFCS[false] == true
        if !withoutFCS {
            guard content.count >= 2 else { return data(bytes, title: "L2CAP I-Frame") }
            fields.append(DecodedField(name: "FCS", value: FieldText.raw(Array(content.suffix(2)))))
            content.removeLast(2)
        }

        var result: DecodedPacket
        switch segmentation {
        case 0:
            channel.assembly[sent] = nil
            result = decodeService(content, channel: channel, link: link, sent: sent)
        case 1:
            var start = ByteReader(content)
            guard let length = start.u16le() else { return data(bytes, title: "L2CAP I-Frame") }
            let pending = Reassembly(expected: Int(length), buffer: [])
            result = append(start.rest, to: pending, channel: channel, link: link, sent: sent)
        default:
            if let pending = channel.assembly[sent] {
                result = append(content, to: pending, channel: channel, link: link, sent: sent)
            } else {
                result = data(content, title: "L2CAP Segment without Start")
            }
        }
        result.fields = fields + result.fields
        return result
    }

    // MARK: Signalisierung

    private static let commandNames: [String] = [
        "Reserved", "Command Reject", "Connection Request", "Connection Response", "Configure Request",
        "Configure Response", "Disconnection Request", "Disconnection Response", "Echo Request",
        "Echo Response", "Information Request", "Information Response", "Create Channel Request",
        "Create Channel Response", "Move Channel Request", "Move Channel Response",
        "Move Channel Confirmation Request", "Move Channel Confirmation Response",
        "Connection Parameter Update Request", "Connection Parameter Update Response",
        "LE Credit Based Connection Request", "LE Credit Based Connection Response",
        "Flow Control Credit", "Credit Based Connection Request", "Credit Based Connection Response",
        "Credit Based Reconfigure Request", "Credit Based Reconfigure Response",
    ]

    private static func decodeSignaling(_ bytes: [UInt8], link: ACLLink, sent: Bool) -> DecodedPacket {
        var reader = ByteReader(bytes)
        var titles: [String] = []
        var groups: [DecodedField] = []
        var isError = false
        // Ein Paket darf mehrere Befehle enthalten
        while reader.remaining > 0 {
            guard let code = reader.u8(), let identifier = reader.u8(), let length = reader.u16le() else {
                isError = true
                break
            }
            let index = Int(code)
            let name = index < commandNames.count ? commandNames[index] : "Unknown Command"
            let available = min(Int(length), reader.remaining)
            let content: [UInt8] = reader.take(available) ?? []
            var body = FieldReader(content)
            body.add("Code", name + " (" + FieldText.hex8(code) + ")")
            body.add("Identifier", String(identifier))
            body.add("Length", String(length))
            let command = SignalingCommand(code: code, identifier: identifier, link: link, sent: sent)
            let detail = command.decode(&body)
            let fields = body.finish()
            if body.isTruncated || available < Int(length) { isError = true }
            titles.append(detail.text.isEmpty ? name : name + " - " + detail.text)
            if detail.isError { isError = true }
            groups.append(DecodedField(name: name, value: detail.text, children: fields))
        }
        if titles.isEmpty { titles.append("Malformed") }
        let fields: [DecodedField] = groups.count == 1 ? groups[0].children : groups
        return DecodedPacket(proto: "L2CAP", title: "L2CAP " + titles.joined(separator: "; "), fields: fields, isError: isError)
    }
}

/// Ein Befehl auf dem Signalisierungskanal; öffnet und schließt dabei die Kanäle der Verbindung.
private struct SignalingCommand {
    typealias Detail = (text: String, isError: Bool)

    let code: UInt8
    let identifier: UInt8
    let link: ACLLink
    let sent: Bool

    func decode(_ reader: inout FieldReader) -> Detail {
        switch code {
        case 0x01: return reject(&reader)
        case 0x02, 0x0C: return connectionRequest(&reader)
        case 0x03, 0x0D: return connectionResponse(&reader)
        case 0x04: return configureRequest(&reader)
        case 0x05: return configureResponse(&reader)
        case 0x06, 0x07: return disconnection(&reader)
        case 0x08, 0x09:
            reader.remainder("Data")
            return ("", false)
        case 0x0A: return informationRequest(&reader)
        case 0x0B: return informationResponse(&reader)
        case 0x12: return parameterUpdate(&reader)
        case 0x13:
            guard let result = reader.u16("Result", { $0 == 0 ? "Accepted" : "Rejected" }) else { return ("", true) }
            return (result == 0 ? "Accepted" : "Rejected", result != 0)
        case 0x14: return creditRequest(&reader)
        case 0x15: return creditResponse(&reader)
        case 0x16: return creditUpdate(&reader)
        case 0x17: return enhancedRequest(&reader)
        case 0x18: return enhancedResponse(&reader)
        case 0x19:
            let mtu = reader.u16("MTU") ?? 0
            let mps = reader.u16("MPS") ?? 0
            _ = channelList(&reader, "Destination CID")
            return ("MTU: \(mtu), MPS: \(mps)", false)
        case 0x1A:
            let result = reader.u16("Result", FieldText.hex16) ?? 0
            return ("Result: " + FieldText.hex16(result), result != 0)
        default:
            return ("", false)
        }
    }

    private func reject(_ reader: inout FieldReader) -> Detail {
        let names: [String] = ["Command not understood", "Signaling MTU exceeded", "Invalid CID in request"]
        guard let reason = reader.u16("Reason", { SignalingCommand.pick($0, names) }) else { return ("", true) }
        reader.remainder("Reason Data")
        return (SignalingCommand.pick(reason, names), true)
    }

    private static func pick(_ value: UInt16, _ names: [String]) -> String {
        Int(value) < names.count ? names[Int(value)] : "Reserved (" + FieldText.hex16(value) + ")"
    }

    private static func psmText(_ psm: UInt16) -> String { FieldText.named(psm, AssignedNumbers.psm(psm)) }

    // MARK: Verbindungsaufbau (BR/EDR)

    private func connectionRequest(_ reader: inout FieldReader) -> Detail {
        guard let psm = reader.u16("PSM", SignalingCommand.psmText),
              let source = reader.u16("Source CID", FieldText.hex16) else { return ("", true) }
        if code == 0x0C { reader.u8("Controller ID") }
        link.remember(PendingChannels(psm: psm, sourceCIDs: [source]), identifier: identifier, sent: sent)
        return ("PSM: " + SignalingCommand.psmText(psm) + ", Source CID: " + FieldText.hex16(source), false)
    }

    private static let connectionResults: [String] = [
        "Successful", "Pending", "Refused - PSM not supported", "Refused - security block",
        "Refused - no resources available", "Refused - Controller ID not supported",
        "Refused - Invalid Source CID", "Refused - Source CID already allocated",
    ]
    private static let connectionStatus: [String] = [
        "No further information available", "Authentication pending", "Authorization pending",
    ]

    private func connectionResponse(_ reader: inout FieldReader) -> Detail {
        guard let destination = reader.u16("Destination CID", FieldText.hex16),
              let source = reader.u16("Source CID", FieldText.hex16),
              let result = reader.u16("Result", { SignalingCommand.pick($0, SignalingCommand.connectionResults) }) else {
            return ("", true)
        }
        reader.u16("Status") { SignalingCommand.pick($0, SignalingCommand.connectionStatus) }
        if result == 0, let pending = link.pending(identifier: identifier, requestSent: !sent),
           pending.sourceCIDs.contains(source) {
            openChannel(psm: pending.psm, destination: destination, source: source, mode: .basic)
        }
        let text = SignalingCommand.pick(result, SignalingCommand.connectionResults)
        let channels = "Destination CID: " + FieldText.hex16(destination) + ", Source CID: " + FieldText.hex16(source)
        return (text + ", " + channels, result > 1)
    }

    /// Aufruf aus einer Antwort: `destination` gehört dem Antwortenden, `source` dem Anfragenden.
    private func openChannel(psm: UInt16, destination: UInt16, source: UInt16, mode: L2CAPChannel.Mode) {
        // AVDTP: Der erste Kanal ist die Signalisierung, jeder weitere trägt Medien
        var hasSignaling = false
        for channel in link.localChannels.values where channel.psm == 0x0019 { hasSignaling = true }
        let role: L2CAPChannel.Role = psm == 0x0019 && hasSignaling ? .avdtpMedia : .normal
        let local = sent ? destination : source
        let remote = sent ? source : destination
        link.open(L2CAPChannel(psm: psm, localCID: local, remoteCID: remote, role: role, mode: mode))
    }

    private func disconnection(_ reader: inout FieldReader) -> Detail {
        guard let destination = reader.u16("Destination CID", FieldText.hex16),
              let source = reader.u16("Source CID", FieldText.hex16) else { return ("", true) }
        if code == 0x07 {
            // Die Antwort wiederholt die Angaben der Anfrage: destination gehört dem Antwortenden
            let local = sent ? destination : source
            let remote = sent ? source : destination
            link.close(localCID: local, remoteCID: remote)
        }
        return ("Destination CID: " + FieldText.hex16(destination) + ", Source CID: " + FieldText.hex16(source), false)
    }

    // MARK: Konfiguration

    private func configureRequest(_ reader: inout FieldReader) -> Detail {
        guard let destination = reader.u16("Destination CID", FieldText.hex16) else { return ("", true) }
        reader.u16("Flags", FieldText.hex16)
        let options = readOptions(&reader, channel: link.channel(destination, sent: sent))
        let start = "Destination CID: " + FieldText.hex16(destination)
        return (([start] + options).joined(separator: ", "), false)
    }

    private static let configureResults: [String] = [
        "Success", "Failure - unacceptable parameters", "Failure - rejected",
        "Failure - unknown options", "Pending", "Failure - flow spec rejected",
    ]

    private func configureResponse(_ reader: inout FieldReader) -> Detail {
        guard let source = reader.u16("Source CID", FieldText.hex16) else { return ("", true) }
        reader.u16("Flags", FieldText.hex16)
        guard let result = reader.u16("Result", { SignalingCommand.pick($0, SignalingCommand.configureResults) }) else {
            return ("", true)
        }
        // Nur eine angenommene Konfiguration ändert den Betrieb des Kanals
        let channel = result == 0 ? link.channel(source, sent: sent) : nil
        let options = readOptions(&reader, channel: channel)
        let start = SignalingCommand.pick(result, SignalingCommand.configureResults) + ", Source CID: " + FieldText.hex16(source)
        return (([start] + options).joined(separator: ", "), result != 0 && result != 4)
    }

    private func readOptions(_ reader: inout FieldReader, channel: L2CAPChannel?) -> [String] {
        var texts: [String] = []
        while reader.remaining > 0 {
            guard let type = reader.rawU8(), let length = reader.rawU8(),
                  let value = reader.rawBytes(Int(length)) else { break }
            var option = ByteReader(value)
            var name = "Option " + FieldText.hex8(type)
            var text = FieldText.raw(value)
            switch type & 0x7F {
            case 0x01:
                name = "MTU"
                if let mtu = option.u16le() { text = String(mtu) }
                texts.append("MTU: " + text)
            case 0x02:
                name = "Flush Timeout"
                if let timeout = option.u16le() { text = timeout == 0xFFFF ? "Infinite" : "\(timeout) ms" }
            case 0x03:
                name = "Quality of Service"
            case 0x04:
                name = "Retransmission and Flow Control"
                guard let mode = option.u8() else { break }
                let modes: [String] = [
                    "Basic", "Retransmission", "Flow Control", "Enhanced Retransmission", "Streaming",
                ]
                text = FieldText.pick(mode, modes) + ", " + FieldText.raw(option.rest)
                channel?.mode = mode >= 3 ? .enhanced : .basic
                texts.append("Mode: " + (Int(mode) < modes.count ? modes[Int(mode)] : "Reserved"))
            case 0x05:
                name = "Frame Check Sequence"
                guard let kind = option.u8() else { break }
                text = kind == 0 ? "No FCS" : "16-bit FCS"
                channel?.disabledFCS[sent] = kind == 0
            case 0x06:
                name = "Extended Flow Specification"
            case 0x07:
                name = "Extended Window Size"
                if let window = option.u16le() { text = String(window) }
                channel?.hasExtendedControl = true
            default:
                break
            }
            reader.add(name, text)
        }
        return texts
    }

    // MARK: Informationen

    private static func informationName(_ type: UInt16) -> String {
        switch type {
        case 1: return "Connectionless MTU"
        case 2: return "Extended Features"
        case 3: return "Fixed Channels Supported"
        default: return "Reserved (" + FieldText.hex16(type) + ")"
        }
    }

    private func informationRequest(_ reader: inout FieldReader) -> Detail {
        guard let type = reader.u16("Info Type", SignalingCommand.informationName) else { return ("", true) }
        return (SignalingCommand.informationName(type), false)
    }

    private static let extendedFeatures: [String] = [
        "Flow Control Mode", "Retransmission Mode", "Bi-directional QoS", "Enhanced Retransmission Mode",
        "Streaming Mode", "FCS Option", "Extended Flow Specification", "Fixed Channels",
        "Extended Window Size", "Unicast Connectionless Data Reception", "Enhanced Credit Based Flow Control",
    ]

    private func informationResponse(_ reader: inout FieldReader) -> Detail {
        guard let type = reader.u16("Info Type", SignalingCommand.informationName),
              let result = reader.u16("Result", { $0 == 0 ? "Success" : "Not Supported" }) else { return ("", true) }
        let name = SignalingCommand.informationName(type)
        guard result == 0 else { return (name + ", Not Supported", false) }
        switch type {
        case 1:
            reader.u16("Connectionless MTU")
        case 2:
            guard let start = reader.u32("Extended Features", FieldText.hex32) else { return (name, true) }
            for (bit, text) in SignalingCommand.extendedFeatures.enumerated() {
                if start & (UInt32(1) << UInt32(bit)) != 0 { reader.add("Bit \(bit)", text) }
            }
        default:
            reader.remainder(name)
        }
        return (name + ", Success", false)
    }

    // MARK: LE

    private static func interval(_ value: UInt16) -> String { FieldText.duration(UInt64(value), unit: 1250) }

    private func parameterUpdate(_ reader: inout FieldReader) -> Detail {
        guard let minimum = reader.u16("Interval Min", SignalingCommand.interval),
              let maximum = reader.u16("Interval Max", SignalingCommand.interval),
              let latency = reader.u16("Latency") else { return ("", true) }
        reader.u16("Timeout") { FieldText.duration(UInt64($0), unit: 10_000) }
        let low = FieldText.trimmed(Double(minimum) * 1.25)
        let high = FieldText.trimmed(Double(maximum) * 1.25)
        return ("Interval: " + low + " to " + high + " ms, Latency: \(latency)", false)
    }

    private func creditRequest(_ reader: inout FieldReader) -> Detail {
        guard let psm = reader.u16("SPSM", SignalingCommand.psmText),
              let source = reader.u16("Source CID", FieldText.hex16) else { return ("", true) }
        reader.u16("MTU")
        reader.u16("MPS")
        reader.u16("Initial Credits")
        link.remember(PendingChannels(psm: psm, sourceCIDs: [source]), identifier: identifier, sent: sent)
        return ("SPSM: " + SignalingCommand.psmText(psm) + ", Source CID: " + FieldText.hex16(source), false)
    }

    private static func creditResult(_ value: UInt16) -> String {
        let names: [String] = [
            "All connections successful", "Reserved", "Refused - SPSM not supported", "Reserved",
            "Refused - insufficient resources available", "Refused - insufficient authentication",
            "Refused - insufficient authorization", "Refused - encryption key size too short",
            "Refused - insufficient encryption", "Refused - invalid Source CID",
            "Refused - Source CID already allocated", "Refused - unacceptable parameters",
            "Refused - invalid parameters",
        ]
        return pick(value, names)
    }

    private func creditResponse(_ reader: inout FieldReader) -> Detail {
        guard let destination = reader.u16("Destination CID", FieldText.hex16) else { return ("", true) }
        reader.u16("MTU")
        reader.u16("MPS")
        reader.u16("Initial Credits")
        guard let result = reader.u16("Result", SignalingCommand.creditResult) else { return ("", true) }
        if result == 0, let pending = link.pending(identifier: identifier, requestSent: !sent),
           let source = pending.sourceCIDs.first {
            openChannel(psm: pending.psm, destination: destination, source: source, mode: .credit)
        }
        let text = result == 0 ? "Connection successful" : SignalingCommand.creditResult(result)
        return (text + ", Destination CID: " + FieldText.hex16(destination), result != 0)
    }

    private func creditUpdate(_ reader: inout FieldReader) -> Detail {
        guard let cid = reader.u16("CID", FieldText.hex16), let credits = reader.u16("Credits") else { return ("", true) }
        return ("CID: " + FieldText.hex16(cid) + ", Credits: \(credits)", false)
    }

    private func channelList(_ reader: inout FieldReader, _ name: String) -> [UInt16] {
        var channels: [UInt16] = []
        while reader.remaining >= 2 && channels.count < 5 {
            if let cid = reader.u16(name, FieldText.hex16) { channels.append(cid) }
        }
        return channels
    }

    private func enhancedRequest(_ reader: inout FieldReader) -> Detail {
        guard let psm = reader.u16("SPSM", SignalingCommand.psmText) else { return ("", true) }
        reader.u16("MTU")
        reader.u16("MPS")
        reader.u16("Initial Credits")
        let sources = channelList(&reader, "Source CID")
        link.remember(PendingChannels(psm: psm, sourceCIDs: sources), identifier: identifier, sent: sent)
        return ("SPSM: " + SignalingCommand.psmText(psm) + ", " + FieldText.plural(sources.count, "Channel"), false)
    }

    private func enhancedResponse(_ reader: inout FieldReader) -> Detail {
        reader.u16("MTU")
        reader.u16("MPS")
        reader.u16("Initial Credits")
        guard let result = reader.u16("Result", SignalingCommand.creditResult) else { return ("", true) }
        let destinations = channelList(&reader, "Destination CID")
        if let pending = link.pending(identifier: identifier, requestSent: !sent) {
            // Abgelehnte Kanäle stehen als 0 in der Liste
            for (source, destination) in zip(pending.sourceCIDs, destinations) where destination != 0 {
                openChannel(psm: pending.psm, destination: destination, source: source, mode: .credit)
            }
        }
        return (SignalingCommand.creditResult(result), result != 0)
    }
}
