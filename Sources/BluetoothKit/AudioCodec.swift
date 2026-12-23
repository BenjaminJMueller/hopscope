import Foundation

/// Codec aus einer AVDTP-Capability, sowohl als Angebot (mehrere Bits) als auch als Auswahl (je ein Bit).
struct AudioCodec {
    enum Format: Equatable { case sbc, mpegAudio, aac, atrac, aptX, vendor(UInt32, UInt16), unknown(UInt8) }

    let format: Format
    let name: String
    let summary: String
    let fields: [DecodedField]

    /// aptX schickt als einziges Verfahren keinen RTP-Kopf mit.
    var hasRTPHeader: Bool { format != .aptX }

    private struct Builder {
        var fields: [DecodedField] = []
        var parts: [String] = []

        /// Namen der gesetzten Bits; `names` beginnt beim höchsten Bit der Maske.
        mutating func bits(_ title: String, _ value: UInt8, _ masks: [(UInt8, String)], inSummary: Bool = true) {
            var names: [String] = []
            for (mask, name) in masks where value & mask != 0 { names.append(name) }
            fields.append(DecodedField(name: title, value: names.isEmpty ? "None" : names.joined(separator: ", ")))
            // Nur eindeutige Angaben gehören in die Kurzform
            if inSummary && names.count == 1 { parts.append(names[0]) }
        }

        mutating func add(_ title: String, _ value: String, inSummary: Bool = false) {
            fields.append(DecodedField(name: title, value: value))
            if inSummary { parts.append(value) }
        }
    }

    /// `bytes` beginnt mit dem Medientyp.
    static func parse(_ bytes: [UInt8]) -> AudioCodec? {
        guard bytes.count >= 2 else { return nil }
        let media = bytes[0] >> 4
        let type = bytes[1]
        let info = Array(bytes[2...])
        var builder = Builder()
        let format: Format
        let name: String
        // Nur Audio; Video-Codecs verwenden dieselben Nummern anders
        guard media == 0 else {
            name = "Video Codec " + FieldText.hex8(type)
            builder.add("Codec Information", FieldText.raw(info))
            return AudioCodec(format: .unknown(type), name: name, summary: name, fields: builder.fields)
        }
        switch type {
        case 0x00:
            format = .sbc
            name = "SBC"
            sbc(info, &builder)
        case 0x01:
            format = .mpegAudio
            name = "MPEG-1,2 Audio"
            mpeg(info, &builder)
        case 0x02:
            format = .aac
            name = "AAC"
            aac(info, &builder)
        case 0x04:
            format = .atrac
            name = "ATRAC"
            builder.add("Codec Information", FieldText.raw(info))
        case 0xFF:
            var reader = ByteReader(info)
            guard let vendor = reader.u32le(), let codec = reader.u16le() else { return nil }
            name = vendorName(vendor, codec)
            format = name == "aptX" ? .aptX : .vendor(vendor, codec)
            let company = UInt16(truncatingIfNeeded: vendor)
            builder.add("Vendor ID", FieldText.hex32(vendor) + " (" + (AssignedNumbers.company(company) ?? "Unknown") + ")")
            builder.add("Vendor Codec ID", FieldText.hex16(codec) + " (" + name + ")")
            vendorDetails(name, reader.rest, &builder)
        default:
            format = .unknown(type)
            name = "Codec " + FieldText.hex8(type)
            builder.add("Codec Information", FieldText.raw(info))
        }
        let summary = ([name] + builder.parts).joined(separator: ", ")
        return AudioCodec(format: format, name: name, summary: summary, fields: builder.fields)
    }

    // MARK: SBC

    private static func sbc(_ info: [UInt8], _ builder: inout Builder) {
        guard info.count >= 4 else {
            builder.add("Codec Information", FieldText.raw(info))
            return
        }
        builder.bits("Sampling Frequency", info[0], [(0x80, "16 kHz"), (0x40, "32 kHz"), (0x20, "44.1 kHz"), (0x10, "48 kHz")])
        builder.bits("Channel Mode", info[0], [(0x08, "Mono"), (0x04, "Dual Channel"), (0x02, "Stereo"), (0x01, "Joint Stereo")])
        builder.bits("Block Length", info[1], [(0x80, "4"), (0x40, "8"), (0x20, "12"), (0x10, "16")], inSummary: false)
        builder.bits("Subbands", info[1], [(0x08, "4"), (0x04, "8")], inSummary: false)
        builder.bits("Allocation Method", info[1], [(0x02, "SNR"), (0x01, "Loudness")], inSummary: false)
        builder.add("Minimum Bitpool", String(info[2]))
        builder.add("Maximum Bitpool", String(info[3]))
        if let rate = sbcConfiguredRate(info) {
            builder.add("Maximum Bitrate", kilobits(rate))
            builder.parts.append("up to " + kilobits(rate))
        }
    }

    private static func sbcConfiguredRate(_ info: [UInt8]) -> Double? {
        let rates: [UInt8: Double] = [0x80: 16_000, 0x40: 32_000, 0x20: 44_100, 0x10: 48_000]
        let blockCounts: [UInt8: Int] = [0x80: 4, 0x40: 8, 0x20: 12, 0x10: 16]
        let bandCounts: [UInt8: Int] = [0x08: 4, 0x04: 8]
        // Bei einem Angebot sind mehrere Bits gesetzt, dann findet sich hier nichts
        guard let rate = rates[info[0] & 0xF0], let blocks = blockCounts[info[1] & 0xF0],
              let bands = bandCounts[info[1] & 0x0C] else { return nil }
        let mode = info[0] & 0x0F
        guard mode == 1 || mode == 2 || mode == 4 || mode == 8 else { return nil }
        return sbcRate(frequency: rate, blocks: blocks, bands: bands, isMono: mode == 8, isDual: mode == 4,
                       isJoint: mode == 1, bitpool: Int(info[3]))
    }

    /// Bitrate nach A2DP, Kapitel 12.9 (Länge eines SBC-Rahmens mal Rahmen je Sekunde)
    private static func sbcRate(frequency: Double, blocks: Int, bands: Int, isMono: Bool, isDual: Bool,
                                isJoint: Bool, bitpool: Int) -> Double {
        let channels = isMono ? 1 : 2
        let header = 4 + (4 * bands * channels) / 8
        var bits = blocks * bitpool
        if isDual { bits *= 2 }
        if isJoint { bits += bands }
        let length = header + (bits + 7) / 8
        return Double(8 * length) * frequency / Double(bands * blocks)
    }

    /// Tatsächliche Bitrate aus dem Kopf des ersten SBC-Rahmens
    static func sbcFrameRate(_ frame: [UInt8]) -> (bitpool: Int, bitrate: Double)? {
        guard frame.count >= 3, frame[0] == 0x9C else { return nil }
        let frequencies: [Double] = [16_000, 32_000, 44_100, 48_000]
        let frequency = frequencies[Int(frame[1] >> 6)]
        let blocks = (Int((frame[1] >> 4) & 3) + 1) * 4
        let mode = (frame[1] >> 2) & 3
        let bands = frame[1] & 1 == 0 ? 4 : 8
        let bitpool = Int(frame[2])
        let rate = sbcRate(frequency: frequency, blocks: blocks, bands: bands, isMono: mode == 0, isDual: mode == 1,
                           isJoint: mode == 3, bitpool: bitpool)
        return (bitpool, rate)
    }

    // MARK: MPEG und AAC

    private static func mpeg(_ info: [UInt8], _ builder: inout Builder) {
        guard info.count >= 4 else {
            builder.add("Codec Information", FieldText.raw(info))
            return
        }
        builder.bits("Layer", info[0], [(0x80, "Layer I"), (0x40, "Layer II"), (0x20, "Layer III")])
        builder.bits("Channel Mode", info[0], [(0x08, "Mono"), (0x04, "Dual Channel"), (0x02, "Stereo"), (0x01, "Joint Stereo")])
        builder.bits("Sampling Frequency", info[1], [
            (0x20, "16 kHz"), (0x10, "22.05 kHz"), (0x08, "24 kHz"), (0x04, "32 kHz"), (0x02, "44.1 kHz"), (0x01, "48 kHz"),
        ])
        builder.add("Variable Bitrate", info[2] & 0x80 != 0 ? "Supported" : "Not Supported")
        let mask = UInt64(info[2] & 0x7F) << 8 | UInt64(info[3])
        builder.add("Bitrate Mask", FieldText.hex(mask, bytes: 2))
    }

    private static func aac(_ info: [UInt8], _ builder: inout Builder) {
        guard info.count >= 6 else {
            builder.add("Codec Information", FieldText.raw(info))
            return
        }
        builder.bits("Object Type", info[0], [
            (0x80, "MPEG-2 AAC LC"), (0x40, "MPEG-4 AAC LC"), (0x20, "MPEG-4 AAC LTP"), (0x10, "MPEG-4 AAC Scalable"),
            (0x08, "MPEG-4 HE-AAC"), (0x04, "MPEG-4 HE-AACv2"), (0x02, "MPEG-4 AAC-ELDv2"),
        ])
        // Zwölf Bits über zwei Bytes
        let low: [(UInt8, String)] = [
            (0x80, "8 kHz"), (0x40, "11.025 kHz"), (0x20, "12 kHz"), (0x10, "16 kHz"),
            (0x08, "22.05 kHz"), (0x04, "24 kHz"), (0x02, "32 kHz"), (0x01, "44.1 kHz"),
        ]
        let high: [(UInt8, String)] = [(0x80, "48 kHz"), (0x40, "64 kHz"), (0x20, "88.2 kHz"), (0x10, "96 kHz")]
        var frequencies: [String] = []
        for (mask, name) in low where info[1] & mask != 0 { frequencies.append(name) }
        for (mask, name) in high where info[2] & mask != 0 { frequencies.append(name) }
        builder.add("Sampling Frequency", frequencies.joined(separator: ", "), inSummary: frequencies.count == 1)
        builder.bits("Channels", info[2], [
            (0x08, "1 Channel"), (0x04, "2 Channels"), (0x02, "5.1 Channels"), (0x01, "7.1 Channels"),
        ])
        let isVariable = info[3] & 0x80 != 0
        builder.add("Variable Bitrate", isVariable ? "Supported" : "Not Supported")
        let high7 = UInt32(info[3] & 0x7F) << 16
        let middle = UInt32(info[4]) << 8
        let rate = high7 | middle | UInt32(info[5])
        let text = rate == 0 ? "Unknown" : kilobits(Double(rate))
        builder.add(isVariable ? "Peak Bitrate" : "Bitrate", text)
        if rate != 0 { builder.parts.append((isVariable ? "up to " : "") + text) }
    }

    // MARK: Herstellercodecs

    private static func vendorName(_ vendor: UInt32, _ codec: UInt16) -> String {
        switch (vendor, codec) {
        case (0x0000_004F, 0x0001): return "aptX"
        case (0x0000_00D7, 0x0024): return "aptX HD"
        case (0x0000_000A, 0x0001): return "FastStream"
        case (0x0000_000A, 0x0002), (0x0000_00D7, 0x0002): return "aptX Low Latency"
        case (0x0000_00D7, 0x00AD): return "aptX Adaptive"
        case (0x0000_012D, 0x00AA): return "LDAC"
        case (0x0000_00E0, 0x0001): return "Opus"
        default:
            let company = AssignedNumbers.company(UInt16(truncatingIfNeeded: vendor)) ?? "Vendor " + FieldText.hex32(vendor)
            return company + " Codec " + FieldText.hex16(codec)
        }
    }

    private static func vendorDetails(_ name: String, _ info: [UInt8], _ builder: inout Builder) {
        if (name == "aptX" || name == "aptX HD"), let value = info.first {
            let rates: [UInt8: Double] = [0x80: 16_000, 0x40: 32_000, 0x20: 44_100, 0x10: 48_000]
            builder.bits("Sampling Frequency", value, [(0x80, "16 kHz"), (0x40, "32 kHz"), (0x20, "44.1 kHz"), (0x10, "48 kHz")])
            builder.bits("Channel Mode", value, [(0x08, "Mono"), (0x04, "Dual Channel"), (0x02, "Stereo"), (0x01, "Joint Stereo")])
            // Feste Verdichtung 4:1 von 16 beziehungsweise 24 Bit, zwei Kanäle
            if let rate = rates[value & 0xF0], value & 0x08 == 0 {
                let bits: Double = name == "aptX" ? 16 : 24
                let text = kilobits(rate * 2 * bits / 4)
                builder.add("Bitrate", text, inSummary: true)
            }
        } else if name == "LDAC", info.count >= 2 {
            builder.bits("Sampling Frequency", info[0], [
                (0x20, "44.1 kHz"), (0x10, "48 kHz"), (0x08, "88.2 kHz"), (0x04, "96 kHz"),
                (0x02, "176.4 kHz"), (0x01, "192 kHz"),
            ])
            builder.bits("Channel Mode", info[1], [(0x04, "Mono"), (0x02, "Dual Channel"), (0x01, "Stereo")])
        } else if !info.isEmpty {
            builder.add("Codec Information", FieldText.raw(info))
        }
    }

    static func kilobits(_ rate: Double) -> String {
        String(format: "%.0f kbit/s", rate / 1_000)
    }
}
