# CLAUDE.md: Hinweise für Claude und alle, die hier weiterarbeiten

## Worum es geht

Native Mac-App, die zeigt, was über Bluetooth passiert: Verbindungen, Signalwerte, Audio und Pakete. Überblick: `README.md`.

Name, Kennung und Repository der App stehen nur in `packaging/app.env`, dazu im Text der beiden README-Dateien.

## Sprache und Zusammenarbeit

- Der Auftraggeber schreibt Deutsch und ist kein Entwickler. Antworten, Dokumente, Kommentare, Commits und Pull Requests auf Deutsch, kurz, Ergebnis zuerst.
- Texte ohne Mittelpunkte, Gedankenstriche, Emojis und Werbeton. Der Name des Auftraggebers steht nirgends: nicht in Texten, App, Commits oder Releases.
- Nie direkt auf `main` pushen. Arbeitszweig `claude/...`, Pull Request gegen `main` mit dem Inhaber des Repositorys als Zuständigem und Prüfer. Zusammengeführt und veröffentlicht wird erst nach seiner Freigabe.
- Sichtbare Änderungen in `CHANGELOG.md`. `README.md` und `README.en.md` gleich halten.
- Änderungen bündeln, wenige Pushes: jeder Push baut auf einem macOS-Runner.

## Harte Regeln

1. Das Repository ist öffentlich. Nichts aus fremden Programmen hineinlegen: kein Code, keine Symbole, Bilder, Texte oder nib-Dateien. Texte eigenständig formulieren.
2. Keine Passwörter, Schlüssel, echten Bluetooth-Adressen, Seriennummern oder Gerätenamen in Code, Tests, Bildern und Texten. Beispieladressen: `aa-bb-cc-...`.
3. Fremder Code nur mit geklärter Lizenz und Eintrag in `THIRD_PARTY_NOTICES.md`.
4. Die App sendet nichts ins Internet. Einzige Ausnahme: die Suche nach Updates bei GitHub (Sparkle), abschaltbar im App-Menü.
5. Alles, was am System etwas ändert, braucht vorher eine Rückfrage (`confirm`). Was macOS nicht mehr zulässt, bleibt sichtbar, ist grau und nennt den Grund (`disable`).
6. Keine erfundenen Messwerte: fehlt ein Wert, steht dort „-“ oder ein Hinweis. Beispieldaten nur im Demomodus.

## Aufbau

- `Sources/BluetoothKit`: reine Logik ohne Oberfläche und ohne Bluetooth, mit Tests. Mitschnitte lesen (`PacketLog`), entschlüsseln (`HCIDecoder`, L2CAP, ATT, SDP, AVDTP ...), Namen und Nummern (`AssignedNumbers`, `HCINames`), Protokollzeilen von bluetoothd (`LinkQualityLog`).
- `Sources/App/System`: `HCI` (undokumentierte Methoden von IOBluetooth), `Monitor` (Messung im Takt, Verläufe), `SystemFeed` (`log stream` und `system_profiler`), `Demo`, `Screenshots`.
- `Sources/App/UI`: Bausteine mit festen Rahmen, Ursprung unten links.
- `Sources/App/Windows`: ein Typ je Fenster, angemeldet in `Windows.swift`, Menü in `AppDelegate.swift`.
- Texte: Deutsch im Code mit `tr("...")`, Englisch in `Localization/en.json`. `scripts/pruefe_texte.py` prüft beides.

## Fallen

- Undokumentierte Methoden: Signatur und Strukturaufbau immer mit der Typkodierung vergleichen (die App mit `--schnittstellen` starten), auch die Vorzeichen. Ereignisstrukturen beginnen mal mit einem Statusbyte, mal nicht.
- HCI-Aufrufe blockieren. Im Takt der Messung nur mit `polling: true`.
- `HCIDecoder` hat einen Zustand: Pakete einmal und in der Reihenfolge der Aufnahme übergeben.

## Release und Updates

- Version in `VERSION` erhöhen, `CHANGELOG.md` ergänzen, nach Freigabe zusammenführen, dann den Workflow auf `main` mit `release: true` starten (oder das Tag `v<Version>` pushen). Er legt das Release mit `Hopscope.dmg` und `appcast.xml` an.
- README und Updater benutzen `releases/latest/download/...`. Beides geht nur, solange das Repository öffentlich ist.
- Der private Schlüssel für Updates liegt nur im GitHub-Secret `SPARKLE_PRIVATE_KEY`. Nie ausgeben, nie in Dateien schreiben. Den öffentlichen leitet die CI daraus ab. Wird das Secret ersetzt, nehmen installierte Apps keine Updates mehr an.
- Sparkle vergleicht die Baunummer. Sie kommt aus der laufenden Nummer des Workflows.

## Bauen und prüfen

- `swift test`, `scripts/bauen.sh` (beides nur auf macOS). Ohne Mac: pushen, die CI baut App und DMG.
- Nach Änderungen an der Oberfläche die Bilder aus dem Artefakt „Bildschirmfotos“ ansehen (Deutsch und Englisch).
- Offen: Prüfung mit echten Geräten, `docs/pruefung.md`.
