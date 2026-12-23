import Foundation

/// Angaben aus `system_profiler SPBluetoothDataType -json`: Controller und bekannte Geräte.
public struct SystemProfile: Equatable, Sendable {
    /// Schlüssel und Werte in der Schreibweise von system_profiler, Reihenfolge alphabetisch
    public var controller: [String: String] = [:]
    public var devices: [Device] = []

    public struct Device: Equatable, Sendable {
        public var name: String
        public var address: DeviceAddress?
        public var isConnected: Bool
        public var properties: [String: String]

        public var rssi: Int? { properties["device_rssi"].flatMap { Int($0) } }
        public var firmware: String? { properties["device_firmwareVersion"] }
        public var vendorID: String? { properties["device_vendorID"] }
        public var productID: String? { properties["device_productID"] }
        public var services: String? { properties["device_services"] }
    }

    public static func parse(_ data: Data) -> SystemProfile? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let section = (root["SPBluetoothDataType"] as? [[String: Any]])?.first else { return nil }
        var profile = SystemProfile()
        profile.controller = strings(section["controller_properties"])
        for (key, connected) in [("device_connected", true), ("device_not_connected", false)] {
            for entry in section[key] as? [[String: Any]] ?? [] {
                for name in entry.keys.sorted() {
                    let properties = strings(entry[name])
                    guard !properties.isEmpty else { continue }
                    profile.devices.append(Device(name: name,
                                                  address: properties["device_address"].flatMap { DeviceAddress($0) },
                                                  isConnected: connected, properties: properties))
                }
            }
        }
        return profile
    }

    private static func strings(_ value: Any?) -> [String: String] {
        (value as? [String: Any] ?? [:]).compactMapValues { $0 as? String ?? ($0 as? NSNumber)?.stringValue }
    }
}
