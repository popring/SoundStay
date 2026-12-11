<p align="center"><img src="docs/logo.png" width="128" alt="SoundStay icon"></p>

# SoundStay

**English** | [中文](README.zh-CN.md)

**Your Mac's sound stays on the device you picked.**

Connect AirPods, a Bluetooth headset or a wireless mic (DJI Mic, Rode and the like) and macOS moves your sound to it, whether you wanted that or not. A wireless mic even takes over the *output*, though it has no speaker. SoundStay locks your output and input, and switches straight back when macOS moves them.

It also takes the place of the system battery icon: your Mac's battery in the menu bar, every Bluetooth device's level one click away, and an alert before any of them runs flat.

## Lock your sound devices

- **Lock sound output / Lock sound input** (both off by default, which keeps macOS's behavior; turn them on or off in Settings → Sound or right in the menu). Once locked, only a pick from the SoundStay menu moves the lock. A device connecting, AirPods going into your ears, or a switch in Control Center or System Settings all get switched straight back.
- If the locked device disconnects, sound falls back to the device you picked in the menu before it that's still connected, not to whatever macOS chose. Example: lock the input on your mic; put on AirPods and the input stays on the mic; unplug the mic and it goes to the built-in mic you used before, so the AirPods keep full sound quality.
- Switch input / output devices right from the menu.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-sound-en-dark.png">
  <img src="docs/settings-sound-en-light.png" alt="The Sound tab: lock the output and the input" width="480">
</picture>

## Battery alerts

- Lists every connected Bluetooth device: AirPods (left / right / case), headsets and mics that report battery to macOS (e.g. DJI Mic), and third-party BLE mice / keyboards that expose the standard Battery Service.
- Low-battery notifications at 10 / 20 / 30% (default 20%) and again at half of it. They re-arm once the device is charged. Alerts can be turned off per device.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-alerts-en-dark.png">
  <img src="docs/settings-alerts-en-light.png" alt="The Alerts tab: when to alert, and for which devices" width="480">
</picture>

## Recommended: let it replace the battery icon

SoundStay shows this Mac's battery in the menu bar by default, so the system battery icon becomes a duplicate. Hide it (System Settings → Control Center → Battery → turn off "Show in Menu Bar") and keep SoundStay there instead: one icon for your battery, and the sound locks and device levels are always one click away.

<p><img src="docs/menubar.png" width="245" alt="SoundStay in the menu bar, in the system battery icon's place"></p>

- Eight menu bar styles. **Classic** is the system battery icon itself: same size, same charging bolt, with the percentage in front of it as the system shows it. **Classic, no %** is the same icon without the number. Capsule and Number show the percentage in color. Four are pictures only, where the shape tells you what's left (below): Dots, Moon, Weather and Hourglass. Everything but the two Classic styles is in color that follows the level (green, yellow, orange, red at your alert line); charging adds a bolt.
- Click any device in the menu to show its battery in the menu bar instead.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/styles-en-dark.png">
  <img src="docs/styles-en-light.png" alt="The four picture-only menu bar styles at different battery levels and while charging">
</picture>

**Settings** (menu → Settings…, ⌘,): four tabs — General (launch at login, language: System / 中文 / English, hiding the system battery icon), Appearance (menu bar style, with a preview of every level for the picture-only styles), Alerts and Sound.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-appearance-en-dark.png">
  <img src="docs/settings-appearance-en-light.png" alt="The Appearance tab: pick a style; picture-only styles show every level" width="480">
</picture>

## Why does a Bluetooth mic count as headphones?

Classic Bluetooth has no "microphone only" audio profile. The only standard way for a wireless mic to send audio to a computer is the hands-free profile (HFP), which by definition is a headset: microphone *and* speaker. So the mic announces itself as a headset, and macOS treats it as a place to play sound. Nothing on the Mac side can reclassify it — SoundStay just corrects the routing afterwards. If your mic came with a USB-C receiver, using that avoids the problem entirely (and sounds better).

## Install

1. Download `SoundStay-vX.Y.Z-macos.zip` from [Releases](../../releases), unzip it, and move **SoundStay.app** to Applications.
2. Open it. The build isn't notarized, so macOS blocks the first launch: go to **System Settings → Privacy & Security** and click **Open Anyway**. (Or run `xattr -dr com.apple.quarantine /Applications/SoundStay.app` once.)
3. Allow **Bluetooth** (needed to read battery levels) and **Notifications** when asked.

**Upgrading from DeviceBar** (the name before 0.3.0): your settings carry over on first launch. Quit and delete the old DeviceBar.app, then allow Bluetooth and Notifications once more — macOS asks again because the app's identity changed.

Requires macOS 13 or later; universal build (Apple silicon and Intel). Launch at login is turned on the first time it runs from Applications; manage it in System Settings → General → Login Items.

Then hide the system battery icon and let SoundStay take its place — see [Recommended: let it replace the battery icon](#recommended-let-it-replace-the-battery-icon).

## Limitations

- **Not supported yet**: Logitech devices on a Unifying / Bolt receiver, Razer and other devices with vendor-specific protocols, game controllers, and iPhone / iPad / Apple Watch battery.
- Third-party headphones only show a level if they report it to macOS.
- AirPods / headset battery comes from undocumented properties of macOS's Bluetooth framework (the same data Control Center shows). A future macOS could remove them; SoundStay then shows "—" instead of a number.

## Build from source

Command Line Tools is enough — no Xcode needed.

```bash
./scripts/bundle.sh                 # → build/SoundStay.app and build/SoundStay-v<version>-macos.zip
swift run SoundStay --dump          # print what it sees: battery levels and audio devices
swift run SoundStay --check         # self-check of the switching / alert logic
```

## Privacy

No network access, no telemetry. Settings live in the app's own preferences (`dev.popring.soundstay`). Every time a lock switches a device back, one line goes to `~/Library/Logs/SoundStay.log`, so you can see why the sound moved.

## License

MIT
