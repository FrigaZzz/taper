# Taper — Product & Technical Specification (v1.0)

**License:** MIT  
**Target OS:** macOS 14.2+ (Sonoma, Sequoia, Tahoe, Golden Gate)  
**Core Pillars:** Strictly limited scope · Native Liquid Glass + Studio Matte tokens · Full user control · Zero-driver architecture

---

## 1. Product Scope & Guardrails ("Straight Limited")

Most macOS audio utilities accumulate bloat or depend on fragile virtual audio drivers. Taper locks its scope early to stay fast, reliable, and native.

| Pillar | In Scope (v1.0) | Explicit Non-Goals |
| :--- | :--- | :--- |
| **Core Mixing** | Per-app volume (`0%–150%` with soft-clipping >`100%`), Mute, and Solo | Multi-band parametric EQ, reverb, VST/AU plugin hosting |
| **Routing** | Per-app output device override (e.g., Discord → AirPods, Spotify → Speakers) | Virtual audio buses, loopback recording, podcast multi-track routing |
| **Automation** | Lightweight Auto-Ducking (voice/call apps lower media apps while active) | Complex node-graph routing or cloud-synced profiles |
| **Discovery** | Auto-detect active audio apps + group multi-process helpers (Chrome/Electron) | Managing system daemons or showing every idle app on the Mac |
| **User Control** | Live-reloaded `~/.config/taper/config.json`, hotkeys, per-app memory | Telemetry, accounts, license servers, auto-updater bloatware, network access |

---

## 2. Core User Flows

1. **Menu Bar Popover (Primary):** Single-click menu bar icon (or global shortcut `⌥⌘V`) opens a compact `340px` floating mixer displaying Master Output, active audio apps, and a collapsible Recent/Pinned section.
2. **Pinned Floating Mini-Window (Optional):** Detachable `264px` `NSPanel` for multi-monitor setups or live mixing with adjustable opacity and quick-mute dots.
3. **Frontmost-App Volume HUD (optional):** `Control + Volume Up/Down` adjusts the frontmost app’s volume by 5 percentage points and shows its name and resulting volume without taking focus. Enabled in General settings with macOS Accessibility access. If the front app has no active audio channel, show feedback without changing app or system volume. Unmodified volume keys retain their macOS behavior.
4. **Magnetic Unity Slider:** `0%–150%` range with magnetic detent at `100%` unity. `0–100%` renders in the user's macOS System Accent; `101–150%` transitions to an amber boost indicator.
5. **Smart Process Grouping:** Resolves Chromium/Electron helper PIDs back to their parent `.app` bundle identifier so each app appears once with its real icon.
6. **Zero-Effort Persistence:** Volume, mute, and preferred output device persist per `bundleIdentifier` in `~/.config/taper/config.json`.

---

## 3. Open-Source Funding & Zero-Nag Policy

- **Pure Mixer Surface:** Zero banners, zero timers, zero popups, zero menu bar badges.
- **Settings / About Footer:** Subtle grouped support card at the bottom of Settings with playful indie copy (*"Saved your eardrums? Buy me a coffee."*) linking to **PayPal** and **GitHub Sponsors** via `NSWorkspace.shared.open(_:)`.
- **Zero Network Footprint:** No network client entitlements, no payment SDKs, no analytics.
- **Repository Support:** `.github/FUNDING.yml` enables native GitHub Sponsor buttons.

---

## 4. Build Milestones

1. **Milestone 0 — Audio Proof-of-Concept:** Core Audio Process Tap discovery, `.mutedWhenTapped` gain ramping, multi-process grouping (Chrome/Discord), and Bluetooth hot-swap recovery on macOS 14.2+.
2. **Milestone 1 — Native Shell & Dual Surface System:** `NSStatusItem` + `NSPopover`/`NSPanel`, `NSGlassEffectView` + Studio Matte theme engine, magnetic `0–150%` slider, and lock-free atomic VU meter bars.
3. **Milestone 2 — User Control & Polish:** `~/.config/taper/config.json` live reload (`DispatchSourceFileSystemObject`), per-app output routing, Auto-Ducking, global hotkeys, and Silent-Tap permission onboarding.
4. **Milestone 3 — Open-Source Launch & Lab Hook:** Public MIT repo, optional opt-in **Slap-to-Shush** Lab module, signed/notarized DMG + Homebrew Cask (`brew install --cask taper`).
