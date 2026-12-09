<p align="center"><img src="site/images/icon.png" width="96" height="96" alt=""></p>
<h1 align="center">unduck</h1>

A macOS menu bar app that undoes FaceTime's audio ducking.

During a FaceTime call, Apple's voice processing lowers the volume of every other app: music, videos,
games. unduck captures that audio with a Core Audio process tap, mutes it at the source and plays it
back amplified by exactly the amount it is ducked, so it reaches your ears at its original level.
No SIP changes, no code injection, no audio driver.

## How it works

- **Only active during calls.** unduck watches whether FaceTime's audio process is playing. When a call
  starts it sets up its taps; about two seconds after the call ends it removes them again. Outside of
  calls it does nothing.
- **Measures the ducking live.** For each output device a small helper process plays an inaudible
  pilot tone (19 kHz at −80 dBFS). unduck measures how much that tone is lowered and applies the
  inverse gain to the captured audio. Ducking depth varies between calls and even within a call
  (anything from 8 to almost 40 dB has been observed), so it is tracked continuously.
- **Every output device** on which a non-excluded app is playing gets its own tap and pilot.
- **Safety first.** Gain drops instantly and rises at most 40 dB/s. It falls back to unity when the call
  ends, when the pilot tone is missing or while the measurement is not yet stable. Output is limited so
  it never exceeds the level the source originally had.
- FaceTime itself, the call audio and unduck's own output are excluded from the taps.

## Requirements

- macOS 26 or later on a Mac with Apple silicon.
- The **System Audio Recording** permission (System Settings › Privacy & Security). macOS asks for it the
  first time a call starts while unduck is running.

## Install

1. Download `unduck-<version>.zip` from the [Releases](https://github.com/RenNagasaki/unduck/releases)
   page. Optionally check it against the `.sha256` file next to it: `shasum -a 256 -c unduck-<version>.zip.sha256`.
2. Unzip it and move `unduck.app` to `/Applications`.
3. Start it. The app is signed with a Developer ID and notarized by Apple, so it opens without a Gatekeeper
   warning. It has no Dock icon; look for it in the menu bar.
4. During the first call, allow **System Audio Recording** when macOS asks. Turn on *Launch at login* in
   the menu if you want unduck to start automatically.

To uninstall, quit unduck from its menu, turn off *Launch at login* first if you enabled it, and delete
the app.

## Usage

Start `unduck.app`. The menu bar icon shows the current state (off, waiting for a call, compensating);
during a call the menu lists the ducking and gain per device. The menu also turns compensation on or
off and enables *Launch at login*.

The binary also has two command line modes:

```
unduck run       # compensate without the menu bar, state printed to the terminal
unduck measure   # diagnostics: measure the ducking of a test tone
                 # options: --freq Hz, --db dBFS, --csv file, --tap-pid PID
```

## Building

Requires Xcode (or the command line tools) with the macOS 26 SDK.

```
swift build             # debug build of the binary
swift test              # unit tests
tools/make-app.sh       # release build → dist/unduck.app (ad-hoc signed)
```

`tools/make-app.sh` signs ad hoc by default. Ad-hoc builds lose the audio recording permission with every
rebuild. To sign with your own Developer ID and notarize:

```
UNDUCK_SIGN_IDENTITY="Developer ID Application" \
UNDUCK_NOTARY_PROFILE=<notarytool keychain profile> \
tools/make-app.sh
```

`UNDUCK_NOTARY_PROFILE` is optional. The app needs no entitlements; process taps work under the
Hardened Runtime.

## Limitations

- Only FaceTime so far. Teams, Zoom, WhatsApp and others use the same voice processing and duck the same
  way, but unduck does not detect their calls yet.
- Tested on macOS 27 with output through a loopback device. Built-in speakers, AirPods and other
  Bluetooth devices as well as other macOS versions are untested.
- When a call ends, all audio drops out for about 0.2 s. This appears to be macOS restarting its audio
  I/O, but it has not been confirmed yet.

## License

[AGPL-3.0](LICENSE.md)
