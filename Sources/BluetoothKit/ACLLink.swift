import Foundation

/// Zustand einer Verbindung, soweit ihn die Dekodierung späterer Pakete braucht.
/// Wörterbücher mit Bool-Schlüssel: true steht für die vom Rechner gesendete Richtung.
final class ACLLink {
    let address: DeviceAddress?

    // Ein Kanal hat auf jeder Seite eine eigene Nummer. Gesendete Pakete tragen die der Gegenstelle.
    var localChannels: [UInt16: L2CAPChannel] = [:]
    var remoteChannels: [UInt16: L2CAPChannel] = [:]
    var pendingChannels: [UInt16: PendingChannels] = [:]

    var assembly: [Bool: Reassembly] = [:]
    var sdpPartial: [Bool: [UInt8]] = [:]

    // Schlüssel: Der GATT-Server ist der Rechner
    var attributes: [Bool: [UInt16: BluetoothUUID]] = [:]
    var attributeRequests: [Bool: AttributeRequest] = [:]

    var codec: AudioCodec?

    init(address: DeviceAddress?) { self.address = address }

    func channel(_ cid: UInt16, sent: Bool) -> L2CAPChannel? {
        sent ? remoteChannels[cid] : localChannels[cid]
    }

    func open(_ channel: L2CAPChannel) {
        // Schutz vor beschädigten Aufzeichnungen, die nie einen Kanal schließen
        if localChannels.count >= 512 {
            localChannels.removeAll()
            remoteChannels.removeAll()
        }
        localChannels[channel.localCID] = channel
        remoteChannels[channel.remoteCID] = channel
    }

    func close(localCID: UInt16, remoteCID: UInt16) {
        localChannels[localCID] = nil
        remoteChannels[remoteCID] = nil
    }

    func remember(_ pending: PendingChannels, identifier: UInt8, sent: Bool) {
        pendingChannels[ACLLink.pendingKey(identifier, sent: sent)] = pending
    }

    func pending(identifier: UInt8, requestSent: Bool) -> PendingChannels? {
        pendingChannels[ACLLink.pendingKey(identifier, sent: requestSent)]
    }

    private static func pendingKey(_ identifier: UInt8, sent: Bool) -> UInt16 {
        UInt16(identifier) | (sent ? 0x100 : 0)
    }

    func setAttribute(_ handle: UInt16, _ uuid: BluetoothUUID, serverIsLocal: Bool) {
        attributes[serverIsLocal, default: [:]][handle] = uuid
    }

    func attributeText(_ handle: UInt16, serverIsLocal: Bool) -> String {
        let plain = FieldText.hex16(handle)
        guard let uuid = attributes[serverIsLocal]?[handle] else { return plain }
        return plain + " (" + (uuid.name ?? uuid.description) + ")"
    }
}

/// Teilstücke bis zur angekündigten Gesamtlänge
struct Reassembly {
    var expected: Int
    var buffer: [UInt8]
}

struct PendingChannels {
    let psm: UInt16
    let sourceCIDs: [UInt16]
}

struct AttributeRequest {
    let handle: UInt16?
    let type: BluetoothUUID?
}

final class L2CAPChannel {
    enum Role { case normal, avdtpMedia }
    enum Mode { case basic, enhanced, credit }

    let psm: UInt16
    let localCID: UInt16
    let remoteCID: UInt16
    let role: Role
    var mode: Mode
    // Prüfsumme entfällt nur, wenn beide Seiten darauf verzichten
    var disabledFCS: [Bool: Bool] = [:]
    var hasExtendedControl: Bool = false
    var assembly: [Bool: Reassembly] = [:]

    init(psm: UInt16, localCID: UInt16, remoteCID: UInt16, role: Role = .normal, mode: Mode = .basic) {
        self.psm = psm
        self.localCID = localCID
        self.remoteCID = remoteCID
        self.role = role
        self.mode = mode
    }
}
