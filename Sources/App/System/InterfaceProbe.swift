import Foundation
import IOBluetooth
import ObjectiveC

/// Listet zur Laufzeit, welche (teils privaten) Methoden von IOBluetooth es auf
/// diesem macOS gibt. Läuft in der CI und in der App unter „Hilfe“.
enum InterfaceProbe {
    static func methods(of type: AnyClass) -> [String: String] {
        var count: UInt32 = 0
        guard let list = class_copyMethodList(type, &count) else { return [:] }
        defer { free(list) }
        var result: [String: String] = [:]
        for i in 0 ..< Int(count) {
            let encoding = method_getTypeEncoding(list[i]).map { String(cString: $0) } ?? "?"
            result[NSStringFromSelector(method_getName(list[i]))] = encoding
        }
        return result
    }

    static func report() -> String {
        var lines = ["macOS " + ProcessInfo.processInfo.operatingSystemVersionString]
        for name in ["IOBluetoothHostController", "IOBluetoothDevice"] {
            guard let type = NSClassFromString(name) else { lines.append("\(name): fehlt"); continue }
            let found = methods(of: type)
            lines.append("== \(name): \(found.count) Methoden")
            lines += found.keys.sorted().map { "\($0)  \(found[$0] ?? "")" }
        }
        return lines.joined(separator: "\n")
    }
}
