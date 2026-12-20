# ADR 0002: Hexagonal Architecture (Hardware-Free Domain Core)

- **Status:** Accepted
- **Context:** Audio hardware and macOS UI frameworks are hard to test deterministically in CI and by coding agents.
- **Decision:** Isolate all models, state machines (`MixerReducer`), policies (`UnityBypassPolicy`, `AutoDuckingPolicy`, `PerceptualGainCurve`), and protocol ports inside pure-Swift `TaperDomain` with zero Apple UI/Audio imports.
- **Consequences:** All mixing, ducking, solo/mute, and Bluetooth debounce rules run deterministically in headless `swift test` using fake ports.
