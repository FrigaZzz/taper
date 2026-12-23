# Taper

**Per-app volume for macOS. No audio driver to install.**

Turn down your browser without turning down your call. Taper puts a volume slider for each app in the menu bar, with mute, solo, and soft-limited boost up to 150%.

Taper is free and open source. It uses Apple’s **Core Audio Process Taps** on macOS 14.2 or later and makes no network connections.

[Download for Apple Silicon](https://github.com/FrigaZzz/taper/releases/latest) · [Installation help](#install) · [Screenshots](docs/media/taper/README.md) · [What’s new](CHANGELOG.md)

![Taper demo: Control + Volume Down lowers Chrome to 65% while FaceTime stays at 100%](docs/media/taper/shortcut-demo.gif)

## Use the volume keys for one app

1. Open Taper from the menu bar and go to **Settings → General**.
2. Turn on **Control + Volume for front app** and grant Taper **Accessibility** access when prompted.
3. Bring an app that’s playing audio to the front. Hold **Control** and press **Volume Up** or **Volume Down**.

The shortcut is off by default. It adjusts the front app in 5-point steps and shows its name and volume. If the app has no active audio, the shortcut leaves volume unchanged. Plain volume keys still adjust your Mac as usual.

The demo shows the shortcut from the current source. If the toggle is missing in your downloaded build, [build from source](#install) to try it.

## Features

- **Per-app volume** from 0% to 150%, with a detent at 100%. Above 100% a soft limiter keeps it from clipping.
- **Mute and Solo** per app, and **per-app output device** (send one app to your AirPods, the rest to the speakers).
- **Lower other apps during calls** (Discord, Zoom, Teams, FaceTime): only while the mic is in use, or on any sound, your choice.
- **Zero cost at 100%**: an app at 100%, unmuted and on the default output is not processed at all.
- **Plain-text config** at `~/.config/taper/config.json`, watched live. Edit it by hand if you like.
- **Floating mini mixer** you can pin above other windows.
- **Keyboard**: ⌥⌘V opens the mixer from anywhere (can be turned off). In the mixer, ↑/↓ pick an app, ←/→ change its volume (⌥ for 1% steps), M mutes, S solos; ⌘, opens Settings, Esc goes back.
- **Lab** (off by default, Apple Silicon MacBooks): *Slap-to-Shush* mutes the loudest app when you slap the palm rest, with a choice of three holiday animations; *Hinge-to-Whisper* fades audio as you close the lid.

## Requirements

- macOS **14.2** or later. Apple Silicon is tested; Intel should build but is untested.
- Xcode Command Line Tools (`xcode-select --install`) to build from source.
- **System Audio Recording Only** for mixing (System Settings → Privacy & Security → Screen & System Audio Recording). If permission is missing, Taper leaves your apps playing normally and offers **Retry** after you grant it.
- **Accessibility** is only needed for the optional **Control + Volume** shortcut.

## Install

**Download:** grab `Taper-<version>-arm64.zip` from [Releases](https://github.com/FrigaZzz/taper/releases), unzip and move `Taper.app` to Applications. It is ad-hoc signed, not notarized, so macOS blocks the first launch: open it once, then go to System Settings → Privacy & Security and click **Open Anyway** (on macOS 14, right-click it and choose **Open**).

**Or build it yourself:**

```bash
git clone https://github.com/FrigaZzz/taper.git
cd taper
./"Install Taper.command"
```

The script runs the test gate, builds `Taper.app`, copies it to `/Applications` and opens it. Or step by step:

```bash
cd app
./scripts/verify.sh      # import boundaries, entitlements, strict-concurrency build, tests
./scripts/build-app.sh   # → app/dist/Taper.app (ad-hoc signed)
```

**Ad-hoc signing note:** macOS ties the audio permission to the exact build, so every rebuild asks for it again. Set `TAPER_SIGN_IDENTITY` to a code-signing identity (a self-signed one from Keychain Access works) to keep the permission across rebuilds.

## Known limits

- Bluetooth hot-swap and very long sessions are not yet field-tested.
- Apps that output true digital silence for a long time while you are testing can look like a missing permission; press Retry.
- Lab sensors use private Apple Silicon HID devices; they may not exist on every Mac and fail quietly when absent.

## How it works

Each app Taper processes gets a private process tap (`CATapDescription`, `muteBehavior = .mutedWhenTapped`) and an aggregate device. A small C11 real-time kernel applies gain, ramps, ducking and soft limiting with no allocations or locks on the audio thread. By default, Taper tears down the tap at 100% when the app is unmuted, unducked and on the default output.

```text
TaperApp (SwiftUI/AppKit) ─┐
TaperLab (opt-in sensors) ─┼─► TaperComposition ─► TaperHAL (Core Audio) ─► CTaperDSP (C11 RT kernel)
                           │          │
TaperPersistence (config) ─┘          ▼
                               TaperDomain (pure Swift: models, reducer, policies, ports)
```

Dev-only tools, never bundled in `Taper.app`: `taper-probe` (CLI diagnostics), `taper-tone-gen` (a test tone from a separate process) and `taper-mcp` (a local stdio MCP server so coding agents can run closed-loop audio checks; off by default, see [AGENTS.md §4](AGENTS.md#4-autonomous-closed-loop-verification-via-taper-mcp) to enable it).

More: [AGENTS.md](AGENTS.md) (module rules and invariants), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/SPEC.md](docs/SPEC.md) (scope and non-goals), [docs/adr/](docs/adr/).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Taper is deliberately small: no EQ, no plugin hosting, no virtual devices, no recording. Bug fixes and polish are very welcome.

## Support

Taper is free and stays free. If it saved your ears:

- [GitHub Sponsors](https://github.com/sponsors/FrigaZzz)
- [PayPal](https://paypal.me/lucafrigato1999)

## License

[MIT](LICENSE)
