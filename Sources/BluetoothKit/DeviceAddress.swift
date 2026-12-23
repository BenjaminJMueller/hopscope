import Foundation

/// Bluetooth-Geräteadresse. IOBluetooth schreibt sie mit Bindestrichen und klein,
/// system_profiler mit Doppelpunkten und groß; verglichen wird die normalisierte Form.
public struct DeviceAddress: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// Sechs Bytes in Anzeigereihenfolge (höchstes zuerst)
    public let bytes: [UInt8]

    public init?(_ text: String) {
        guard let bytes = Hex.bytes(text), bytes.count == 6 else { return nil }
        self.bytes = bytes
    }

    /// Aus einem HCI-Paket: dort steht das niederwertigste Byte zuerst.
    public init?(littleEndian bytes: [UInt8]) {
        guard bytes.count == 6 else { return nil }
        self.bytes = bytes.reversed()
    }

    public var description: String { Hex.string(bytes, separator: "-").lowercased() }

    public static func < (a: DeviceAddress, b: DeviceAddress) -> Bool { a.bytes.lexicographicallyPrecedes(b.bytes) }
}
