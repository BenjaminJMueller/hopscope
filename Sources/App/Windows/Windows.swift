import AppKit
import BluetoothKit

/// Alle Fenster der App. Jedes gibt es einmal, Geräteinfos und Inspektoren je Gerät.
enum Windows {
    enum Kind: String, CaseIterable {
        case dashboard, status, connectionList, hidMonitor, quality, discovery, lowEnergy, nearby
        case afhComposite, afhMultiple, throughput, wifi, linkCharacteristics, rssiSweep, throughputTest, deviceCache
        case hostController, modifySoftware, controllerOptions, audioOptions, audioGraphs, hciDecoder, controllerSelector
        case eventLog, packets, connectionTest
    }

    private static var open: [String: ExplorerWindow] = [:]

    private static func make(_ kind: Kind) -> ExplorerWindow {
        switch kind {
        case .dashboard: return DashboardWindow()
        case .status: return StatusWindow()
        case .connectionList: return ConnectionListWindow()
        case .hidMonitor: return HIDMonitorWindow()
        case .quality: return ConnectionQualityWindow()
        case .discovery: return DiscoveryWindow()
        case .lowEnergy: return LowEnergyWindow()
        case .nearby: return NearbyWindow()
        case .afhComposite: return AFHCompositeWindow()
        case .afhMultiple: return AFHMultipleWindow()
        case .throughput: return ThroughputGraphWindow()
        case .wifi: return WiFiWindow()
        case .linkCharacteristics: return LinkCharacteristicsWindow()
        case .rssiSweep: return RSSISweepWindow()
        case .throughputTest: return ThroughputTestWindow()
        case .deviceCache: return DeviceCacheWindow()
        case .hostController: return HostControllerWindow()
        case .modifySoftware: return ModifySoftwareWindow()
        case .controllerOptions: return ControllerOptionsWindow()
        case .audioOptions: return AudioOptionsWindow()
        case .audioGraphs: return AudioGraphWindow()
        case .hciDecoder: return HCIDecoderWindow()
        case .controllerSelector: return ControllerSelectorWindow()
        case .eventLog: return EventLogWindow()
        case .packets: return PacketWindow()
        case .connectionTest: return ConnectionTestWindow()
        }
    }

    @discardableResult
    static func open(_ kind: Kind) -> ExplorerWindow { show(kind.rawValue) { make(kind) } }

    static func existing(_ kind: Kind) -> ExplorerWindow? { open[kind.rawValue] }

    private static func show(_ key: String, _ make: () -> ExplorerWindow) -> ExplorerWindow {
        let window = open[key] ?? make()
        open[key] = window
        window.open()
        return window
    }

    static func openDeviceInformation(_ address: String) {
        _ = show("info " + address) { DeviceInformationWindow(address: address) }
    }

    /// Ein kleines Fenster je verbundenem Gerät, versetzt angeordnet
    static func openInspectors() {
        let links = Demo.isActive ? Demo.devices(at: Date()).map { ($0.address, $0.name) } : Monitor.connectedDevices().map { ($0.address, $0.title) }
        guard !links.isEmpty else {
            let alert = NSAlert()
            alert.messageText = Notes.noDevice
            alert.informativeText = tr("Für jedes verbundene Gerät öffnet sich hier ein eigenes Fenster.")
            alert.runModal()
            return
        }
        for (index, link) in links.enumerated() {
            let isNew = open["inspector " + link.0] == nil
            let window = show("inspector " + link.0) { DeviceInspectorWindow(address: link.0, name: link.1) }.window
            if isNew, index > 0, let window { window.setFrameOrigin(NSPoint(x: window.frame.minX + CGFloat(index) * 24, y: window.frame.minY - CGFloat(index) * 24)) }
        }
    }

    static func inspectors() -> [ExplorerWindow] { open.filter { $0.key.hasPrefix("inspector ") }.map(\.value) }
    static func information() -> ExplorerWindow? { open.first { $0.key.hasPrefix("info ") }?.value }
}
