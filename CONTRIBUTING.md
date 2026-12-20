# Contributing to Taper

Taper is a small, deliberately scoped macOS per-app volume mixer. Bug fixes, compatibility reports and focused improvements are welcome.

## Scope first

Read "Explicit Non-Goals" in [docs/SPEC.md](docs/SPEC.md). PRs adding EQ, plugin hosting, virtual drivers or buses, loopback recording, cloud sync, telemetry, accounts, auto-updaters, or any network access will be closed. For anything non-trivial, open an issue before writing code.

## Build and test

Requires macOS 14.2+ and Swift 6.1+ (Command Line Tools are enough for build and tests; the macOS 26 Liquid Glass UI path needs Xcode 26 / Swift 6.2).

```bash
cd app
./scripts/verify.sh         # import boundaries, entitlements, strict-concurrency build, tests
./scripts/build-app.sh      # builds app/dist/Taper.app, ad-hoc signed
swift run taper-probe list  # CLI probe for audio/tap debugging
```

Module boundaries (which target may import what) are defined in [AGENTS.md](AGENTS.md) and enforced by `verify.sh`. Business logic goes in `TaperDomain` with tests in `Tests/TaperDomainTests` (Swift Testing).

Audio behavior cannot be fully unit-tested. If your change touches taps, devices or routing, say what you tried by hand (apps, output device, Bluetooth or not, macOS version).

## Real-time audio rules (`Sources/CTaperDSP`)

Code that runs inside the `IOProc` (HAL audio thread) must not:

- allocate or free memory (no `malloc`, no growing buffers)
- take locks or block (no mutexes, semaphores, `dispatch_sync`, I/O, logging)
- call Objective-C or Swift runtime code (no `objc_msgSend`, ARC, Swift arrays/strings/closures)

Pass parameters with C11 atomics only (relaxed load/store of gain, mute, duck multiplier; atomic store of peak/silence counters). Keep DSP in plain C. Gain changes must ramp (no zipper noise).

## Teardown order invariant

Start, stop and rebuild run on the serial control queue, never in the `IOProc`. Teardown is always:

1. `AudioDeviceStop`
2. `AudioDeviceDestroyIOProcID`
3. `AudioHardwareDestroyAggregateDevice`
4. `AudioHardwareDestroyProcessTap`

Do not reorder, skip a step on error paths, or tap Taper's own PID. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Pull requests

- One logical change per PR, linked to an issue where applicable.
- Fill in the PR template checklist.
- `./scripts/verify.sh` passes; add a test for new config/DSP/domain logic.
- No new dependencies. No network code. Lab/hardware features stay off by default.
- Keep style consistent with surrounding code; no drive-by reformatting.

## AI-assisted contributions

AI tools are fine, but disclose them in the PR description (which tool, what part). You are responsible for understanding and having tested every line, especially audio-thread code. Unreviewed generated PRs will be closed.

## Conduct and security

Be kind: see [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). Report vulnerabilities privately: see [SECURITY.md](SECURITY.md). By contributing you agree your work is licensed under the MIT License.
