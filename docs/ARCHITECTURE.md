# Taper — Audio Engine & Systems Architecture

Taper achieves per-app mixing on **macOS 14.2+** with **zero virtual audio drivers and zero kernel extensions** by building directly on Apple's native **Core Audio Process Taps API**.

---

## 1. Per-App Channel Pipeline

1. **Process Discovery:** Subscribe to `kAudioHardwarePropertyProcessObjectList` and `kAudioProcessPropertyIsRunningOutput` (event-driven, zero polling loops). Resolve helper PIDs (Chromium/Electron renderers) back to their parent `.app` bundle identifier.
2. **Process Tap Creation:** Instantiate `CATapDescription(stereoMixdownOfProcesses: [processIDs])` with:
   - `muteBehavior = .mutedWhenTapped`
   - `isPrivate = true`
   - **Crash Fail-Safe:** Because `.mutedWhenTapped` only mutes direct app output while Taper actively pulls from the tap, if Taper quits or crashes, system audio immediately recovers with zero broken state.
3. **Private Aggregate Device:** Pair the process tap with the user's chosen output device UID inside a private aggregate device (`kAudioAggregateDeviceIsPrivateKey = true`), keeping it hidden from Audio MIDI Setup and other apps.
4. **Real-Time Safe `IOProc`:**
   - **Strict RT Rules:** Zero heap allocations, zero mutex/locks, zero Objective-C/Swift runtime calls on the HAL audio thread.
   - **Parameter Passing:** Atomic load of target gain, mute flag, and ducking multiplier from lock-free ring/atomic structs; atomic store of RMS/peak levels for the UI VU meter.
   - **Gain Ramping:** Smooth per-frame linear/exponential interpolation to prevent zipper noise, clicks, or pops during slider drags or ducking transitions.
   - **Soft Limiter (>100%):** Lightweight `tanh` soft-clipping transfer curve when gain > `1.0` so boosted quiet sources round off cleanly.
5. **Zero-Overhead Unity Bypass:** When an app sits at `100%` (`1.0` gain), unmuted, un-ducked, and routed to the system default device, Taper tears down the tap completely (`0%` extra CPU, `0ms` latency).

---

## 2. Critical Edge Cases & Engineering Guardrails

- **Strict Teardown Order:** Run all start/stop/rebuild operations on a dedicated serial control queue (never inside `IOProc`) in reverse order:
  1. `AudioDeviceStop`
  2. `AudioDeviceDestroyIOProcID`
  3. `AudioHardwareDestroyAggregateDevice`
  4. `AudioHardwareDestroyProcessTap`
- **Bluetooth & Hot-Swap Debouncing:** Listen for `kAudioHardwarePropertyDefaultOutputDevice` and device list changes; debounce rebuilds (~2.0–2.5s) while Bluetooth/AirPods stacks renegotiate HFP/A2DP profiles.
- **Silent-Tap Permission Guard:** Core Audio process taps require `NSAudioCaptureUsageDescription` (**System Settings → Privacy & Security → Screen & System Audio Recording**). Because `AudioHardwareCreateProcessTap` can return `noErr` while streaming exact zeros when permission is denied, Taper monitors active tap buffers for sustained exact-zero silence while the app reports active output and surfaces a direct recovery button to the Privacy pane.
- **Auto-Ducking Loop Safety:** Detect active voice calls via `kAudioProcessPropertyIsRunningInput` from regular (Dock) apps only (background daemons such as `CoreSpeech`/"Hey Siri" keep the mic open permanently) or user-configured trigger bundle IDs. `ducking.triggerOn` decides when a trigger app ducks: `"mic"` (default, only while in a call) or `"micOrOutput"` (also on any sound it plays). The app carrying the call never ducks itself. Ramp affected media apps down (`150ms` attack) and back up (`600ms` release). Never tap Taper's own PID.

---

## 3. Opt-In Lab Hardware Modules (Off by Default)

Kept strictly isolated in an optional `TaperLab` module so core mixing remains minimal and auditable:
- **Slap-to-Shush (Apple Silicon IMU):** Reads impulse spikes from the built-in Bosch BMI286 accelerometer via IOKit HID with configurable G-threshold and cooldown to mute or duck the loudest active app.
- **Hinge-to-Whisper (Lid Angle Sensor):** Reads HID `VID=0x05AC, PID=0x8104` to smoothly attenuate media volume when tilting the MacBook lid forward.
- **Multi-Touch DJ Faders:** Supports simultaneous multi-touch tracking on touchscreen MacBook Pro displays.
