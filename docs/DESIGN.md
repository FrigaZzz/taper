# Taper — Visual Design System (Liquid Glass + Studio Matte)

Built natively in **SwiftUI + AppKit** so Taper feels like an official macOS Control Center surface while offering an ultra-legible, zero-distraction opaque alternative.

---

## 1. Surface Modes

- **Liquid Glass (Default on macOS 26+):** Uses native `NSGlassEffectView` / SwiftUI `.glassEffect()` inside a single `GlassEffectContainer` so controls share one lensing region. Never stack glass-on-glass: the outer shell carries the glass layer, while inner tracks and rows use semantic translucent fills.
- **Graceful Fallback (macOS 14.2–15):** Falls back automatically to `NSVisualEffectView` (`.popover` / `.hudWindow`) with a `0.5px` inner specular hairline.
- **Studio Matte:** Opaque, flat-contrast mode built for high legibility over busy IDEs, dark code editors, or bright wallpapers. Activates automatically when the user toggles Matte **or** enables macOS **Reduce Transparency**.
- **OLED True Black (Optional Sub-Preset):** Pure `#000000` surface variant tailored for tandem OLED displays.

---

## 2. Token Architecture

All values map to system tokens in **Auto** mode (respecting Light/Dark appearance, Wallpaper Tinting, Increase Contrast, and macOS System Accent Color). Machine-readable definitions live in [`config/design-tokens.json`](../config/design-tokens.json).

| Token Role | Liquid Glass (Auto) | Studio Matte (Light / Dark) | macOS API Source |
| :--- | :--- | :--- | :--- |
| **Window Surface** | `NSGlassEffectView` / `.popover` | `#F5F5F7` / `#1C1C1E` | `NSGlassEffectView` / `windowBackgroundColor` |
| **Row / Well Fill** | `primary` at 6%–8% opacity | `#EBEBED` / `#262629` | `controlBackgroundColor` |
| **Hairline Border** | White 16% (Dark) / Black 10% (Light) | `#D8D8DC` / `#38383A` | `separatorColor` |
| **Active Accent** | System Accent | System Accent | `Color.accentColor` |
| **Boost Zone (>100%)** | System Orange / Amber | `#D97706` / `#F59E0B` | `Color.orange` |
| **Typography** | SF Pro (`13pt` Medium / `11pt` Secondary) | Same + `monospacedDigit()` | `.system(.body)` |
| **Concentric Radii** | `16pt` shell · `10pt` row · `6pt` pill | `14pt` shell · `8pt` row · `6pt` pill | Concentric corner metrics |

---

## 3. Reference Screens

Inspect all 6 interactive reference states in [`mockups/taper_design_board.html`](../mockups/taper_design_board.html):
1. **Primary Menu Bar Popover** (`340px`) — Active apps, magnetic `100%` unity snap, `150%` amber boost, Mute/Solo, per-app output routing, Auto-Ducking pill.
2. **Pinned Floating Mini-Window** (`264px`) — Slim `NSPanel` with opacity slider and quick-mute dots.
3. **Frontmost-App Volume HUD** (`236px`) — Brief, non-activating overlay showing the app name and volume after `Control + Volume Up/Down` when the shortcut is enabled.
4. **Settings, Open Control & Support** — Surface/theme switches, hotkey badges, inline `config.json` viewer, zero-nag coffee support footer.
5. **Onboarding & Silent-Tap Guard** — First-run `System Audio Recording Only` walkthrough + recovery banner if permission is denied.
6. **Idle State & Live Token Inspector** — `0.0%` CPU idle display when no audio taps are running.
