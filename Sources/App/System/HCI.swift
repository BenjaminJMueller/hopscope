import BluetoothKit
import Foundation
import IOBluetooth

/// Zugriff auf die nicht dokumentierten HCI-Methoden von IOBluetoothHostController.
/// Jede Methode wird vor dem Aufruf geprüft: fehlt
/// sie, liefert der Aufruf nil statt abzustürzen. Nur vom Hauptthread aus benutzen.
final class HCI {
    static let shared = HCI()

    typealias Pointer8 = UnsafeMutablePointer<UInt8>
    typealias Pointer16 = UnsafeMutablePointer<UInt16>

    struct Failure: Error, CustomStringConvertible {
        let method: String
        let code: Int32?
        var isHollow = false
        var description: String {
            if isHollow { return tr("macOS nimmt den Befehl an, liefert aber kein Ergebnis. Die App sendet ihn deshalb nicht.") }
            guard let code else { return tr("Dieses macOS kennt den Aufruf nicht: %@", method) }
            return String(format: "%@: 0x%08X", method, UInt32(bitPattern: code))
        }
    }

    /// Letzter Rückgabewert je Methode, für die Übersicht „Schnittstellen“
    private(set) var results: [String: Int32] = [:]
    private var logged: [String: Int32] = [:]
    /// Aufrufe, die das Programm blockiert haben. Sie werden im Takt der Messung nicht wiederholt.
    private var slow: Set<String> = []

    private var controller: IOBluetoothHostController? { IOBluetoothHostController.default() }

    /// macOS 26.2 beantwortet diese Aufrufe mit „Erfolg“, auch für eine Verbindung, die es nicht gibt, und liefert keinen
    /// Wert. Dann sagt „Erfolg“ nichts aus, und Befehle zum Ändern wären wirkungslos.
    static let inventedHandle: UInt16 = 0x0EFE
    private(set) lazy var isHollow: Bool = {
        let answer = rawByte("BluetoothHCIRoleDiscovery:outCurrentRole:", Self.inventedHandle)
        return answer.code == 0 && answer.bytes == nil
    }()

    private func requireEffect(_ method: String) throws {
        if isHollow { throw Failure(method: method, code: nil, isHollow: true) }
    }

    func has(_ method: String) -> Bool { controller?.responds(to: NSSelectorFromString(method)) ?? false }

    private func call<Function>(_ method: String, as type: Function.Type, polling: Bool = false, handle: UInt16? = nil,
                                _ run: (Function, AnyObject, Selector) -> Int32) throws {
        let selector = NSSelectorFromString(method)
        guard !Demo.isActive, let controller, controller.responds(to: selector),
              let implementation = controller.method(for: selector) else { throw Failure(method: method, code: nil) }
        if polling, slow.contains(method) { throw Failure(method: method, code: results[method]) }
        let start = ProcessInfo.processInfo.systemUptime
        let code = run(unsafeBitCast(implementation, to: type), controller, selector)
        let duration = ProcessInfo.processInfo.systemUptime - start
        if duration > 0.5, slow.insert(method).inserted {
            EventLog.shared.add(tr("%@ antwortet erst nach %.1f s und wird nicht mehr laufend abgefragt.", method, duration), .warning)
        }
        // Je Verbindung merken: sonst wechselt das Ergebnis bei zwei Geräten ständig und füllt das Protokoll.
        let key = method + (handle.map(String.init) ?? "")
        if logged[key] != code, code != 0 {
            EventLog.shared.add(Failure(method: method, code: code).description, .warning)
        }
        logged[key] = code
        results[method] = code
        guard code == 0 else { throw Failure(method: method, code: code) }
    }

    // MARK: Verbindung

    /// Manche Aufrufe melden Erfolg, ohne einen Wert zu liefern. Bleibt der Startwert zweimal stehen, gibt es keinen.
    private func written(_ read: (inout UInt8) -> Bool) -> UInt8? {
        for start: UInt8 in [0xA5, 0x5A] {
            var value = start
            guard read(&value) else { return nil }
            if value != start { return value }
        }
        return nil
    }

    private func handleByte(_ method: String, _ handle: UInt16) -> UInt8? {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, Pointer8) -> Int32
        return written { value in
            (try? call(method, as: Function.self, polling: true, handle: handle) { $0($1, $2, handle, &value) }) != nil
        }
    }

    func rssi(_ handle: UInt16) -> Int? {
        handleByte("BluetoothHCIReadRSSI:outRSSI:", handle).flatMap { $0 == 127 ? nil : Int(Int8(bitPattern: $0)) }
    }

    func linkQuality(_ handle: UInt16) -> Int? { handleByte("BluetoothHCIReadLinkQuality:outLinkQuality:", handle).map(Int.init) }

    /// true: dieser Mac ist Master
    func isMaster(_ handle: UInt16) -> Bool? { handleByte("BluetoothHCIRoleDiscovery:outCurrentRole:", handle).map { $0 == 0 } }

    func transmitPower(_ handle: UInt16, maximum: Bool = false) -> Int? {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, UInt8, Pointer8) -> Int32
        let method = "BluetoothHCIReadTransmitPowerLevel:inType:outTransmitPowerLevel:"
        return written { value in
            (try? call(method, as: Function.self, polling: true, handle: handle) { $0($1, $2, handle, maximum ? 1 : 0, &value) }) != nil
        }.map { Int(Int8(bitPattern: $0)) }
    }

    func afhMap(_ handle: UInt16) -> AFHMap? {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, Pointer8, Pointer8) -> Int32
        var mode: UInt8 = 0
        var map = [UInt8](repeating: 0, count: 10)
        let method = "BluetoothHCIReadAFHChannelMap:outAFHMode:outAFHChannelMap:"
        guard (try? call(method, as: Function.self, polling: true, handle: handle) { $0($1, $2, handle, &mode, &map) }) != nil else { return nil }
        // Eine leere Karte ist kein Messwert: ohne benutzte Kanäle gäbe es die Verbindung nicht.
        return AFHMap(map).flatMap { $0.usedCount > 0 ? $0 : nil }
    }

    private func handleWord(_ method: String, _ handle: UInt16) throws -> UInt16 {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, Pointer16) -> Int32
        try requireEffect(method)
        var value: UInt16 = 0
        try call(method, as: Function.self) { $0($1, $2, handle, &value) }
        return value
    }

    func linkPolicy(_ handle: UInt16) throws -> UInt16 { try handleWord("BluetoothHCIReadLinkPolicySettings:outLinkPolicySettings:", handle) }
    func supervisionTimeout(_ handle: UInt16) throws -> UInt16 {
        try handleWord("BluetoothHCIReadLinkSupervisionTimeout:outLinkSupervisionTimeout:", handle)
    }
    func failedContacts(_ handle: UInt16) throws -> UInt16 {
        try handleWord("BluetoothHCIReadFailedContactCounter:outFailedContactCounter:", handle)
    }

    func setLinkPolicy(_ handle: UInt16, _ policy: UInt16) throws {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, UInt16) -> Int32
        try requireEffect("BluetoothHCIWriteLinkPolicySettings:inLinkPolicySettings:")
        try call("BluetoothHCIWriteLinkPolicySettings:inLinkPolicySettings:", as: Function.self) { $0($1, $2, handle, policy) }
    }

    func setPacketTypes(_ handle: UInt16, _ types: UInt16) throws {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, UInt16, UnsafeMutableRawPointer) -> Int32
        try requireEffect("BluetoothHCIChangeConnectionPacketType:inPacketType:outConnectionPacketTypeChangedResults:")
        // Ergebnisstruktur: Handle und Pakettypen. Der Puffer ist absichtlich größer.
        var result = [UInt8](repeating: 0, count: 32)
        try call("BluetoothHCIChangeConnectionPacketType:inPacketType:outConnectionPacketTypeChangedResults:", as: Function.self) {
            $0($1, $2, handle, types, &result)
        }
    }

    func switchRole(_ address: DeviceAddress, toMaster: Bool) throws {
        typealias Function = @convention(c) (AnyObject, Selector, UnsafeRawPointer, UInt8, UnsafeMutableRawPointer) -> Int32
        var result = [UInt8](repeating: 0, count: 32)
        let bytes = address.bytes
        try requireEffect("BluetoothHCISwitchRole:inRole:outRoleChangeResults:")
        try call("BluetoothHCISwitchRole:inRole:outRoleChangeResults:", as: Function.self) {
            $0($1, $2, bytes, toMaster ? 0 : 1, &result)
        }
    }

    fileprivate func remote(_ method: String, _ handle: UInt16) -> [UInt8]? {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, UnsafeMutableRawPointer) -> Int32
        return filled(64) { buffer in (try? call(method, as: Function.self) { $0($1, $2, handle, buffer) }) != nil }
    }

    /// Wie `written` für ganze Puffer. nil, wenn der Aufruf scheitert oder nichts hineinschreibt.
    private func filled(_ count: Int, _ read: (Pointer8) -> Bool) -> [UInt8]? {
        for start: UInt8 in [0xA5, 0x5A] {
            var buffer = [UInt8](repeating: start, count: count)
            guard buffer.withUnsafeMutableBufferPointer({ read($0.baseAddress!) }) else { return nil }
            // Unbeschriebene Bytes am Ende sollen nicht als Werte gelten.
            if let last = buffer.lastIndex(where: { $0 != start }) {
                for index in buffer.index(after: last) ..< buffer.endIndex { buffer[index] = 0 }
                return buffer
            }
        }
        return nil
    }

    // MARK: Controller

    struct Version { var hci: UInt8 = 0; var hciRevision: UInt16 = 0; var lmp: UInt8 = 0; var manufacturer: UInt16 = 0; var lmpSubversion: UInt16 = 0 }

    func version() -> Version? {
        typealias Function = @convention(c) (AnyObject, Selector, Pointer8, Pointer16, Pointer8, Pointer16, Pointer16) -> Int32
        var v = Version()
        let method = "BluetoothHCIReadLocalVersionInformation:outHCIRevision:outLMPVersion:outManufacturerName:outLMPSubversion:"
        guard (try? call(method, as: Function.self) {
            $0($1, $2, &v.hci, &v.hciRevision, &v.lmp, &v.manufacturer, &v.lmpSubversion)
        }) != nil else { return nil }
        // Nur Nullen heißt: macOS hat nichts eingetragen.
        return v.lmp == 0 && v.manufacturer == 0 && v.lmpSubversion == 0 ? nil : v
    }

    func features() -> [UInt8]? {
        typealias Function = @convention(c) (AnyObject, Selector, Pointer8) -> Int32
        // Die Struktur BluetoothHCISupportedFeatures speichert das höchste Byte zuerst.
        return filled(8) { buffer in
            (try? call("BluetoothHCIReadLocalSupportedFeatures:", as: Function.self) { $0($1, $2, buffer) }) != nil
        }.flatMap { $0.contains { $0 != 0 } ? $0.reversed() : nil }
    }

    private func byte(_ method: String) -> UInt8? {
        typealias Function = @convention(c) (AnyObject, Selector, Pointer8) -> Int32
        return written { value in (try? call(method, as: Function.self) { $0($1, $2, &value) }) != nil }
    }

    private func setByte(_ method: String, _ value: UInt8) throws {
        typealias Function = @convention(c) (AnyObject, Selector, UInt8) -> Int32
        try requireEffect(method)
        try call(method, as: Function.self) { $0($1, $2, value) }
    }

    func inquiryMode() -> UInt8? { byte("BluetoothHCIReadInquiryMode:") }
    func setInquiryMode(_ value: UInt8) throws { try setByte("BluetoothHCIWriteInquiryMode:", value) }
    func inquiryPower() -> Int? { byte("BluetoothHCIReadInquiryResponseTransmitPowerLevel:").map { Int(Int8(bitPattern: $0)) } }
    func setInquiryPower(_ value: Int8) throws {
        typealias Function = @convention(c) (AnyObject, Selector, Int8) -> Int32
        try requireEffect("BluetoothHCIWriteInquiryTransmitPowerLevel:")
        try call("BluetoothHCIWriteInquiryTransmitPowerLevel:", as: Function.self) { $0($1, $2, value) }
    }
    func simplePairing() -> Bool? { byte("BluetoothHCIReadSimplePairingMode:").map { $0 != 0 } }
    func setSimplePairing(_ on: Bool) throws { try setByte("BluetoothHCIWriteSimplePairingMode:", on ? 1 : 0) }
    func setSimplePairingDebug(_ on: Bool) throws { try setByte("BluetoothHCIWriteSimplePairingDebugMode:", on ? 1 : 0) }

    func inquiryResponse() -> [UInt8]? {
        typealias Function = @convention(c) (AnyObject, Selector, Pointer8, Pointer8) -> Int32
        var fec: UInt8 = 0
        let method = "BluetoothHCIReadExtendedInquiryResponse:outExtendedInquiryResponse:"
        return filled(240) { buffer in (try? call(method, as: Function.self) { $0($1, $2, &fec, buffer) }) != nil }
    }

    func setPower(_ on: Bool) throws {
        typealias Function = @convention(c) (AnyObject, Selector, Int32) -> Int32
        try call("setPowerState:", as: Function.self) { $0($1, $2, on ? 1 : 0) }
        isRestarting = false
    }

    /// Bluetooth ist aus und soll gleich wieder angehen.
    private var isRestarting = false

    /// Schaltet aus und nach drei Sekunden wieder ein. Klappt das nicht gleich, folgen vier weitere Versuche.
    func restart(_ done: @escaping (Error?) -> Void) {
        do { try setPower(false) } catch { return done(error) }
        isRestarting = true
        powerOn(attempts: 5, done)
    }

    private func powerOn(attempts: Int, _ done: @escaping (Error?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
            guard isRestarting else { return done(nil) }
            do { try setPower(true); done(nil) } catch {
                if attempts > 1 { powerOn(attempts: attempts - 1, done) } else { done(error) }
            }
        }
    }

    /// Beim Beenden der App: kein Mac darf ohne Bluetooth zurückbleiben, weil der Neustart noch lief.
    func finishRestart() { if isRestarting { try? setPower(true) } }
}

extension NSObject {
    /// Liest eine nicht dokumentierte Eigenschaft ohne Argumente, wenn es sie gibt.
    private func reader<Function>(_ name: String, _ type: Function.Type) -> (Function, Selector)? {
        let selector = NSSelectorFromString(name)
        guard responds(to: selector), let implementation = method(for: selector) else { return nil }
        return (unsafeBitCast(implementation, to: type), selector)
    }

    func hiddenUInt8(_ name: String) -> UInt8? {
        typealias Function = @convention(c) (AnyObject, Selector) -> UInt8
        return reader(name, Function.self).map { $0.0(self, $0.1) }
    }

    func hiddenInt8(_ name: String) -> Int8? {
        typealias Function = @convention(c) (AnyObject, Selector) -> Int8
        return reader(name, Function.self).map { $0.0(self, $0.1) }
    }

    func hiddenUInt16(_ name: String) -> UInt16? {
        typealias Function = @convention(c) (AnyObject, Selector) -> UInt16
        return reader(name, Function.self).map { $0.0(self, $0.1) }
    }

    func hiddenBool(_ name: String) -> Bool? {
        typealias Function = @convention(c) (AnyObject, Selector) -> Bool
        return reader(name, Function.self).map { $0.0(self, $0.1) }
    }

    @discardableResult
    func hiddenCall(_ name: String) -> Bool {
        typealias Function = @convention(c) (AnyObject, Selector) -> Void
        guard let (function, selector) = reader(name, Function.self) else { return false }
        function(self, selector)
        return true
    }
}

// MARK: Angaben über die Gegenstelle

extension HCI {
    /// LMP-Merkmale des Geräts, niedrigstes Byte zuerst. Nur bei bestehender Verbindung.
    func remoteFeatures(_ handle: UInt16) -> [UInt8]? {
        // Aufbau laut Typkodierung: UInt8, UInt16, acht Bytes. Die Merkmale beginnen bei Byte 4.
        remote("BluetoothHCIReadRemoteSupportedFeatures:outReadRemoteSupportedFeaturesCompleteResults:", handle).map { Array($0[4 ..< 12].reversed()) }
    }

    struct RemoteVersion {
        var lmp: UInt8, manufacturer: UInt16, subversion: UInt16
        /// Nur Nullen heißt: macOS kennt die Angaben nicht.
        var known: RemoteVersion? { lmp == 0 && manufacturer == 0 && subversion == 0 ? nil : self }
    }

    /// Antwort eines Aufrufs ohne Auswertung und ohne Protokolleintrag, für den Verbindungstest
    struct RawAnswer {
        let code: Int32?
        /// nil: der Aufruf hat nichts in den Speicher geschrieben
        let bytes: [UInt8]?
        var isValue: Bool { code == 0 && bytes != nil }
        var text: String {
            guard let code else { return tr("Aufruf fehlt") }
            return code == 0 ? bytes.map { Hex.string($0) } ?? tr("Erfolg, aber kein Wert") : String(format: tr("Fehler 0x%08X"), UInt32(bitPattern: code))
        }
    }

    func rawByte(_ method: String, _ handle: UInt16) -> RawAnswer {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, Pointer8) -> Int32
        return raw(method, count: 1, as: Function.self) { $0($1, $2, handle, $3) }
    }

    func rawAFHMap(_ handle: UInt16) -> RawAnswer {
        typealias Function = @convention(c) (AnyObject, Selector, UInt16, Pointer8, Pointer8) -> Int32
        return raw("BluetoothHCIReadAFHChannelMap:outAFHMode:outAFHChannelMap:", count: 11, as: Function.self) { $0($1, $2, handle, $3, $3 + 1) }
    }

    private func raw<Function>(_ method: String, count: Int, as type: Function.Type,
                               _ run: (Function, AnyObject, Selector, Pointer8) -> Int32) -> RawAnswer {
        let selector = NSSelectorFromString(method)
        guard !Demo.isActive, let controller = IOBluetoothHostController.default(), controller.responds(to: selector),
              let implementation = controller.method(for: selector) else { return RawAnswer(code: nil, bytes: nil) }
        var code: Int32 = 0
        for start: UInt8 in [0xA5, 0x5A] {
            // Der Puffer ist absichtlich größer als das Ergebnis.
            var buffer = [UInt8](repeating: start, count: 32)
            code = buffer.withUnsafeMutableBufferPointer { run(unsafeBitCast(implementation, to: type), controller, selector, $0.baseAddress!) }
            guard code == 0 else { break }
            let bytes = Array(buffer.prefix(count))
            if bytes.contains(where: { $0 != start }) { return RawAnswer(code: code, bytes: bytes) }
        }
        return RawAnswer(code: code, bytes: nil)
    }

    func remoteVersion(_ handle: UInt16) -> RemoteVersion? {
        remote("BluetoothHCIReadRemoteVersionInformation:outReadRemoteVersionInformationCompleteResults:", handle).flatMap {
            // Aufbau laut Typkodierung: UInt16 Handle, UInt8, UInt16, UInt16
            RemoteVersion(lmp: $0[2], manufacturer: UInt16($0[4]) | UInt16($0[5]) << 8, subversion: UInt16($0[6]) | UInt16($0[7]) << 8).known
        }
    }
}

extension IOBluetoothDevice {
    var address: String { (addressString as String?) ?? "?" }
    var title: String { (nameOrAddress as String?) ?? address }
    /// Handle einer bestehenden Classic-Verbindung. Aktuelles macOS meldet oft 0 für alle Geräte:
    /// das ist ein Platzhalter, und Abfragen damit liefern nur Nullen.
    var activeHandle: UInt16? { isConnected() && ConnectionHandle.isValid(connectionHandle) ? connectionHandle : nil }

    /// Hersteller nach der Geräteauskunft (Device ID), falls die LMP-Version ihn nicht nennt
    var vendorName: String? {
        let known = SystemFeed.shared.profile?.devices.first { $0.address?.description == address }?.vendorID
        return AssignedNumbers.vendor(known, source: nil)
            ?? AssignedNumbers.vendor(hiddenUInt16("PnPVendorID").map { String($0, radix: 16) }, source: hiddenUInt16("PnPVendorIDSource"))
    }

    /// Zwischengespeicherte Versionsangaben von macOS
    var cachedVersion: HCI.RemoteVersion? {
        let selector = NSSelectorFromString("getRemoteVersionInfo:lmpVersion:lmpSubversion:")
        guard responds(to: selector), let implementation = method(for: selector) else { return nil }
        typealias Function = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt8>, UnsafeMutablePointer<UInt16>) -> Void
        var manufacturer: UInt16 = 0, version: UInt8 = 0, subversion: UInt16 = 0
        unsafeBitCast(implementation, to: Function.self)(self, selector, &manufacturer, &version, &subversion)
        return HCI.RemoteVersion(lmp: version, manufacturer: manufacturer, subversion: subversion).known
    }
}
