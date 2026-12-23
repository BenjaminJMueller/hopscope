# Hopscope

[English](README.en.md)

Native Mac-App, die zeigt, was über Bluetooth passiert: Verbindungen, Signalwerte, Audio-Codec, Bitrate, Diensteinträge und Pakete. Viele dieser Funktionen kennt man von Apples Bluetooth Explorer. Die App ist kein Produkt von Apple und nicht mit Apple verbunden.

**[Hopscope.dmg herunterladen](https://github.com/BenjaminJMueller/hopscope/releases/latest/download/Hopscope.dmg)** (macOS 14 oder neuer, Apple Silicon und Intel)

![Verbindungsqualität](docs/bilder/quality.png)

> **Stand:** erste Fassung. Die App baut auf macOS 26, die Tests des Kerns laufen durch, und alle Fenster sind mit Beispieldaten geprüft. Ein erster Test mit echten Geräten zeigt Codec, Bitrate, Wiederholungen und Signalstärke von AirPods. Andere Werte gibt macOS bisher nicht heraus, siehe [docs/pruefung.md](docs/pruefung.md).

## Was die App kann

| Bereich | Fenster |
| --- | --- |
| Geräte | Status, Verbindungen, Verbindungsabbrüche, Verbindungsqualität, Geräteinformation, Gerätesuche, Low-Energy-Geräte, Geräte in der Nähe |
| Diagramme | RSSI, Link Quality, Sendeleistung, Wiederholungen, Audio-Bitrate, AFH-Kanalkarten |
| Audio | Codec, Bitrate, Jitter-Puffer, Rauschabstand, Audio-Optionen |
| Controller | Controller dieses Macs, Controller-Optionen, Durchsatztest zwischen zwei Macs, WLAN-Status |
| Entwicklung | HCI Decoder, Ereignisprotokoll, Bluetooth-Dialoge von macOS |
| Pakete | Mitschnitte (.pklg, btsnoop) öffnen, filtern, entschlüsseln, Audio-Bitrate als Verlauf |

![Paketansicht](docs/bilder/packets.png)

## Grenzen

- **Pakete live mitschneiden** kann nur Apples PacketLogger aus den „Additional Tools for Xcode“. Die App öffnet dessen Dateien.
- **Was macOS nicht mehr zulässt**, ist im jeweiligen Fenster grau. Der Grund steht im Hinweis unter dem Mauszeiger. Dazu gehören Eingriffe in geschützte Systemdateien, das Zurücksetzen über USB und das Umschalten auf Bluetooth-Adapter.
- **RSSI Sweep** misst die verbundenen Geräte mehrfach. Einzelne Kanäle abzufragen, bräuchte einen Testmodus des Controllers.
- **Durchsatz** zeigt den gesendeten Ton. Die Rate anderer Daten nennt macOS nicht, sie steht nur in Mitschnitten.
- **Audio-Optionen** sind nur noch zu sehen. macOS wählt Codec und Bitrate heute selbst und beachtet diese früheren Einstellungen nicht mehr.
- **RSSI, Link Quality, Sendeleistung und AFH-Karte** brauchen eine Verbindungsnummer (Handle). Nennt macOS keine gültige, steht dort ein Strich. „Hilfe, Verbindungstest“ zeigt, was der eigene Mac hergibt.

Viele Werte kommen aus nicht dokumentierten Schnittstellen von macOS. Fehlt eine, zeigt die App einen Strich oder einen Hinweis. Ein Update von macOS kann das jederzeit ändern.

## Installieren

Voraussetzung ist macOS 14 oder neuer, Apple Silicon oder Intel.

1. [Hopscope.dmg](https://github.com/BenjaminJMueller/hopscope/releases/latest/download/Hopscope.dmg) laden, öffnen und die App auf „Applications“ ziehen.
2. App starten. macOS blockiert den ersten Start, weil die App nicht von Apple beglaubigt ist: Systemeinstellungen, Datenschutz & Sicherheit, „Dennoch öffnen“.
3. Zugriff auf Bluetooth erlauben.

Codec und Bitrate liest die App aus dem Systemprotokoll. Dafür braucht es ein Administratorkonto.

## Updates

Die App sucht einmal täglich nach einer neuen Version und installiert sie auf Wunsch. Im App-Menü lässt sich die Suche abschalten oder sofort starten. Alle Versionen stehen unter [Releases](https://github.com/BenjaminJMueller/hopscope/releases).

## Datenschutz

Nur für die Suche nach Updates verbindet sich die App mit GitHub. Messwerte und Gerätedaten sendet sie nicht. Sie speichert Messwerte nur, wenn Sie sie sichern. Mitschnitte können Verbindungsschlüssel, PINs und Eingaben enthalten. Prüfen Sie sie, bevor Sie sie weitergeben.

## Selbst bauen

Mit Xcode 26 auf einem Mac:

```bash
scripts/bauen.sh
```

App und DMG liegen danach in `dist/`. Die Tests startet `swift test`. Hinweise zum Aufbau stehen in [CLAUDE.md](CLAUDE.md), Änderungen in [CHANGELOG.md](CHANGELOG.md).

## Mit KI entwickelt

Programmiert hat die App Claude Code von Anthropic. Die Idee, Codec und Bitrate aus dem Protokoll von `bluetoothd` zu lesen, stammt aus [btphone-info](https://github.com/ezequielang34/btphone-info). Die Namen der Hersteller, Dienste und Protokolle stammen aus den Listen der [Bluetooth SIG](https://bitbucket.org/bluetooth-SIG/public).

## Rechtliches

Für Updates enthält die App Sparkle (MIT), siehe [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Eine Lizenz für Hopscope selbst ist noch nicht festgelegt. Bis dahin gilt das Urheberrecht ohne weitere Freigabe.

Dieses Projekt ist kein Produkt von Apple und nicht mit Apple verbunden. Es enthält weder Programmcode noch Grafiken von Apple. Bluetooth ist eine Marke der Bluetooth SIG, Mac und macOS sind Marken von Apple.
