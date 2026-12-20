# ADR 0004: MIT License, Zero Network Entitlements & Zero-Nag Funding

- **Status:** Accepted
- **Context:** Audio apps with System Audio Recording permission must earn high user trust.
- **Decision:** Ship under MIT with zero network entitlements (`com.apple.security.network.client` omitted) and zero telemetry. Optional PayPal coffee and GitHub Sponsors buttons live quietly in Settings and open in the user's browser via `NSWorkspace.shared.open(_:)`.
- **Consequences:** Auditable privacy guarantee enforced automatically in `verify.sh`.
