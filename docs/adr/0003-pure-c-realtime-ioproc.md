# ADR 0003: Pure C11 Real-Time IOProc (`CTaperDSP`)

- **Status:** Accepted
- **Context:** Core Audio HAL `IOProc` callbacks execute on a real-time priority thread where Swift ARC retains, heap allocations, or mutex locks cause audio dropouts and glitches.
- **Decision:** Implement the entire `IOProc` DSP path (gain ramping, attack/release ducking envelope, `tanhf` soft-limiter, RMS/peak telemetry, Silent-Tap frame counter) in pure C11 using `_Atomic` fields.
- **Consequences:** Deterministic real-time audio safety and direct C-level verifiability.
