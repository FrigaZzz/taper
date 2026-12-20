# ADR 0001: Native Core Audio Process Taps (Zero Virtual Drivers)

- **Status:** Accepted
- **Context:** Pre-macOS 14.2 per-app mixers required virtual HAL audio drivers or kernel extensions that break across macOS updates and hijack system default audio.
- **Decision:** Target macOS 14.2+ using `AudioHardwareCreateProcessTap` + `CATapDescription(stereoMixdownOfProcesses:)` with `muteBehavior = .mutedWhenTapped` and `isPrivate = true` inside a private Aggregate Device.
- **Consequences:** Zero driver installs, instant audio fail-safe if Taper crashes, and zero-overhead Unity Bypass at 100% gain. Requires `NSAudioCaptureUsageDescription` (System Audio Recording Only).
