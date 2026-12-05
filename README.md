# DeviceBar

**English** | [中文](README.zh-CN.md)

**Every Bluetooth device's battery in the menu bar, and sound that stays on the device you picked.**

A tiny macOS menu bar app that can replace the system battery icon:

1. **Battery of everything that's connected.** macOS hides most peripherals' battery levels and warns far too late. DeviceBar shows your Mac's battery in the menu bar, lists every connected Bluetooth device with its level, and notifies you before they run flat.
2. **Sound devices that switch on their own.** Connect headphones or a Bluetooth mic and macOS moves your output or input to it, whether you wanted that or not. Lock the output and input, and they stay where you put them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/styles-en-dark.png">
  <img src="docs/styles-en-light.png" alt="The four picture-only menu bar styles at different battery levels and while charging">
</picture>

## Features

**Battery**
- Menu bar shows this Mac's battery by default. Click any device in the menu to show it there instead.
- Eight menu bar styles. Four show the percentage: Classic (like the system icon), Capsule, Ring and Number. Four are pictures only, where the shape tells you what's left (above): Dots, Moon, Weather and Hourglass. Everything but Classic is in color that follows the level (green, yellow, orange, red at your alert line); charging adds a bolt.
- Lists every connected Bluetooth device: AirPods (left / right / case), headsets and mics that report battery to macOS (e.g. DJI Mic), and third-party BLE mice / keyboards that expose the standard Battery Service.
- Low-battery notifications at 10 / 20 / 30% (default 20%) and again at half of it. They re-arm once the device is charged. Alerts can be turned off per device.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-alerts-en-dark.png">
  <img src="docs/settings-alerts-en-light.png" alt="The Alerts tab: when to alert, and for which devices" width="480">
</picture>

**Sound**
- Switch input / output devices right from the menu.
- **Lock sound output / Lock sound input** (both off by default, which keeps macOS's behavior; turn them on or off in Settings → Sound or right in the menu). Once locked, a newly connected device can't take over: DeviceBar switches straight back. Whatever you pick in the menu or System Settings becomes the new lock.
- If the locked device disconnects, sound falls back to the device you picked before it that's still connected, not to whatever macOS chose. Example: lock the input on your mic; put on AirPods and the input stays on the mic; unplug the mic and it goes to the built-in mic you used before, so the AirPods keep full sound quality.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-sound-en-dark.png">
  <img src="docs/settings-sound-en-light.png" alt="The Sound tab: lock the output and the input" width="480">
</picture>

**Settings** (menu → Settings…, ⌘,): four tabs — General (launch at login, language: System / 中文 / English, hiding the system battery icon), Appearance (menu bar style, with a preview of every level for the picture-only styles), Alerts and Sound.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-appearance-en-dark.png">
  <img src="docs/settings-appearance-en-light.png" alt="The Appearance tab: pick a style; picture-only styles show every level" width="480">
</picture>

## Why does a Bluetooth mic count as headphones?

Classic Bluetooth has no "microphone only" audio profile. The only standard way for a wireless mic to send audio to a computer is the hands-free profile (HFP), which by definition is a headset: microphone *and* speaker. So the mic announces itself as a headset, and macOS treats it as a place to play sound. Nothing on the Mac side can reclassify it — DeviceBar just corrects the routing afterwards. If your mic came with a USB-C receiver, using that avoids the problem entirely (and sounds better).

## Install

1. Download `DeviceBar-vX.Y.Z-macos.zip` from [Releases](../../releases), unzip it, and move **DeviceBar.app** to Applications.
2. Open it. The build isn't notarized, so macOS blocks the first launch: go to **System Settings → Privacy & Security** and click **Open Anyway**. (Or run `xattr -dr com.apple.quarantine /Applications/DeviceBar.app` once.)
3. Allow **Bluetooth** (needed to read battery levels) and **Notifications** when asked.

Requires macOS 13 or later; universal build (Apple silicon and Intel). Launch at login is turned on the first time it runs from Applications; manage it in System Settings → General → Login Items.

To hide the system battery icon: System Settings → Control Center → Battery → turn off "Show in Menu Bar".

## Limitations

- **Not supported yet**: Logitech devices on a Unifying / Bolt receiver, Razer and other devices with vendor-specific protocols, game controllers, and iPhone / iPad / Apple Watch battery.
- Third-party headphones only show a level if they report it to macOS.
- AirPods / headset battery comes from undocumented properties of macOS's Bluetooth framework (the same data Control Center shows). A future macOS could remove them; DeviceBar then shows "—" instead of a number.

## Build from source

Command Line Tools is enough — no Xcode needed.

```bash
./scripts/bundle.sh                 # → build/DeviceBar.app and build/DeviceBar-v<version>-macos.zip
swift run DeviceBar --dump          # print what it sees: battery levels and audio devices
swift run DeviceBar --check         # self-check of the switching / alert logic
```

## Privacy

No network access, no telemetry. Settings live in the app's own preferences (`dev.popring.devicebar`).

## License

MIT
