import Foundation

/// Ereignisprotokoll der App (Fenster „Event Log“).
final class EventLog {
    static let shared = EventLog()
    enum Level { case info, warning, error }
    struct Entry { let time: Date; let level: Level; let text: String }

    private(set) var entries: [Entry] = []
    private(set) var warnings = 0
    private(set) var errors = 0
    var isEnabled = true
    var mirrorsToFile = false
    var onChange: ((Entry?) -> Void)?
    static let mirrorPath = "/tmp/events.log"

    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    func add(_ text: String, _ level: Level = .info) {
        guard isEnabled else { return }
        let entry = Entry(time: Date(), level: level, text: text)
        entries.append(entry)
        if entries.count > 5000 { entries.removeFirst(1000) }
        if level == .warning { warnings += 1 }
        if level == .error { errors += 1 }
        if mirrorsToFile { mirror(entry) }
        onChange?(entry)
    }

    func clear() {
        entries.removeAll()
        warnings = 0
        errors = 0
        onChange?(nil)
    }

    static func line(_ entry: Entry) -> String {
        let mark: String
        switch entry.level {
        case .info: mark = ""
        case .warning: mark = "WARNING: "
        case .error: mark = "ERROR: "
        }
        return "\(format.string(from: entry.time)): \(mark)\(entry.text)"
    }

    var text: String { entries.map(Self.line).joined(separator: "\n") }

    private func mirror(_ entry: Entry) {
        let data = Data((Self.line(entry) + "\n").utf8)
        // O_NOFOLLOW: /tmp ist für alle beschreibbar, einem fremden Verweis darf die App nicht folgen.
        let file = Darwin.open(Self.mirrorPath, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
        guard file >= 0 else { return }
        defer { close(file) }
        _ = data.withUnsafeBytes { write(file, $0.baseAddress, $0.count) }
    }
}
