# Default Input Device

A small macOS menu bar app that keeps your preferred audio input device (microphone) as the system default. When a new audio device is connected and macOS switches away from your choice, the app switches it back.

Manual changes (e.g. via System Settings) are respected — the app only intervenes when a device is connected or disconnected.

## Install

1. Download `DefaultInputDevice.dmg`
2. Open the DMG
3. Drag **Default Input Device** to **Applications**
4. Open the app — a microphone icon appears in the menu bar
5. Click the icon and select your preferred input device

To start automatically at login: **System Settings > General > Login Items**, then add "Default Input Device".

To uninstall: drag the app from Applications to Trash.

## Usage

Click the microphone icon in the menu bar to:

- See all available input devices
- Select your preferred device (marked with a checkmark)
- See the current status

When you quit the app, monitoring stops.

### CLI

```
default-input-device              Start menu bar app
default-input-device --list       List available input devices
default-input-device --status     Show current and preferred device
default-input-device --help       Show help
```

## How It Works

The app monitors for audio device connections and disconnections using CoreAudio. When a new device is connected and macOS automatically switches the default input away from your preferred device, the app waits for the connection to stabilize (2-second debounce for Bluetooth) and then switches back.

If you change the default input device manually (via System Settings or another app), the app does **not** override your choice.

Your preference is stored in `~/.config/default-input-device/config.json`.

## Building from Source

Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone <repo-url>
cd default-input-device

# Build and install to /Applications
make install

# Or build the DMG for distribution
make dmg
```

## License

MIT
