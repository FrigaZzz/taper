# Security Policy

## Reporting a vulnerability

Please do not open a public issue. Use GitHub private vulnerability reporting:
**Security tab, "Report a vulnerability"** on this repository
(maintainer: enable it under Settings, Code security, Private vulnerability reporting).

Include the macOS version, Taper version, impact, and steps to reproduce. You can expect an acknowledgement within 7 days and a fix or status update within 30 days. Please allow time to fix before public disclosure.

## Scope

In scope: privilege or permission issues, unsafe handling of `~/.config/taper/config.json`, memory-safety bugs in `CTaperDSP`, anything that makes Taper record, store or transmit audio, or open network connections.

Out of scope: the macOS "System Audio Recording" permission itself being broad (by Apple's design), and bugs in Core Audio.

## Supported versions

Taper is pre-1.0. Only the latest release receives fixes.

| Version | Supported |
| :-- | :-- |
| latest release | yes |
| older releases | no |
