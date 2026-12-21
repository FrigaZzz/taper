# AGENTS.md — Engineering Contract for Taper

Taper is a strictly scoped, zero-driver, MIT-licensed macOS 14.2+ per-app audio mixer.
This file is the authoritative contract for human contributors and AI coding agents.

---

## 1. Hexagonal Module Dependency DAG (Strictly Enforced)

```text
[Production Targets — Bundled in Taper.app]
TaperApp (SwiftUI + AppKit UI) ────────┐
TaperLab (Opt-in Sensors, OFF default) ┼──► TaperComposition ──► TaperHAL (CoreAudio) ──► CTaperDSP (C11 RT Kernel)
                                       │           │
                                       │           ▼
                                       │     TaperDomain (Pure Swift: Models, Policies, Reducer, Ports)
                                       │           ▲
                                       └── TaperPersistence (~/.config/taper/config.json)

[Dev / Verification Targets — NEVER Bundled in Taper.app]
TaperProbe   (CLI diagnostics) ────────────► TaperComposition
TaperDevMCP  (Stdio JSON-RPC 2.0 MCP) ─────► TaperComposition + TaperLab + TaperApp/Snapshots
TaperToneGen (Separate-PID sine emitter) ──► AudioToolbox / CoreAudio
```

### Forbidden Imports (Checked by `app/scripts/verify.sh`)
- **`TaperDomain`** MUST NEVER import `CoreAudio`, `AudioToolbox`, `AppKit`, `SwiftUI`, or `IOKit`.
- **`TaperApp`** MUST NEVER import `CoreAudio` or `AudioToolbox`.
- **`TaperLab`** MUST NEVER import `TaperHAL`, `TaperApp`, or `CoreAudio`.
- **`Taper.entitlements`** MUST NEVER include `com.apple.security.network.client`.
- **`dist/Taper.app`** MUST NEVER contain `taper-mcp` or `taper-tone-gen`.

---

## 2. Non-Negotiable Core Audio & Real-Time Invariants
1. **Pure-C RT Kernel (`CTaperDSP`):** Zero heap allocations, zero locks/mutexes, and zero Swift/Obj-C runtime calls inside `taper_dsp_io_proc`. Communicate strictly via C11 `_Atomic` fields.
2. **Crash-Safe Taps:** Every `CATapDescription` MUST set `muteBehavior = .mutedWhenTapped` and `isPrivate = true`.
3. **Serial Lifecycle Queue:** Never start, stop, or rebuild HAL devices inside `IOProc`. Always run lifecycle operations on `ProcessTapChannel.controlQueue` in exact reverse teardown order:
   `AudioDeviceStop` → `AudioDeviceDestroyIOProcID` → `AudioHardwareDestroyAggregateDevice` → `AudioHardwareDestroyProcessTap`.
4. **Never Tap Self:** `ProcessDiscovery` MUST always exclude `ProcessInfo.processInfo.processIdentifier`.
5. **Zero-Overhead Unity Bypass:** Tear down the process tap whenever an app sits at `1.0` gain (`±0.005`), unmuted, un-ducked, and routed to `"default"`.
6. **Zero Telemetry & Zero Nag:** Support links open only via `NSWorkspace.shared.open(_:)`. No network code anywhere in production targets.

---

## 3. Exact Build, Verification & Bundle Commands

Run from `app/`:
```bash
# Full architectural, entitlement, strict-concurrency build, and unit test gate
./scripts/verify.sh

# Build Apple Silicon (arm64 / M4 Pro) release Taper.app bundle
./scripts/build-app.sh

# Build drag-to-Applications DMG (arm64)
./scripts/build-dmg.sh

# CLI Audio Probe (Milestone 0)
swift run taper-probe list
swift run taper-probe devices
swift run taper-probe mix Spotify 0.45              # name, bundle ID, or PID
swift run taper-probe mix 12345 0.5 --seconds 3     # scripted run; SIGINT/timeout tears the tap down
swift run taper-probe sensors
```

Toolchain notes:
- Tests use **Swift Testing** (`import Testing`), not XCTest, so they run on Command Line Tools alone.
- The macOS 26 Liquid Glass branch is behind `#if compiler(>=6.2)`; it is only compiled with the Xcode 26 toolchain
  (`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`). CLT builds use the `NSVisualEffectView` fallback.
- Pass `taper_dsp_io_proc_ptr` (not `taper_dsp_io_proc`) to `AudioDeviceCreateIOProcID`: the typed C constant matches
  the HAL's nonnull signature and avoids a Swift thunk on the real-time thread.
- `taper-mcp` never touches the user's config: it copies `~/.config/taper/config.json` to a per-session temp file
  (override with `TAPER_CONFIG_PATH`). `os_audio_diagnostics.systemAudioRecordingStatus` is evidence-based:
  `granted` (a tap carried signal) · `silent_tap_suspected` (taps torn down, waiting for Retry) · `unverified`.
- Test targets: `CTaperDSPTests`, `TaperDomainTests`, `TaperCompositionTests` (MixerStore with fake HAL/discovery), `TaperDevMCPTests`.
- `build-app.sh` signs ad-hoc unless `TAPER_SIGN_IDENTITY` is set. Ad-hoc grants are tied to the exact
  build, so every rebuild silently revokes Taper.app's *System Audio Recording* permission (taps then stream
  zeros and the Silent-Tap Guard fires). Re-grant after each ad-hoc rebuild, or sign with a stable identity.
- UI follows Apple's HIG (developer.apple.com/design/human-interface-guidelines; the raw page JSON is at
  `developer.apple.com/tutorials/data/design/human-interface-guidelines/<page>.json`; a local Markdown copy in
  `docs/hig/` is gitignored). Settings are a drill-in page inside the popover (grouped Form, ‹ / Esc to go back),
  so opening them never moves focus to a second window.
- Slap-to-Shush animations follow `docs/SHUSH_ANIMATIONS.md` (director spec with per-frame acceptance checklist).
- `TaperApp --render-snapshots <dir>` also writes Slap-to-Shush animation frames (`shush-<style>-<light|dark>-<t>.png`, plus Reduce Motion poses `shushrm-<style>-light.png`).
- Taper.app is single-instance: a second launch exits, since two instances would double-tap every app.
- Live tap measurements need *System Audio Recording Only* permission for the process that launches the tools
  (Terminal, the IDE, or the agent host). Without it taps stream exact zeros and the Silent-Tap Guard fires.

---

## 4. Autonomous Closed-Loop Verification via `taper-mcp`

Build the dev MCP server and tone fixture:
```bash
cd app
swift build --product taper-mcp --product taper-tone-gen
```

Registered automatically in `.mcp.json` (`./app/.build/debug/taper-mcp`, stdio newline-delimited JSON-RPC 2.0).

### Enabling it (off by default)
`.mcp.json` launches `taper-mcp` with every agent session, so it starts **disabled**: it answers
`initialize`/`tools/list` but taps nothing, and every tool call returns an error saying how to enable it.
The switch lives in the shared defaults domain `io.taper.dev` and is re-read on every call (no restart):

```bash
# 1. Feature flag: reveal Settings ▸ Developer in Taper.app (reopen the popover)
defaults write io.taper.dev developerMode -bool true
# 2. Then flip Settings ▸ Developer ▸ "Dev MCP server" on. Headless equivalent (no app needed):
defaults write io.taper.dev devMCPEnabled -bool true
# Turn off again (taps are torn down on the next tool call)
defaults write io.taper.dev devMCPEnabled -bool false
# Hide the Developer section
defaults delete io.taper.dev developerMode
```

While enabled, `taper-mcp` runs its own MixerStore and taps apps alongside a running Taper.app, so the
two stack. For clean measurements quit Taper.app (flip the switch with `defaults write` instead).

### Recommended Autonomous Debug Loop
1. Call `os_audio_diagnostics` to inspect macOS version, default output device, sample rate, and permission state.
2. Call `spawn_test_tone` (`freqHz: 440, amplitude: 0.25, durationSec: 20`) to emit audio from an independent OS PID.
3. Call `list_audio_apps` to verify the tone PID is discovered by Core Audio.
4. Call `mix_app` (`setVolume: 0.50`) and then `sample_audio_telemetry` (`windowMs: 350`) to confirm `postGainRMS < preGainRMS` and check `measuredAttenuationDB`.
5. Call `mix_app` (`setVolume: 1.40`) and `sample_audio_telemetry` to confirm `postGainPeak <= 1.0` and `softLimitClipCount > 0` without hard clipping.
6. Call `mix_app` (`setVolume: 1.00`) and `sample_audio_telemetry` to confirm `isBypassed == true` (Unity Bypass).
7. Call `probe_hardware_sensors` and `inject_sensor_event` (`slapImpulse(gForce: 2.2)`) to verify `TaperLab` mutes the loudest active channel.
8. Call `stop_test_tone` and `run_verify_gate`.
