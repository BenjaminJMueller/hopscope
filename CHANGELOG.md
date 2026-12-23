# Änderungen

## 0.1.1

- Neues App-Icon: ein Frosch mit Messkurven in den Augen
- Die App erkennt, wenn macOS Abfragen an den Controller annimmt, aber keinen Wert liefert, und nennt den Grund bei AFH-Karte, RSSI, Link Quality und Sendeleistung
- Befehle an den Controller, die macOS nicht mehr beantwortet, sendet die App nicht mehr und meldet das, statt Erfolg anzuzeigen
- Leere Antworten erscheinen auch beim Controller dieses Macs nicht mehr als Werte

## 0.1.0

- Fenster für Geräte, Diagramme, Audio und Controller, mit Menüs und Tastenkürzeln
- Paketansicht für Mitschnitte (.pklg, btsnoop) mit Bitratenverlauf
- Oberfläche auf Deutsch und Englisch
- Nach dem ersten Test mit echten Geräten: Platzhalter von macOS (Handle 0, Hersteller „Ericsson“, Nulllinien) erscheinen als Strich, der gesendete Ton zählt ab Messbeginn, lange Gerätenamen brechen in der Legende um
- Automatische Updates
- Neuer Verbindungstest im Menü „Hilfe“
- Audio-Optionen sind grau, weil macOS sie nicht mehr beachtet
