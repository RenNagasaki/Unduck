# unduck

macOS-App (Menüleiste), die das Audio-Ducking von FaceTime ausgleicht: Während eines Anrufs senkt
Apples Voice-Processing-I/O (VPIO) den Ton aller anderen Apps ab. unduck greift diesen Ton per
Core Audio Process Tap ab, schaltet ihn an der Quelle stumm und gibt ihn so verstärkt wieder aus, dass
er nach dem Ducking wieder in Originallautstärke ankommt. Ohne SIP-Eingriff, ohne Code-Injection.
Open Source (AGPL-3.0), GitLab mit Spiegel auf GitHub; Vertrieb signiert + notarisiert (Developer ID).

## Stand (2026-11-29)
- Machbarkeit zuerst mit Prototypen belegt (`proto/`, seit 2026-11-26 aufgelöst; Quellen im ersten Commit).
- Gerüst steht: `node .claude/verify.js` (swift build + test, ≤ 80 % der Kerne), `docs/project.yml`,
  `docs/ROADMAP.md`. DuckingCore gebaut und getestet (Swift Testing, 60 Tests). Im vollen Lauf baut
  verify auch das App-Bundle (`VERIFY_LEVEL=quick` lässt es aus).
- **Hörtest bestanden (2026-11-26)**, `unduck run` und Menüleisten-App im echten FaceTime-Anruf: −17 dB
  Ducking mit +17 dB ausgeglichen, Wechsel 17 → 8 → 17 dB mitgeführt, nie begrenzt; beim Auflegen
  Verstärkung sofort 0 dB, Taps nach ~2 s abgebaut; Ein/Aus im Menü wirkt. `unduck measure` liest
  dieselben Pegel wie der frühere Prototyp.
- Start bei Anmeldung (Menüpunkt) und minimales App-Bundle gebaut (2026-11-26).
- Developer-ID-Signatur + Notarisierung laufen (2026-11-26): `spctl` nimmt die App an, Taps arbeiten unter
  Hardened Runtime ohne Entitlement, Freigabe übersteht Neubauten; Handtest (Anruf, Login-Start) bestanden.
- CI + GitHub-Spiegel laufen (2026-11-26), seit 2026-12-17 als voller Spiegel mit Historie (`mirror-to-github`)
  auf main und Tags. `README.md` (nur Englisch, Entscheidung 2026-11-27) beschreibt das Projekt auf GitHub; bei
  neuen Funktionen, Grenzen oder Bauschritten mitpflegen.
- **Release 0.1.0 veröffentlicht (2026-11-29)**, Tag `v0.1.0` auf 78ad24a. Download = `dist/unduck-<version>.zip` + `.sha256` als GitHub-Release
  am Spiegel, von Hand hochgeladen (CI legt keine Releases an, `gh` lokal nicht installiert). Zip unter Quarantäne von
  Gatekeeper angenommen. Nur arm64 (README › Requirements). Nächstes Release: Version in `Support/Info.plist` anheben, signiert + notarisiert bauen, Tag setzen, Release von Hand anlegen.

## Aufbau
- `Sources/DuckingCore/` (testbar, ohne CoreAudio-Aufrufe): `Gain.swift` (DuckTracker, CallFlag,
  GainPolicy, GainRamp), `Signal.swift` (ToneMeter, ChannelView, Replay.render), `Session.swift`
  (AudioClient, Selection, SessionPolicy), `Controller.swift` (SessionController: welche Geräte wann
  ausgeglichen werden; `Compensating` ist die Naht zur CoreAudio-Seite), `L10n.swift` + `Resources/<de|en>.lproj`
  (alle sichtbaren Texte, Vollständigkeitstest; MenuPresentation leitet Symbol/Zeilen aus dem Zustand ab).
- `Sources/unduck/` (eine Binärdatei, vier Modi in `main.swift`): ohne Argument Menüleisten-App
  (`MenuBarApp.swift`), `run` Ausgleich ohne Menüleiste mit Zustand im Terminal (für Hörtests),
  `measure` Diagnose (Testton + Gerätestrom-Tap, CSV-Ausgabe; ohne Stereo-Mixdown-Vergleich),
  `--pilot <deviceUID>` Kindprozess. `Engine.swift`: Anruf-Abfrage alle 20 ms auf eigener Queue setzt
  CallFlag direkt (Rückfall auf 1 darf nie vom blockierenden Geräteaufbau verzögert werden);
  Sitzungsschleife alle 100 ms ruft `SessionController.tick`. `DeviceCompensator.swift`: Pilot-Kind,
  Pilot-Tap, stummschaltender Musik-Tap und Wiedergabe je Gerät. `TapAggregate.swift`: Tap + privates
  Aggregate; bei falschem Pufferlayout Stille + `isLayoutBroken`, der Controller baut dann ab (statt `exit`).
- Ein fehlgeschlagenes Gerät wird bis zum nächsten Anruf nicht erneut versucht (keine Tap-Schleife).
- Start bei Anmeldung: `DuckingCore/LoginItem.swift` (LoginItemController: Menüzustand aus dem
  Registrierungsstatus, Fehlertext; `LoginItemService` ist die Naht), `unduck/LoginItem.swift` (Adapter
  auf `SMAppService.mainApp`). Status wird alle 2 s neu gelesen, weil die Freigabe in den Systemeinstellungen passiert.
- App-Bundle: `tools/make-app.sh` → `dist/unduck.app` (git-ignoriert). Info.plist = `Support/Info.plist`
  (einzige Quelle für Bundle-ID, Version, Audio-Begründung; auch in die Binärdatei eingebettet) plus
  die nur fürs Bundle nötigen Schlüssel (`CFBundleExecutable`, `LSUIElement`, …). Das Ressourcen-Bundle
  liegt in `Contents/Resources` (`Bundle.module` sucht dort zuerst), daneben `Support/<de|en>.lproj/InfoPlist.strings`
  (Audio-Begründung; Grundtext in Info.plist = en, Test hält beide gleich).
- Signieren: Standard ad hoc. `UNDUCK_SIGN_IDENTITY="Developer ID Application"` → Hardened Runtime,
  Zeitstempel, `Support/unduck.entitlements` (leer, Taps brauchen nichts); zusätzlich
  `UNDUCK_NOTARY_PROFILE=<notarytool-Profil>` → notarisieren, stapeln, `spctl`, dann Release-Zip
  `unduck-<version>.zip` (ditto, Version aus Info.plist) + `.sha256` neben der App. Identität und Profil nur im
  Schlüsselbund, nie im Repo (Profilname steht im lokalen Folge-Prompt vom 2026-11-26 unter `.claude/prompts/done/`). verify baut nach `.build/verify-app` (`UNDUCK_APP_DIR`), damit ein signiertes
  `dist/unduck.app` erhalten bleibt.
- CI (`.gitlab-ci.yml`): nur `gitleaks` (Historie des Pipeline-Commits), `privacy-gate` und `mirror-to-github`
  (beide Vorlagen aus private/claude, rules/github-mirror.md dort). **Kein Build/Test in CI**: alle Runner sind Linux, unduck braucht das macOS-SDK; geprüft wird lokal
  mit verify (Entscheidung 2026-11-26, verworfen: Mac als Shell-Runner, GitHub Actions am Spiegel). **Signieren und
  Notarisieren nur lokal**, in der CI liegen keine Schlüssel (Entscheidung 2026-11-26).
- Spiegel = volle Historie von main und Tags (Umstellung vom Snapshot 2026-12-17, roadmap S17 in private/claude):
  main nur fast-forward, Tags ohne force; alles Getrackte inkl. CLAUDE.md wird veröffentlicht. Das Datenschutz-Gate
  prüft die Historie von main und allen Tags. `GITHUB_USER`/`GITHUB_PAT` sind Gruppenvariablen von `private`.
  GitHub-Tag `v0.1.0` zeigt weiter auf den alten Snapshot-Commit (nie verschoben).
  Die Bundle-ID in Info.plist ist im Datenschutz-Gate per `allow-file` nur in dieser Datei erlaubt (Denylist in private/claude).

## Messbefunde (Referenzumgebung: macOS 27.2, Ausgabe über ein Loopback-Gerät)
Alle Werte per Goertzel auf einen Testton, Taps auf Gerätestrom.
- **`AudioDeviceDuck` (private CoreAudio-SPI) hilft nicht**: Signatur
  `OSStatus AudioDeviceDuck(AudioDeviceID, Float32 level, const AudioTimeStamp*, Float32 ramp)`
  (aus Chromium `media/audio/apple/audio_low_latency_input.cc`). Aus einem fremden Prozess mit 1.0
  aufgerufen: Rückgabe 0, aber keine Wirkung. Sie hebt nur das Ducking des eigenen VPIO auf.
- **Ducking ist eine reine Gainstufe je Client-Prozess**, kein Kompressor: innerhalb einer Phase
  aufs Zehntel-dB konstant. Tiefe schwankt je Anruf/Phase: 8, 16, 17,5, 26,5, 28, 34, 38 dB gesehen.
  Mit „Advanced Ducking“ (VPIO, macOS 14+) greift es nur, solange jemand spricht oder Hintergrund-
  geräusch hat. Anrufbeginn: Rampe ~300 ms; Auflegen: 0,2 s Stille (I/O-Neustart), dann **sofort**
  volle Lautstärke.
- **Kein Clipping am Client-Ausgang**: +24 dBFS gesendet kommt bei −16 dB Ducking als +8 dBFS an,
  linear. Deshalb ist Verstärkung über 0 dBFS hinaus überhaupt möglich.
- **Ein Tap MIT Stummschaltung (`muteBehavior = .muted`) liefert die Quellen ungeduckt**, nur die
  eigene Wiedergabe wird geduckt → Verstärkung **1/g** (nicht 1/g²; 1/g² war hörbar 8 dB zu laut).
  Ein Tap ohne Stummschaltung sieht den Ton nach dem Ducking.
- **Stereo-Mixdown-Taps (`stereoMixdownOfProcesses`) lesen konstant 9 dB zu leise**; Gerätestrom-Taps
  (`processes:deviceUID:stream:`) messen exakt. Für Messungen nur Gerätestrom-Taps.
- arkaudiod (Loopback-Monitor) wird nicht zusätzlich geduckt; darum ausgeschlossen.
- FaceTime-Ton kommt aus `avconferenced` (Bundle `com.apple.avconferenced`), nicht aus FaceTime selbst.
  `kAudioProcessPropertyIsRunningOutput` von avconferenced ist ein zuverlässiges „Anruf läuft“.

## Bauform (Entscheidungen)
- **Aktiv nur im Anruf**: avconferenced alle 20 ms abfragen; Taps erst anlegen, wenn es Ton ausgibt,
  nach 2 s ohne Anrufton wieder abbauen (SessionPolicy). Außerhalb von Anrufen unbeteiligt.
- **Alle Ausgabegeräte**, auf denen nicht ausgeschlossene Apps spielen (`kAudioProcessPropertyDevices`),
  je Gerät ein eigener Tap + eigener Pilot.
- **Pilot**: Kindprozess (gleiche Binärdatei, `--pilot <deviceUID>`) spielt 19 kHz @ −80 dBFS; ein
  Gerätestrom-Tap auf diesen Prozess misst alle 10 ms das aktuelle g. Kind beendet sich, wenn der
  Elternprozess weg ist (getppid-Wechsel).
- **Ausschluss im Musik-Tap** per `bundleIDs` (macOS 26+): FaceTime, avconferenced,
  TelephonyUtilities, arkaudiod, eigene Bundle-ID (sonst Rückkopplung!) + eigene Prozessobjekte.
- **Schutz**: Verstärkung fällt sofort, steigt mit 40 dB/s; auf 1 zurück, wenn kein Anruf, Pilot fehlt
  (> 40 ms) oder noch nicht 300 ms stabil; Begrenzer auf 1/g (= 0 dBFS nach Ducking); max. 80 dB.
- **Rückkopplungsschutz**: Das Aggregate-Gerät liefert die Eingangsströme des Ausgabegeräts VOR dem Tap
  (Loopback-Geräte haben Eingänge). Tap-Puffer = Index `inputStreamCount`; bei abweichender
  Pufferzahl sofort abbrechen.

## Stolpersteine
- Process Taps brauchen `NSAudioCaptureUsageDescription` (per `-sectcreate __TEXT __info_plist`
  eingebettet) und die Berechtigung „Systemaudio-Aufnahme“; ad-hoc signierte Builds fragen nach
  jedem Neubau neu. Mit Developer ID hängt die Freigabe an Bundle-ID + Team und bleibt.
- Bundle-ID nicht mehr ändern: Systemaudio-Freigabe und Login-Eintrag hängen daran.
- Messmodus aus dem Bundle testen (Freigabe gilt dann für die App, nicht fürs Terminal):
  `open -n /Applications/unduck.app --stdout <datei> --args measure --db -40`.
- In Mehrdatei-Builds darf Top-Level-Code nur in `main.swift` stehen.
- `SMAppService.mainApp.register()` meldet auch aus einer nackten Binärdatei Erfolg; was macOS dann bei der
  Anmeldung startet, ist unbestimmt. Darum ist der Menüpunkt außerhalb eines `.app` gesperrt
  (`Bundle.main.bundleURL.pathExtension == "app"`).
- `connect(_:to:format:)` von AVAudioEngine ist in macOS 27 deprecated (Warnung, funktioniert).
- avconferenced meldet `IsRunningOutput` nur während eines Anrufs. Der Fund aus dem Rauchtest (2026-11-26)
  war ein echter, laufender Anruf; das Log von avconferenced zeigt dann eine aktive Konferenz. Kein
  weiteres Signal nötig.
- Beim Auflegen fällt aller Ton kurz aus (vermutlich der I/O-Neustart von VPIO, ~0,2 s); tritt auch ohne
  unduck auf (macOS, vom Nutzer bestätigt 2026-11-29). unduck kann daran nichts ändern.
- Pufferlayout-Prüfung erwartet bei nicht-interleaved Tap-Format `tapBuffer + Kanalzahl` Puffer (Prototyp:
  `+1`, dort lief nur interleaved); bislang nur interleaved gesehen.
- Bislang nur in der Referenzumgebung belegt: ohne Loopback, mit AirPods/Bluetooth und auf anderen
  macOS-Versionen ungetestet. Teams/Zoom/WhatsApp nutzen ebenfalls VPIO-Ducking → später verallgemeinern.
