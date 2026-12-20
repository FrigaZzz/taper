# ADR 0005: Dev-Only Stdio MCP Server for Autonomous Audio & Sensor Verification

- **Status:** Accepted
- **Context:** Coding agents need to verify live Core Audio Process Taps, gain/limiting curves, and IOKit HID sensors without compromising release binary simplicity or opening network sockets.
- **Decision:** Provide `taper-mcp` (zero-dependency stdio JSON-RPC 2.0) and `taper-tone-gen` (separate-PID sine emitter) as dev-only SwiftPM products excluded from `dist/Taper.app`.
- **Consequences:** Agents can run closed-loop OS audio/sensor debugging locally while `Taper.app` stays minimal and strictly offline.
