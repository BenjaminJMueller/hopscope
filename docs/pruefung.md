# Prüfung mit echten Geräten

Die CI prüft den Kern und die Darstellung mit Beispieldaten. Offen ist, welche Werte macOS auf einem echten Mac herausgibt. Bitte Kopfhörer und eine Maus oder Tastatur verbinden, Musik abspielen und Folgendes ansehen:

| Fenster | Erwartung | Ergebnis |
| --- | --- | --- |
| Status | Alle verbundenen Geräte stehen in der Tabelle, rRSSI hat Werte | Geräte vollständig, rRSSI nur bei AirPods (22.12.2026) |
| Status | Codec und Bitrate erscheinen, während Musik läuft | ok: AAC-ELD, 256 kb/s (22.12.2026) |
| Verbindungsqualität | Raw RSSI ändert sich, wenn das Gerät weiter weg ist | offen |
| Verbindungsqualität | Link Quality und Tx Pwr haben Werte | nein: macOS 26.2 meldet Erfolg, auch für erfundene Verbindungen, aber keinen Wert (23.12.2026) |
| AFH-Monitor | Grüne und rote Kanäle statt „keine AFH-Karte“ | nein: gleiche Ursache. Auch das Protokoll von bluetoothd nennt keine Kanalkarte (23.12.2026) |
| Audio-Diagramme | Bitrate und Wiederholungen laufen mit | ok (22.12.2026) |
| Geräteinformation | Hersteller, Version, Merkmale und Dienste sind gefüllt | Hersteller war falsch („Ericsson“), behoben, Nachtest offen |
| Low-Energy-Geräte | Suche findet Geräte, Verbinden zeigt Dienste | offen |
| Pakete | Eine .pklg-Datei aus PacketLogger öffnet sich | offen |

Fehlen Werte, hilft das Ereignisprotokoll (Dienstprogramme, Event Log). Dort steht, welcher Aufruf mit welchem Fehler gescheitert ist. Vor dem Weitergeben Gerätenamen und Adressen entfernen.
