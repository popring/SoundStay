# DeviceBar

**English** | [中文](README.zh-CN.md)

**Your Bluetooth devices' battery in the menu bar — and a Bluetooth mic that stops hijacking your headphones.**

A tiny macOS menu bar app for two everyday annoyances:

1. **Battery of everything that's connected.** macOS hides most peripherals' battery levels and warns far too late. DeviceBar shows your Mac's battery in the menu bar (it can replace the system battery icon), lists every connected Bluetooth device with its level, and notifies you before they run flat.
2. **Sound devices that switch on their own.** Connect a Bluetooth microphone such as a DJI Mic and macOS routes your *sound output* to it — a device with no speaker. Put on headphones afterwards and macOS moves your *input* to their mic too. DeviceBar puts both back, and lets you switch input and output right from the menu bar.

## Features

**Battery**
- Menu bar shows this Mac's battery by default (with a bolt while on power). Click any device in the menu to show it in the menu bar instead.
- Lists every connected Bluetooth device: AirPods (left / right / case), headsets and mics that report battery to macOS (e.g. DJI Mic), and third-party BLE mice / keyboards that expose the standard Battery Service.
- Low-battery notifications at 10 / 20 / 30% (pick one; default 20%) and again at half of it. They re-arm once the device is charged. Alerts can be turned off per device.

**Sound**
- **Mic Only list**: devices on it never become the sound output; if macOS switches output to one, DeviceBar switches it straight back to your previous output. Their microphone keeps working.
- **Input stays where you want it**: when headphones connect and macOS moves the input to them, the input goes back to your Mic Only device if it's connected.
- **Optional: record with the built-in mic when headphones connect.** Bluetooth headphones drop to low-quality "call" audio while their mic is in use; with this on (and no Mic Only device around), the input goes to the built-in mic so the headphones keep full quality. Off by default, which keeps macOS's behavior.
- Only *automatic* switches are corrected (right after a device connects or disconnects). Anything you pick yourself, from the menu or System Settings, is left alone.
- If a newly connected device grabs the output and you switch back by hand within 10 seconds, DeviceBar offers to add it to the Mic Only list.
- Switch input / output devices directly from the menu.

The UI follows your system language (Chinese or English). To set it for DeviceBar alone: System Settings → General → Language & Region → Applications.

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
