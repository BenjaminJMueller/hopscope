import AppKit

if CommandLine.arguments.contains("--schnittstellen") {
    print(InterfaceProbe.report())
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
