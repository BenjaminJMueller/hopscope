import Foundation

public enum ConnectionHandle {
    /// 0 ist zwar laut Norm erlaubt, steht in macOS aber für „unbekannt“. Ab 0x0F00 sind die Werte reserviert.
    public static func isValid(_ handle: UInt16) -> Bool { (1 ... 0x0EFF).contains(handle) }
}

/// Summiert gesendete Bytes aus der gemeldeten Bitrate.
public struct ByteCounter: Equatable, Sendable {
    public private(set) var bytes = 0.0
    /// Zeitpunkt der letzten Messung mit laufendem Ton
    public private(set) var last: Date?
    private var previous: Date?

    public init() {}

    public mutating func add(kilobitsPerSecond rate: Int?, at time: Date) {
        guard let rate, rate > 0 else { return pause() }
        if let previous { bytes += Double(rate) * 125 * max(0, time.timeIntervalSince(previous)) }
        previous = time
        last = time
    }

    /// Die Zeit bis zur nächsten Messung zählt nicht mit.
    public mutating func pause() { previous = nil }
}

/// Verteilt die Einträge einer Legende auf Zeilen.
public enum LegendLayout {
    public struct Place: Equatable, Sendable {
        public let x: Double, row: Int, width: Double
    }

    /// `widths`: Textbreiten. Jeder Eintrag braucht dazu `marker` für das Farbfeld und `gap` Abstand.
    public static func place(_ widths: [Double], in total: Double, marker: Double = 11, gap: Double = 11) -> [Place] {
        var x = 0.0, row = 0
        return widths.map { full in
            let width = min(full, max(0, total - marker))
            if x > 0, x + marker + width > total { x = 0; row += 1 }
            defer { x += marker + width + gap }
            return Place(x: x, row: row, width: width)
        }
    }
}

extension AssignedNumbers {
    /// Firmennummer aus der LMP-Version. 0 gehört Ericsson, ist bei neueren Geräten aber nur ein leeres Feld.
    public static func manufacturer(_ id: UInt16, lmp: UInt8) -> UInt16? {
        id != 0 ? id : (1 ... 2).contains(lmp) ? 0 : nil
    }

    /// Hersteller aus der Geräteauskunft. `source` 1: Nummer der Bluetooth SIG, 2: USB-Nummer.
    /// USB-Nummern folgen einer anderen Liste, davon ist hier nur die von Apple bekannt.
    public static func vendor(_ hex: String?, source: UInt16?) -> String? {
        guard let hex, let id = UInt16(hex.lowercased().replacingOccurrences(of: "0x", with: ""), radix: 16), id != 0 else { return nil }
        if id == 0x05AC, source != 1 { return company(0x004C) }
        if id == 0x004C, source != 2 { return company(0x004C) }
        return source == 1 ? company(id) : nil
    }
}

/// Entfernt Angaben, die ein Gerät oder eine Person erkennbar machen.
public enum Redaction {
    public static func clean(_ text: String, names: [String]) -> String {
        var result = text
        for (index, name) in names.enumerated().sorted(by: { $0.element.count > $1.element.count }) where name.count > 1 {
            result = result.replacingOccurrences(of: name, with: "[Name \(index + 1)]")
        }
        for (pattern, replacement) in [("[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", "[UUID]"),
                                       ("([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}", "[Adresse]"),
                                       ("(?<![0-9A-Za-z])(0x)?[0-9A-Fa-f]{12}(?![0-9A-Za-z])", "[Adresse]")] {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return result
    }
}
