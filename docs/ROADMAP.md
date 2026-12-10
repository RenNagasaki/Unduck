# Roadmap – unduck

Messbefunde und Entscheidungen: [CLAUDE.md](../CLAUDE.md). Erledigtes wird hier abgehakt; das
Projekt-Portal berechnet Fortschritt und Status daraus.

## M0: Projektgerüst

- [x] Machbarkeit mit Prototypen belegt (Messen, Ausgleichen im echten Anruf)
- [x] Swift Package: DuckingCore, App-Ziel, Testziel
- [x] `.claude/verify.js` (Build + Tests, Parallelität ≤ 80 % der Kerne)
- [x] Steckbrief und Roadmap

## M1: Kern + Tests

- [x] GainPolicy: Rückfall auf 1 ohne Anruf, bei veraltetem oder instabilem Pilot; Deckel; Exponent
- [x] GainRamp: sofort runter, langsam rauf
- [x] DuckTracker: Pilot-Aussetzer starten das Stabilitätsfenster neu
- [x] Replay.render: Kanalzuordnung interleaved/nicht interleaved, Begrenzer, Stille ohne Quelle
- [x] ToneMeter: Pegel genau, Fremdfrequenz stört nicht
- [x] Selection und SessionPolicy (2-s-Abbauverzögerung, kurze Aussetzer bauen nicht ab)

## M2: Dienst / CoreAudio-Anbindung

- [x] Tap + Aggregate-Gerät je Ausgabegerät (Gerätestrom-Taps, Rückkopplungsschutz)
- [x] Pilot-Kindprozess je Gerät (19 kHz @ −80 dBFS, endet mit dem Elternprozess)
- [x] Anruf-Abfrage (avconferenced) und Sitzungssteuerung über SessionPolicy
- [x] Messmodus als Diagnose (Nachfolger von `proto/02-measure`)
- [x] `proto/` aufgelöst
- [x] Hörtest im echten FaceTime-Anruf (App, `unduck run`)
- [x] Klären: avconferenced gibt auch ohne erkennbaren Anruf Ton aus (Rauchtest 2026-11-26) – reicht `IsRunningOutput` als Anruf-Signal?

## M3: Menüleiste + Lokalisierung

- [x] Menüleisten-Symbol mit Zustand (bereit, Anruf ausgeglichen, Fehler)
- [x] Ein/Aus, aktuelle Ducking-Tiefe und Verstärkung je Gerät
- [x] Lokalisierung de + en mit Vollständigkeitstest
- [x] Start bei Anmeldung

## M4: Signieren, Notarisieren, Release

- [x] App-Bundle bauen, mit Developer ID signieren, notarisieren
- [x] CI auf GitLab + Spiegel auf GitHub
- [x] Erstes Release

## M5: Verallgemeinern

- [ ] Teams, Zoom, WhatsApp (ebenfalls VPIO-Ducking): Anruf-Erkennung je App
- [ ] Ohne Loopback, mit AirPods/Bluetooth und auf weiteren macOS-Versionen prüfen

## Backlog

- [ ] WhatsApp und Zoom als Anrufquelle messen und ergänzen (nach Teams)
