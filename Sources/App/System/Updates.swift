import AppKit
import Sparkle

/// Updates über Sparkle. Die Versionsliste (appcast.xml) liegt beim neuesten GitHub-Release. Jedes Update ist
/// signiert, der öffentliche Schlüssel dazu steht in der Info.plist (SUPublicEDKey).
final class Updates: NSObject, NSMenuItemValidation {
    static let shared = Updates()

    /// Nur in der fertigen App mit Schlüssel, nicht im Demomodus.
    private let controller: SPUStandardUpdaterController? = {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !Demo.isActive, Bundle.main.bundleURL.pathExtension == "app", !key.isEmpty, !key.hasPrefix("@") else { return nil }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }()

    /// Beim Start der App aufrufen. Danach sucht Sparkle einmal täglich.
    func start() { _ = controller }

    @objc func check(_ sender: Any?) { controller?.checkForUpdates(sender) }

    @objc func toggleAutomatic(_ sender: Any?) {
        guard let updater = controller?.updater else { return }
        updater.automaticallyChecksForUpdates.toggle()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleAutomatic(_:)) {
            item.state = controller?.updater.automaticallyChecksForUpdates == true ? .on : .off
            return controller != nil
        }
        return controller?.updater.canCheckForUpdates ?? false
    }
}
