import BluetoothKit
import Foundation

/// Startet kleine Systemprogramme und liest deren Ausgabe.
enum Tool {
    /// Läuft im Hintergrund, meldet sich auf dem Hauptthread.
    static func run(_ path: String, _ arguments: [String], _ done: @escaping (Data, Int32) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else {
                DispatchQueue.main.async { done(Data(), -1) }
                return
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let status = process.terminationStatus
            DispatchQueue.main.async { done(data, status) }
        }
    }
}

/// Zwei Quellen, die macOS ohne Sonderrechte hergibt: system_profiler (Controller,
/// Geräte, RSSI) und die AuLQ-Zeilen im Protokoll von bluetoothd (Codec, Bitrate,
/// Wiederholungen). Ein Aufruf von system_profiler löst bei bluetoothd eine neue
/// AuLQ-Zeile aus, deshalb laufen beide zusammen (beobachtet von BTPhone Info).
final class SystemFeed {
    static let shared = SystemFeed()

    private(set) var profile: SystemProfile?
    private(set) var audio: [String: (sample: AudioLinkSample, received: Date)] = [:]
    /// Gesetzt, wenn das Protokoll nicht lesbar ist (nur Administratoren dürfen das)
    private(set) var logProblem: String?
    private var process: Process?
    private var buffer = Data()
    private var isReading = false
    private var waiting: [() -> Void] = []

    func start() {
        guard !Demo.isActive, process == nil else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["stream", "--style", "compact", "--predicate",
                             "process == \"bluetoothd\" AND eventMessage CONTAINS \"AuLQ [\""]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { SystemFeed.shared.receive(data) }
        }
        process.terminationHandler = { ended in
            DispatchQueue.main.async {
                guard SystemFeed.shared.process === ended else { return }
                SystemFeed.shared.process = nil
                SystemFeed.shared.logProblem = tr("Das Bluetooth-Protokoll ist nicht lesbar. Dafür braucht es ein Administratorkonto.")
            }
        }
        do {
            try process.run()
            self.process = process
            logProblem = nil
        } catch {
            logProblem = error.localizedDescription
        }
    }

    func stop() {
        let running = process
        process = nil
        running?.terminate()
        buffer.removeAll()
    }

    /// Liest system_profiler neu. Läuft gerade eine Abfrage, gilt deren Ergebnis.
    func refresh(_ done: (() -> Void)? = nil) {
        guard !Demo.isActive else { done?(); return }
        if let done { waiting.append(done) }
        guard !isReading else { return }
        isReading = true
        Tool.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"]) { [self] data, _ in
            isReading = false
            if let new = SystemProfile.parse(data) { profile = new }
            let ready = waiting
            waiting.removeAll()
            ready.forEach { $0() }
        }
    }

    /// Nur frische Werte: nach 15 s ohne neue Zeile läuft vermutlich kein Ton mehr.
    func audioSample(named name: String) -> AudioLinkSample? {
        guard let entry = audio[name], Date().timeIntervalSince(entry.received) < 15, entry.sample.isStreaming else { return nil }
        return entry.sample
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex ..< end], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex ... end)
            for sample in LinkQualityLog.parse(line: line) { audio[sample.deviceName] = (sample, Date()) }
        }
        if buffer.count > 1_000_000 { buffer.removeAll() }
    }
}
