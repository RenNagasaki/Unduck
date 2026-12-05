---
tagline: Verhindert, dass FaceTime-Anrufe auf deinem Mac deine Musik, Videos und Spiele leiser machen.
summary: Unduck ist eine kostenlose, quelloffene Menüleisten-App für macOS. Während eines FaceTime-Anrufs bringt sie den Ton deiner anderen Apps zurück auf die ursprüngliche Lautstärke.
---

## features

- **Ursprüngliche Lautstärke:** Musik, Videos und Spiele bleiben während eines FaceTime-Anrufs so laut wie vorher.
- **Nur während Anrufen:** Unduck legt los, wenn ein Anruf beginnt, und hört etwa zwei Sekunden nach dessen Ende wieder auf.
- **Live gemessen:** Die Absenkung schwankt von Anruf zu Anruf und sogar innerhalb eines Anrufs, deshalb misst Unduck sie laufend.
- **Jedes Ausgabegerät:** Jedes Gerät, auf dem eine andere App spielt, wird für sich ausgeglichen.
- **Schont deine Ohren:** Unduck spielt eine App nie lauter, als sie ursprünglich war, und fällt im Zweifel auf normal zurück.
- **Keine Systemeingriffe:** Kein Abschalten von SIP, keine Code-Injection und kein Audiotreiber.

## problem

Sobald ein FaceTime-Anruf beginnt, senkt macOS die Lautstärke aller anderen Apps auf deinem Mac ab. Musik, Videos und Spiele werden leise, ob du willst oder nicht.

## solution

Unduck greift den Ton deiner anderen Apps ab, schaltet ihn an der Quelle stumm und spielt ihn genau um den Betrag lauter wieder ab, um den macOS ihn abgesenkt hat. So kommt er in Originallautstärke bei dir an.

## how-it-works

1. **Anruf erkannt:** Unduck merkt, wenn FaceTime Ton abspielt, und richtet sich für jedes genutzte Ausgabegerät ein.
2. **Absenkung gemessen:** Ein kleiner Helfer spielt einen unhörbaren 19-kHz-Ton, und Unduck misst, wie stark macOS ihn absenkt.
3. **Lautstärke zurück:** Unduck hebt den abgegriffenen Ton genau um diesen Betrag an; FaceTime und das Gespräch selbst bleiben unberührt.

## install

1. Lade die neueste `unduck-<version>.zip` von der Download-Seite und entpacke sie.
2. Zieh `unduck.app` in deinen Programme-Ordner und starte sie; sie sitzt in der Menüleiste und hat kein Dock-Symbol.
3. Erlaube beim ersten Anruf die Systemaudioaufnahme, wenn macOS danach fragt.
4. Schalte im Menü „Bei Anmeldung starten“ ein, wenn Unduck automatisch starten soll.

## requirements

- Ein Mac mit Apple-Chip
- macOS 26 oder neuer
- Die Berechtigung für Systemaudioaufnahme (Systemeinstellungen, Datenschutz & Sicherheit)

## details

Unduck ist mit einer Developer ID signiert und von Apple notarisiert, deshalb öffnet es sich ohne Gatekeeper-Warnung. Das Menüleisten-Symbol zeigt, ob Unduck aus ist, auf einen Anruf wartet oder ausgleicht, und während eines Anrufs listet das Menü Absenkung und Verstärkung je Gerät.

Getestet ist es bisher unter macOS 27 mit Ausgabe über ein Loopback-Gerät. Eingebaute Lautsprecher, AirPods und andere Bluetooth-Geräte sowie andere macOS-Versionen sind noch nicht getestet.

## faq

### Funktioniert Unduck mit Teams, Zoom oder WhatsApp?

Noch nicht. Unduck erkennt bisher nur FaceTime-Anrufe; andere Apps, die genauso absenken, sind geplant.

### Kann Unduck meinen Ton lauter machen als vorher?

Nein. Die Ausgabe ist so begrenzt, dass sie nie über dem ursprünglichen Pegel der Quelle liegt, und die Lautstärke steigt allmählich, während sie sofort sinken kann.

### Wie deinstalliere ich Unduck?

Schalte „Bei Anmeldung starten“ aus, falls du es eingeschaltet hast, beende Unduck über sein Menü und lösche die App.
