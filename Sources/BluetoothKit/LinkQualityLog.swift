import Foundation

/// Ein Messpunkt aus dem Protokoll von bluetoothd („AuLQ“, Audio Link Quality).
/// Das Format ist nicht dokumentiert. Fehlende Felder bleiben deshalb nil.
public struct AudioLinkSample: Equatable, Sendable {
    public var deviceName: String
    public var bitrateKbps: Int?
    public var codec: String?
    public var band: String?
    public var jitterBufferMs: Int?
    public var noiseFloor: Int?
    public var retransmissionPercent: Int?
    public var rssi: Int?
    public var snr: Int?
    public var timestamp: Date?

    public init(deviceName: String, bitrateKbps: Int? = nil, codec: String? = nil, band: String? = nil,
                jitterBufferMs: Int? = nil, noiseFloor: Int? = nil, retransmissionPercent: Int? = nil,
                rssi: Int? = nil, snr: Int? = nil, timestamp: Date? = nil) {
        self.deviceName = deviceName
        self.bitrateKbps = bitrateKbps
        self.codec = codec
        self.band = band
        self.jitterBufferMs = jitterBufferMs
        self.noiseFloor = noiseFloor
        self.retransmissionPercent = retransmissionPercent
        self.rssi = rssi
        self.snr = snr
        self.timestamp = timestamp
    }

    /// Verbunden, aber es läuft kein Ton: bluetoothd schreibt dann Nullen statt Messwerten.
    public var isStreaming: Bool { (bitrateKbps ?? 0) > 0 }
}

public enum LinkQualityLog {
    /// Zerlegt eine Protokollzeile. Leer, wenn sie keinen AuLQ-Block enthält.
    public static func parse(line: String) -> [AudioLinkSample] {
        guard let start = line.range(of: "AuLQ [") else { return [] }
        let rest = line[start.upperBound...]
        // Das Ende kann fehlen, wenn das Protokoll die Zeile gekürzt hat.
        let body = rest.range(of: "}]").map { String(rest[..<$0.lowerBound]) } ?? String(rest)
        return body.components(separatedBy: "},").compactMap(sample)
    }

    private static func sample(_ chunk: String) -> AudioLinkSample? {
        guard let name = first(#"DvNm '([^']*)'"#, chunk) else { return nil }
        let rssi = int(#"RSSI (-?\d+)"#, chunk)
        return AudioLinkSample(
            deviceName: name,
            bitrateKbps: int(#"BtRt (\d+)"#, chunk),
            codec: first(#"Codc ([^,}]+)"#, chunk),
            band: first(#"Freq ([^,}]+)"#, chunk),
            jitterBufferMs: int(#"JtBf (\d+)"#, chunk),
            noiseFloor: int(#"NsFl (-?\d+)"#, chunk),
            retransmissionPercent: int(#"RtmR (\d+)"#, chunk),
            rssi: rssi == 0 ? nil : rssi,
            snr: int(#"SNR (-?\d+)"#, chunk),
            timestamp: first(#"Time: ([0-9\-]+ [0-9:.]+)"#, chunk).flatMap(date))
    }

    private static func date(_ text: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss"] {
            f.dateFormat = format
            if let d = f.date(from: text) { return d }
        }
        return nil
    }

    static func int(_ pattern: String, _ text: String) -> Int? { first(pattern, text).flatMap { Int($0) } }

    static func first(_ pattern: String, _ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespaces)
    }
}
