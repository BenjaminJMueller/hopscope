# Hopscope

[Deutsch](README.md)

Native Mac app that shows what happens over Bluetooth: connections, signal values, audio codec, bitrate, service records and packets. Many of these functions are known from Apple's Bluetooth Explorer. The app is not an Apple product and not affiliated with Apple.

**[Download Hopscope.dmg](https://github.com/BenjaminJMueller/hopscope/releases/latest/download/Hopscope.dmg)** (macOS 14 or later, Apple silicon and Intel)

![Connection quality](docs/bilder/quality-en.png)

> **Status:** first version. The app builds on macOS 26, the core tests pass, and all windows were checked with sample data. A first test with real devices shows codec, bitrate, retransmissions and signal strength of AirPods. macOS does not provide other values so far, see [docs/pruefung.md](docs/pruefung.md) (German).

## What the app can do

| Area | Windows |
| --- | --- |
| Devices | Status, Connection List, Connection Monitor, Connection Quality Monitor, Device Information, Device Discovery, Low Energy Devices, Near By Devices |
| Graphs | RSSI, link quality, transmit power, retransmissions, audio bitrate, AFH channel maps |
| Audio | Codec, bitrate, jitter buffer, signal-to-noise ratio, audio options |
| Controller | Local controller, controller options, throughput test between two Macs, Wi-Fi status |
| Development | HCI decoder, event log, Bluetooth panels of macOS |
| Packets | Open, filter and decode captures (.pklg, btsnoop), audio bitrate over time |

![Packet view](docs/bilder/packets-en.png)

## Limits

- **Live packet capture** is only possible with Apple's PacketLogger from the "Additional Tools for Xcode". The app opens its files.
- **What macOS no longer allows** is dimmed in the window concerned. Hold the pointer over an entry to see why. This includes changes to protected system files, resetting over USB and switching to Bluetooth adapters.
- **RSSI Sweep** measures the connected devices several times. Measuring single channels would need a test mode of the controller.
- **Throughput** shows the audio sent. macOS does not report the rate of other data, it is only visible in captures.
- **Audio Options** are display only. macOS now picks codec and bit rate itself and no longer honors these older settings.
- **RSSI, Link Quality, transmit power and AFH map** are no longer provided to apps by macOS, checked with macOS 26.2. A dash is shown instead. "Help, Connection Test" shows what your Mac provides.

Many values come from undocumented macOS interfaces. If one is missing, the app shows a dash or a note. A macOS update can change this at any time.

## Installing

You need macOS 14 or later, Apple silicon or Intel.

1. Download [Hopscope.dmg](https://github.com/BenjaminJMueller/hopscope/releases/latest/download/Hopscope.dmg), open it and drag the app to "Applications".
2. Start the app. macOS blocks the first start because the app is not notarized by Apple: System Settings, Privacy & Security, "Open Anyway".
3. Allow access to Bluetooth.

The app reads codec and bitrate from the system log. This requires an administrator account.

## Updates

The app looks for a new version once a day and installs it if you agree. In the app menu you can turn this off or check right away. All versions are listed under [Releases](https://github.com/BenjaminJMueller/hopscope/releases).

## Privacy

The app connects to GitHub only to look for updates. It does not send readings or device data. It stores readings only when you save them. Captures can contain link keys, PINs and keystrokes. Check them before you share them.

## Building it yourself

With Xcode 26 on a Mac:

```bash
scripts/bauen.sh
```

App and DMG are then in `dist/`. `swift test` runs the tests. Notes on the structure are in [CLAUDE.md](CLAUDE.md), changes in [CHANGELOG.md](CHANGELOG.md) (both German).

## Built with AI

The app was programmed by Claude Code from Anthropic. The idea of reading codec and bitrate from the `bluetoothd` log comes from [btphone-info](https://github.com/ezequielang34/btphone-info). The names of manufacturers, services and protocols come from the lists of the [Bluetooth SIG](https://bitbucket.org/bluetooth-SIG/public).

## Legal

For updates the app contains Sparkle (MIT), see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). No license has been chosen for Hopscope itself yet. Until then, all rights are reserved.

This project is not an Apple product and not affiliated with Apple. It contains neither code nor graphics from Apple. Bluetooth is a trademark of the Bluetooth SIG, Mac and macOS are trademarks of Apple.
