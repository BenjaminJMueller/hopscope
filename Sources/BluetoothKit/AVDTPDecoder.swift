import Foundation

/// Audio/Video Distribution Transport Protocol: Signalisierung und Medienpakete
enum AVDTPDecoder {
    private static let signals: [String] = [
        "Reserved", "Discover", "Get Capabilities", "Set Configuration", "Get Configuration", "Reconfigure",
        "Open", "Start", "Close", "Suspend", "Abort", "Security Control", "Get All Capabilities", "Delay Report",
    ]
    private static let categories: [String] = [
        "Reserved", "Media Transport", "Reporting", "Recovery", "Content Protection", "Header Compression",
        "Multiplexing", "Media Codec", "Delay Reporting",
    ]
    private static let errors: [UInt8: String] = [
        0x01: "Bad Header Format", 0x11: "Bad Length", 0x12: "Bad ACP SEID", 0x13: "SEP In Use",
        0x14: "SEP Not In Use", 0x17: "Bad Service Category", 0x18: "Bad Payload Format",
        0x19: "Not Supported Command", 0x1A: "Invalid Capabilities", 0x22: "Bad Recovery Type",
        0x23: "Bad Media Transport Format", 0x25: "Bad Recovery Format", 0x26: "Bad ROHC Format",
        0x27: "Bad CP Format", 0x28: "Bad Multiplexing Format", 0x29: "Unsupported Configuration",
        0x31: "Bad State", 0xC1: "Invalid Codec Type", 0xC2: "Not Supported Codec Type",
        0xC3: "Invalid Sampling Frequency", 0xC4: "Not Supported Sampling Frequency",
        0xC5: "Invalid Channel Mode", 0xC6: "Not Supported Channel Mode", 0xC7: "Invalid Subbands",
        0xC8: "Not Supported Subbands", 0xC9: "Invalid Allocation Method",
        0xCA: "Not Supported Allocation Method", 0xCB: "Invalid Minimum Bitpool Value",
        0xCC: "Not Supported Minimum Bitpool Value", 0xCD: "Invalid Maximum Bitpool Value",
        0xCE: "Not Supported Maximum Bitpool Value", 0xD4: "Invalid Bit Rate", 0xD5: "Not Supported Bit Rate",
        0xD6: "Invalid Object Type", 0xD7: "Not Supported Object Type", 0xD8: "Invalid Channels",
        0xD9: "Not Supported Channels", 0xE0: "Invalid CP Type", 0xE1: "Invalid CP Format",
    ]

    static func decode(_ bytes: [UInt8], link: ACLLink) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let header = reader.rawU8() else { return malformed(&reader) }
        let packetTypes: [String] = ["Single", "Start", "Continue", "End"]
        let messageTypes: [String] = ["Command", "General Reject", "Response Accept", "Response Reject"]
        let packetType = Int((header >> 2) & 3)
        let messageType = Int(header & 3)
        reader.add("Transaction Label", String(header >> 4))
        reader.add("Packet Type", packetTypes[packetType])
        reader.add("Message Type", messageTypes[messageType])

        // Teilstücke tragen nur am Anfang eine Signalkennung und lassen sich einzeln nicht deuten
        if packetType != 0 {
            if packetType == 1 {
                reader.u8("Number of Signal Packets")
                reader.u8("Signal Identifier", signalText)
            }
            reader.remainder("Fragment")
            let fields = reader.finish()
            let title = "AVDTP " + packetTypes[packetType] + " Fragment - " + messageTypes[messageType]
            return DecodedPacket(proto: "AVDTP", title: title, fields: fields, isError: reader.isTruncated)
        }

        guard let raw = reader.u8("Signal Identifier", signalText) else { return malformed(&reader) }
        let signal = raw & 0x3F
        var detail = ""
        switch messageType {
        case 0: detail = command(signal, &reader, link)
        case 2: detail = response(signal, &reader, link)
        case 3: detail = reject(signal, &reader)
        default: break
        }
        let name = Int(signal) < signals.count ? signals[Int(signal)] : "Unknown Signal"
        var title = "AVDTP " + name + " " + messageTypes[messageType]
        if !detail.isEmpty { title += " - " + detail }
        let fields = reader.finish()
        let failed = messageType == 1 || messageType == 3
        return DecodedPacket(proto: "AVDTP", title: title, fields: fields, isError: failed || reader.isTruncated)
    }

    private static func malformed(_ reader: inout FieldReader) -> DecodedPacket {
        DecodedPacket(proto: "AVDTP", title: "AVDTP - Malformed", fields: reader.finish(), isError: true)
    }

    private static func signalText(_ value: UInt8) -> String { FieldText.pick(value & 0x3F, signals) }
    private static func endpointText(_ value: UInt8) -> String { String(value >> 2) }

    private static func command(_ signal: UInt8, _ reader: inout FieldReader, _ link: ACLLink) -> String {
        switch signal {
        case 0x02, 0x04, 0x06, 0x08, 0x0A, 0x0C:
            guard let endpoint = reader.u8("ACP SEID", endpointText) else { return "" }
            return "ACP SEID: " + endpointText(endpoint)
        case 0x03:
            guard let acceptor = reader.u8("ACP SEID", endpointText),
                  let initiator = reader.u8("INT SEID", endpointText) else { return "" }
            let codec = capabilities(&reader)
            if let codec = codec { link.codec = codec }
            let text = "ACP SEID: " + endpointText(acceptor) + ", INT SEID: " + endpointText(initiator)
            return codec.map { text + ", " + $0.summary } ?? text
        case 0x05:
            guard let acceptor = reader.u8("ACP SEID", endpointText) else { return "" }
            let codec = capabilities(&reader)
            if let codec = codec { link.codec = codec }
            let text = "ACP SEID: " + endpointText(acceptor)
            return codec.map { text + ", " + $0.summary } ?? text
        case 0x07, 0x09:
            var endpoints: [String] = []
            while reader.remaining > 0 {
                if let endpoint = reader.u8("ACP SEID", endpointText) { endpoints.append(endpointText(endpoint)) }
            }
            return "ACP SEID: " + endpoints.joined(separator: ", ")
        case 0x0D:
            guard let endpoint = reader.u8("ACP SEID", endpointText),
                  let delay = reader.u16be("Delay", delayText) else { return "" }
            return "ACP SEID: " + endpointText(endpoint) + ", Delay: " + delayText(delay)
        default:
            return ""
        }
    }

    // Einheit ist ein Zehntel Millisekunde
    private static func delayText(_ value: UInt16) -> String { FieldText.trimmed(Double(value) / 10) + " ms" }

    private static func response(_ signal: UInt8, _ reader: inout FieldReader, _ link: ACLLink) -> String {
        switch signal {
        case 0x01:
            return endpoints(&reader)
        case 0x02, 0x0C:
            return capabilities(&reader)?.name ?? ""
        case 0x04:
            guard let codec = capabilities(&reader) else { return "" }
            link.codec = codec
            return codec.summary
        default:
            return ""
        }
    }

    private static func endpoints(_ reader: inout FieldReader) -> String {
        let mediaTypes: [String] = ["Audio", "Video", "Multimedia"]
        var count = 0
        while reader.remaining >= 2 {
            guard let first = reader.rawU8(), let second = reader.rawU8() else { break }
            let media = Int(second >> 4)
            var parts: [String] = [media < mediaTypes.count ? mediaTypes[media] : "Reserved"]
            parts.append(second & 0x08 != 0 ? "Sink" : "Source")
            parts.append(first & 0x02 != 0 ? "In Use" : "Not In Use")
            reader.add("ACP SEID " + endpointText(first), parts.joined(separator: ", "))
            count += 1
        }
        return FieldText.plural(count, "Stream Endpoint")
    }

    /// Liest alle Service Capabilities und gibt den Codec zurück.
    private static func capabilities(_ reader: inout FieldReader) -> AudioCodec? {
        var found: AudioCodec?
        while reader.remaining > 0 {
            guard let category = reader.rawU8(), let length = reader.rawU8(),
                  let content = reader.rawBytes(Int(length)) else { break }
            let name = Int(category) < categories.count ? categories[Int(category)] : "Category " + FieldText.hex8(category)
            if category == 0x07, let codec = AudioCodec.parse(content) {
                reader.add(name, codec.name, codec.fields)
                found = codec
            } else if category == 0x04, content.count >= 2 {
                let type = UInt16(content[0]) | UInt16(content[1]) << 8
                let text = type == 1 ? "DTCP" : type == 2 ? "SCMS-T" : FieldText.hex16(type)
                reader.add(name, text)
            } else {
                reader.add(name, FieldText.raw(content))
            }
        }
        return found
    }

    private static func reject(_ signal: UInt8, _ reader: inout FieldReader) -> String {
        // Je nach Signal geht dem Fehlercode die Kategorie oder der Endpunkt voraus
        if signal == 0x03 || signal == 0x05 { reader.u8("Service Category") { FieldText.pick($0, categories) } }
        if signal == 0x07 || signal == 0x09 { reader.u8("ACP SEID", endpointText) }
        guard let code = reader.u8("Error Code", errorText) else { return "" }
        return errorText(code)
    }

    private static func errorText(_ code: UInt8) -> String {
        (errors[code] ?? "Unknown Error") + " (" + FieldText.hex8(code) + ")"
    }

    // MARK: Medienpakete

    static func decodeMedia(_ bytes: [UInt8], codec: AudioCodec?) -> DecodedPacket {
        let name = codec?.name ?? "Unknown Codec"
        var fields: [DecodedField] = []
        if let codec = codec { fields.append(DecodedField(name: "Codec", value: codec.summary)) }
        guard codec?.hasRTPHeader ?? true else {
            fields.append(DecodedField(name: "Payload", value: FieldText.hexPreview(bytes, limit: 64)))
            let title = "AVDTP Media - " + name + " - \(bytes.count) bytes"
            return DecodedPacket(proto: "AVDTP", title: title, fields: fields, mediaPayloadSize: bytes.count)
        }

        var reader = FieldReader(bytes)
        guard let first = reader.rawU8(), let second = reader.rawU8(),
              let sequence = reader.u16be("Sequence Number"), reader.u32be("Time Stamp") != nil,
              reader.u32be("SSRC", FieldText.hex32) != nil else {
            fields += reader.finish()
            return DecodedPacket(proto: "AVDTP", title: "AVDTP Media - Malformed", fields: fields, isError: true)
        }
        let sources = Int(first & 0x0F)
        if sources > 0 { reader.bytes("CSRC List", sources * 4) }
        reader.add("RTP Version", String(first >> 6))
        reader.add("Marker", second & 0x80 != 0 ? "1" : "0")
        reader.add("Payload Type", String(second & 0x7F))
        let payload = reader.rawRemainder()
        reader.add("Payload Size", "\(payload.count) bytes")
        if codec?.format == .sbc { sbcFields(payload, &reader) }
        reader.add("Payload", FieldText.hexPreview(payload, limit: 64))
        fields += reader.finish()
        let title = "AVDTP Media - " + name + " - Sequence: \(sequence) - \(payload.count) bytes"
        return DecodedPacket(proto: "AVDTP", title: title, fields: fields, isError: reader.isTruncated,
                             mediaPayloadSize: payload.count)
    }

    private static func sbcFields(_ payload: [UInt8], _ reader: inout FieldReader) {
        guard let header = payload.first else { return }
        let isFragmented = header & 0x80 != 0
        reader.add(isFragmented ? "Remaining Fragments" : "Number of Frames", String(header & 0x0F))
        guard !isFragmented, let rate = AudioCodec.sbcFrameRate(Array(payload.dropFirst().prefix(3))) else { return }
        reader.add("Bitpool", String(rate.bitpool))
        reader.add("Bitrate", AudioCodec.kilobits(rate.bitrate))
    }
}
