---
tagline: Keeps FaceTime calls on your Mac from turning down your music, videos and games.
summary: Unduck is a free, open-source menu bar app for macOS. During a FaceTime call it brings the audio of your other apps back to its original volume.
---

## features

- **Original volume:** Music, videos and games stay as loud during a FaceTime call as they were before it.
- **Only during calls:** Unduck starts working when a call begins and stops about two seconds after it ends.
- **Live measurement:** The ducking changes between calls and even within one, so Unduck measures it continuously.
- **Every output device:** Each device on which another app is playing is compensated on its own.
- **Gentle on your ears:** Unduck never plays an app louder than it originally was and falls back to normal when in doubt.
- **No system changes:** It needs no SIP changes, no code injection and no audio driver.

## problem

As soon as a FaceTime call starts, macOS lowers the volume of every other app on your Mac. Music, videos and games get quiet, whether you want it or not.

## solution

Unduck captures the audio of your other apps, mutes it at the source and plays it back raised by exactly the amount macOS lowered it, so it reaches your ears at its original level.

## how-it-works

1. **Call detected:** Unduck notices when FaceTime starts playing audio and sets itself up for every output device in use.
2. **Ducking measured:** A tiny helper plays an inaudible 19 kHz tone and Unduck measures how much macOS lowers it.
3. **Volume restored:** Unduck raises the captured audio by exactly that amount; FaceTime and the call itself stay untouched.

## install

1. Download the newest `unduck-<version>.zip` from the download page and unzip it.
2. Move `unduck.app` to your Applications folder and start it; it lives in the menu bar and has no Dock icon.
3. During your first call, allow System Audio Recording when macOS asks for it.
4. Turn on Launch at login in the menu if Unduck should start automatically.

## requirements

- A Mac with Apple silicon
- macOS 26 or later
- The System Audio Recording permission (System Settings, Privacy & Security)

## details

Unduck is signed with a Developer ID and notarized by Apple, so it opens without a Gatekeeper warning. The menu bar icon shows whether Unduck is off, waiting for a call or compensating, and during a call the menu lists the ducking and gain for each device.

So far it has been tested on macOS 27 with output through a loopback device. Built-in speakers, AirPods and other Bluetooth devices as well as other macOS versions have not been tested yet.

## faq

### Does Unduck work with Teams, Zoom or WhatsApp?

Not yet. Unduck currently only detects FaceTime calls; other apps that duck the same way are planned.

### Can Unduck make my audio louder than before?

No. Its output is limited so it never exceeds the level the source originally had, and the volume rises gradually while it can drop at once.

### How do I uninstall Unduck?

Turn off Launch at login if you enabled it, quit Unduck from its menu and delete the app.
