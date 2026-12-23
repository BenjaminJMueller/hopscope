import BluetoothKit
import Foundation

/// Erfundene Beispieldaten für Bildschirmfotos (`--demo`, `--bildschirmfotos ORDNER`).
/// Alle Adressen stammen aus dem Bereich AA-BB-CC und gehören keinem Gerät.
enum Demo {
    static let isActive = CommandLine.arguments.contains("--demo") || CommandLine.arguments.contains("--bildschirmfotos")

    static func devices(at time: Date) -> [LinkState] {
        let t = time.timeIntervalSinceReferenceDate
        func wave(_ period: Double, _ phase: Double) -> Double { sin(t / period + phase) + 0.4 * sin(t / period * 2.7 + phase) }
        var headphones = LinkState(address: "aa-bb-cc-00-11-22", name: "Studio-Kopfhörer", handle: 0x0B)
        headphones.isMaster = true
        headphones.supportsEDR = true
        headphones.isAudio = true
        headphones.rssi = 0
        headphones.rawRSSI = -48 + Int(4 * wave(9, 0))
        headphones.linkQuality = 250 + Int(3 * wave(7, 1))
        headphones.transmitPower = 4 + Int(2 * wave(20, 1))
        headphones.mode = 0
        headphones.afh = AFHMap([0xFF, 0xFF, 0x03, 0x00, 0xF0, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F])
        headphones.audio = AudioLinkSample(deviceName: headphones.name, bitrateKbps: 256 + Int(6 * wave(5, 0)), codec: "AAC-LC",
                                           jitterBufferMs: 120, noiseFloor: -93, retransmissionPercent: max(0, Int(3 + 3 * wave(6, 2))),
                                           rssi: headphones.rawRSSI, snr: 45)
        var mouse = LinkState(address: "aa-bb-cc-00-11-33", name: "Maus", handle: 0x0C)
        mouse.isMaster = true
        mouse.supportsEDR = true
        mouse.isHID = true
        mouse.rssi = 0
        mouse.rawRSSI = -61 + Int(5 * wave(11, 2))
        mouse.linkQuality = 238 + Int(8 * wave(8, 0))
        mouse.transmitPower = 2 + Int(2 * wave(17, 0))
        mouse.mode = 2
        mouse.interval = 18
        mouse.afh = AFHMap([0xFF, 0xFF, 0xFF, 0x01, 0xC0, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F])
        return [headphones, mouse]
    }
}
