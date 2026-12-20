# Slap-to-Shush: Animation Direction

Status: direction for re-implementing `app/Sources/TaperApp/ShushAnimations.swift`.
Runtime: **3.8 s** for every style (was 3.4 s). The extra 0.4 s buys a readable 0.7 s hold on the message and a staged exit, so nothing has to vanish under a global fade. Set `ShushOverlay.duration = 3.8`. Remove the global `opacity((duration - t)/0.45)` and replace it with a 0.1 s safety fade (3.7–3.8 s) only.

Reference renders: `shush-<style>-<t>.png` at t = 0.15 / 0.5 / 0.9 / 1.4 / 2.0 / 2.6 / 3.1 on the grey stand-in desktop.

---

## 1. Critique: why it reads "old"

**Shared problems**
- **One value, one hue.** Everything is `#FFFFFF` or a desaturated grey-blue. Nothing is warm and nothing is truly dark. There is no Christmas in it beyond the word.
- **One easing for everything.** Smoothstep (`3x²−2x³`) is used on every property. Nothing anticipates, overshoots, lags or settles, so the motion feels like a 2009 Flash banner.
- **No depth.** All particles are the same crisp dots, on one plane, at one speed. There is no foreground bokeh, no far plane and no parallax.
- **Weak typography and staging.** The subtitle is about 26 pt on a 1512 pt screen, which is roughly 1/60 of the width and reads like a footnote (it is illegible in `snowman-0.9`). The hero word is a default system weight with a generic black drop shadow. There is no rim, no glow and no material.
- **Contrast depends on the background.** White on a 42% black dim turns into mud grey on light UI. White text over the frost vignette almost disappears (`snowman-2.6`).
- **The exits are fades.** Every style ends on an empty, dimmed or grey frame (`*-3.1`). Nothing leaves the frame with intent.

**Snow globe.** There is no globe. Frames 0.15–1.4 show uniform 3–7 pt dots in a squashed ellipse, which reads as static noise. The "shake" is a 26 pt sine jitter that decays in about 0.2 s, so you never see it. The gathered word (`2.0`, `2.6`) is a stipple dither with visible holes, so "Shhh" is only half-legible. The melt (`3.1`) is dots sliding down into a grey haze, behind a subtitle that has not left yet.

**Snowman.** This is clip art: three flat gradient circles, dot eyes, 7 pt straight-line twigs and a rectangle scarf. It fills under 30% of the screen height. The hand moves on a straight line, which is lerp, not an arc, so it clips through the body. The wave is a 2.2 Hz robotic sine. The "shh…" pill is about 170×78 pt, which is tiny. The vignette's 18% black mid-stop makes a dirty grey ring. At `3.1` the snowman is gone but the vignette and caption are still there.

**Avalanche.** The crack is a 4 pt white polyline, invisible on light backgrounds. The wall is a flat vertical gradient with sine bumps that reads as clouds or mountains (`0.5`). From 0.9 to 2.6 the screen is a near-white flat field. That is a blinding flash over dark video, and there is no shading, grain or depth. The "carved" word is flat `#9EB0CC` on `#F7F7F7` (about 2:1 contrast) with a 3 pt offset. That is a label, not a carving. The slide-off is a rigid translate into a grey frame.

---

## 2. Shared art direction

### 2.1 Color script

| Token | Hex | Use |
|---|---|---|
| `night` | `#0B1730` | Scrims, plates, dark outlines, cast shadows |
| `nightMid` | `#1A2F57` | Globe interior, deep shadow |
| `steel` | `#2B3D5C` | Ambient occlusion, inner shadows |
| `shadowSnow` | `#6F86B3` | Core shadow on snow |
| `midSnow` | `#9DB4D6` | Snow half-tone, carved interiors |
| `frost` | `#BFE3FF` | Rim light, glow, Fresnel |
| `snowLit` | `#EEF4FC` | Lit snow surface (never pure white for large areas) |
| `ice` | `#FFFFFF` | Specular highlights, hero type core, small flakes only |
| `ember` | `#FFC56B` | Warm accent: "Merry Christmas", glints, caustics |
| `emberHot` | `#FFE3A3` | Sparkle cores |
| `holly` | `#D7263D` | Scarf, hat, plinth highlight |
| `cranberry` | `#7A0F1D` | Plinth, scarf shadow |
| `carrot` | `#FF8A3D` → `#E2631B` | Nose gradient |
| `coal` | `#1B1F2A` | Eyes, mouth, buttons |

Temperature script: the cold blues own about 85% of the frame, the warm ember and holly accents about 15%. The warm accents always sit next to the message, so the eye lands there.

### 2.2 Value structure: the "two-edge rule"

Every hero element carries **both a dark edge and a light edge**, so it separates from any background:
- Light elements (snow, type, flakes ≥ 4 pt) get a dark contact edge: `night` at 30–40%, 1.5–2.5 pt, or a soft drop shadow (blur 14–18, y +6).
- Dark elements (plates, coal, globe interior) get a light rim: `frost` at 35–60%, 1–3 pt.

**Spotlight scrim** (globe and snowman; the avalanche has its own body): a full-screen radial gradient centred on the hero. Stops are `night` α 0.52 at r = 0, α 0.34 at r = 0.45·max(w,h), and α 0.14 at r = 0.85·max(w,h). Fade it in over 0–0.30 s with cubic-bezier(0.16, 1, 0.3, 1) (easeOutExpo). This replaces the flat 42% black: light UI goes dusky-blue instead of grey, and dark video barely changes.

### 2.3 Typography

- **Hero "Shhh…"**: SF Pro Rounded **Heavy**, size `min(0.135·w, 230)` pt (about 204 pt at 1512 w), tracking −1.5%. Build it in four passes:
  1. Shadow: `night` α 0.55, blur 18, y +8.
  2. Fill: vertical gradient `#FFFFFF` → `#D6E8FF`.
  3. Top inner highlight: the same text clipped and offset −2 pt in `ice`, drawn with `.plusLighter` at α 0.6.
  4. Outer glow: the text in `frost`, blur 22, `.plusLighter` α 0.55.

  Draw each glyph as its own resolved `Text`, with per-glyph x offsets measured once and cached, so glyphs can stagger.
- **Subtitle "toast plate"**: a capsule with fill `night` α 0.78, a 1 pt stroke in `frost` α 0.35, padding 18×10 pt, and an outer shadow (blur 16, α 0.35). Inside it:
  - SF Symbol `speaker.slash.fill` at 22 pt in `frost`.
  - "Merry Christmas" in SF Pro Rounded Semibold at `clamp(0.019·w, 24, 34)` pt (29 pt at 1512 w) in `ember`, tracking +1%.
  - " · <App> muted" in the same font in `ice` α 0.92.

  Plate width is the measured text width plus padding. This plate is the legibility guarantee on any background, and all three styles use it.
- **Entrances**: glyphs stagger 45 ms left→right, starting at scale 0.6, y +24 pt and blur 10, and settle on a spring (response 0.42, damping 0.62). The plate enters 0.35 s after the hero: y +14 → 0, α 0→1, tracking +12% → +1% over 0.45 s, easeOutExpo.
- **Exits**: never just fade. Each style defines its own exit. As a fallback, use a 30 ms glyph stagger with α→0, blur 0→8 and scale 1→1.06 over 0.26 s, cubic-bezier(0.64, 0, 0.78, 0) (easeInQuint).

### 2.4 Easing vocabulary

| Name | Curve |
|---|---|
| `outExpo` | cubic-bezier(0.16, 1, 0.3, 1) |
| `outQuint` | cubic-bezier(0.22, 1, 0.36, 1) |
| `inOutCubic` | cubic-bezier(0.65, 0, 0.35, 1) |
| `inQuint` | cubic-bezier(0.64, 0, 0.78, 0) |
| `gravity` | cubic-bezier(0.55, 0, 1, 0.45) |
| `backIn` (anticipation) | cubic-bezier(0.36, 0, 0.66, −0.56) |
| `outBack` | cubic-bezier(0.34, 1.56, 0.64, 1) |

**Springs** must stay pure functions of t. Use the underdamped closed form `x(τ) = 1 − e^(−ζωτ)·(cos ω_d τ + (ζω/ω_d) sin ω_d τ)`, where ω = 2π/response, ζ = damping, ω_d = ω√(1−ζ²), and τ = t − start (clamped at ≥ 0).

**Camera shake** applies to the overlay's own layers only:
- Formula: `A·env(t)·(0.6 sin(2π·23t + φ1) + 0.4 sin(2π·31t + φ2))` on x, and the same on y with new phases.
- Envelope: `env = e^(−(t−t0)/τ)`.
- Parallax: multiply by 0.5 for the far plane, 1.0 for mid and 1.8 for foreground.

### 2.5 Depth planes (particles)

| Plane | Size | α | Speed ×. | Look |
|---|---|---|---|---|
| Far | 1.0–2.2 pt | 0.30–0.50 | 0.5 | Plain dots, one batched `Path`, one fill |
| Mid (hero) | 2.5–5.5 pt | 0.85–1.0 | 1.0 | 85% soft discs (radial gradient `ice` → clear at 100%, core 55%). 15% `snowflake` SF Symbol at 7–12 pt, rotating 20–60°/s. Dark edge: 0.5 pt `night` α 0.25 halo on discs ≥ 4 pt |
| Foreground bokeh | 18–44 pt | 0.14–0.26 | 1.8 | Radial-gradient discs (`ice` α → 0). Fake defocus, no blur filter |

- **Twinkle** (mid plane): α × (0.78 + 0.22·sin(2π·f·t + φ)), with f = 1.2–2.8 Hz.
- **Glints**: 3% of mid flakes flash as a 4-point `sparkle` in `emberHot` with `.plusLighter`. Each flash lasts 0.12 s and is scheduled by hash.
- **Sway**: x += a·sin(2π·f·t + φ), with a = 8–18 pt and f = 0.3–0.7 Hz. Swirls use cheap curl noise: two crossed sines, e.g. `dx = A sin(y·k + t·s)`, `dy = A cos(x·k − t·s)`, with A = 10–16 pt, k = 0.012/pt, s = 1.1.

### 2.6 Performance rules (call-outs)

- **Batch particles.** Group particles by plane and α into 4 alpha buckets. Build one `Path` per bucket and do one fill. Never call `drawLayer` per particle, and never fill per particle except bokeh (≤ 20).
- **Resolve once.** Call `ctx.resolve` / `resolveSymbol` once per frame, outside the loops. Cache glyph offsets and letter target points in statics.
- **Blur layers are expensive.** Allow at most 2 per frame, and give each a bounded rect (word bbox + 40 pt), never full-screen, except where this document says so. The flake budget for each style is listed with that style and stays ≤ 1,500.
- **Drag and ballistics stay analytic.** With drag: `x = x0 + v0/k·(1 − e^(−k·τ))`. Under gravity: `y = y0 + v0·τ + ½gτ²`.

### 2.7 Reduce Motion (all styles)

No translation, shake, swirl or falling particles. Build it from a single cross-dissolve:
- 0–0.35 s: the scrim and a **static settled key pose** fade in. The key poses are the globe with the solid word, the snowman holding finger to lips with the word beside him, and a 70%-height carved snow bank (not the full screen) with the word.
- 0.35–2.6 s: hold.
- 2.6–3.2 s: fade out with inOutCubic.

Static glints are allowed as α-only twinkle at most 1 Hz. Total 3.2 s. Click-through is unchanged (`allowsHitTesting(false)`).

---

## 3. Styles

### 3.1 Snow Globe: "Shake the Globe"

**Concept.** Draw an actual snow globe, centred. The slap jolts it, the snow bed erupts, swirls, gathers into "Shhh…" inside the glass, then melts. The globe interior is dark navy glass, so the white snow always has a dark ground, whatever the desktop shows.

**Build**

Sizes are for 1512×982:
- **Sphere.** Diameter D = min(0.70h, 0.46w) ≈ 687 pt. Centre at (w/2, 0.44h).
- **Interior.** Radial gradient centred (−0.2R, −0.25R): `#2A4C7F` → `nightMid` at 0.7R → `night` at R, overall α 0.86. Clip all interior particles to the sphere path.
- **Glass.**
  - Fresnel ring: radial gradient, clear at 0.80R → `frost` α 0.38 at R.
  - Rim stroke: 2.5 pt `ice` α 0.45, plus a 1.5 pt `night` α 0.4 outer edge (the two-edge rule).
  - Specular crescent: an ellipse 0.55R×0.2R rotated −32° at (−0.38R, −0.52R), filled with a linear gradient `ice` 0.6 → 0, `.plusLighter`.
  - Secondary small specular: a 0.08R ellipse at the lower right.
- **Plinth.**
  - Shape: a trapezoid with top width 0.86D, bottom width 0.98D and height 0.15D, overlapping the sphere bottom by 0.04D.
  - Fill: `holly` → `cranberry` vertical gradient.
  - Gold band: 5 pt, `#E8B45A` → `#FFD98A`, along the top edge.
  - Bottom shadow: 1.5 pt `night` α 0.5.
  - Contact shadow: an ellipse 1.1D×0.08D below the plinth, radial `#000` α 0.35 → 0.
- **Warm caustic.** An arc inside the sphere bottom, `ember` α 0.22, 0.6R wide.
- **Snow bed.** A sphere-clipped band at the bottom, 0.20R tall, `snowLit` → `midSnow`.
- **Subtitle.** The toast plate sits **on the plinth front** (centred, y = plinth mid), overriding the 2.2 plate placement. If it is wider than the plinth, let it overhang. That is fine.

**Particles**

| Emitter | Count | Spec |
|---|---|---|
| Gather flakes (mid) | 900 | Letter targets from `LetterPoints` at hero size 0.62·D/5 per glyph (~140 pt, about 460 pt word width), step tuned for ~900 points; if fewer points, wrap the target index. Size 2.5–4.5 pt. |
| Interior far | 180 | Size 1–2 pt, α 0.4, never gather; drift with swirl at 0.5×, fall at 30 pt/s after 2.0 s |
| Ambient fall (hold) | 110 | 2–3.5 pt, 35–60 pt/s, sway 10 pt @ 0.5 Hz, spawn from 2.05 s |
| Exterior bokeh | 10 | 20–44 pt around the globe, parallax 1.8×, α 0.16 |
| Letter glints | 14 | `sparkle` 10–18 pt, `emberHot`, each lives 0.35 s (scale 0→1→0 with outBack, rotation 45°), random start times in 2.1–2.9 s |
| Melt drops | 22 | See melt beat |

Total ≈ 1,240. Blur layers: the solidify layer (word bbox) and the melt goo layer (word bbox + 160 pt down). They never overlap in time by more than 0.1 s.

**Beat sheet**

| t (s) | Beat | What animates | Easing | Principle |
|---|---|---|---|---|
| 0.00–0.30 | Arrive | Scrim in. Globe and plinth scale 0.72→1 about the plinth base, α 0→1 over 0.12 s. | Spring response 0.42, damping 0.58 | Squash & stretch: during the rise scaleY leads scaleX by 0.04 |
| 0.00–0.60 | Slap jolt | Globe x/y shake A = 16 pt, τ = 0.16. Plus rotation wobble about the base, ±5° × spring(response 0.5, damping 0.35). Interior particles use the same shake with a 60 ms lag at 1.5× amplitude, so the snow sloshes. | Decaying noise | Overlapping action |
| 0.05–0.55 | Eruption | Bed height 0.20R → 0.05R (outExpo, 0.25 s). Gather and far flakes launch from the bed: angle −90° ± 55°, v0 = 420–950 pt/s, drag k = 3.4/s. | Analytic drag | Arcs |
| 0.40–1.30 | Swirl | Polar orbit: θ = θ0 + Ω(1 − e^(−(t−0.4)/0.55)), Ω = 3.5–6 rad. r eases toward 0.25–0.85R. Curl noise A = 14 pt. Flakes stay clipped inside the glass. | outQuint on r | Secondary motion |
| 1.25–1.45 | Inhale | Every gather flake's r × 1.07 and tumble speed × 0.4. | backIn | Anticipation |
| 1.45–2.05 | Gather | Each flake flies to its letter target on a quadratic arc. The control point is at the midpoint plus a perpendicular offset of 0.35·distance, sign from the hash. Per-flake delay = 0.20 × normalised target x, so the word builds left→right. Each flight lasts 0.42 s. | outQuint | Arcs, staging |
| 1.95–2.25 | Solidify | Behind the flakes, the hero text fades in on a blur layer, radius 14→0, α 0→1. Flake α drops to 0.45 and they keep twinkling: a dotted word becomes crisp lettering with sparkle texture. At 2.05 the word pulses scale 1→1.035→1 (spring response 0.3, damping 0.5) and the glow α goes 0.55→0.9→0.55. | outExpo | Hold-frame accent |
| 1.75–2.20 | Plaque | Toast plate entrance (§2.3). | outExpo | Staging |
| 2.20–2.95 | Hold | Ambient fall, letter glints, slow specular drift on the glass (crescent x +6 pt). | Linear | Readable hold, 0.75 s |
| 2.95–3.45 | Melt | Word layer: text + 22 drip capsules (2.5–6 pt wide) anchored at hash-chosen letter-bottom points. Drip length 0→40–150 pt on inQuint, staggered 0–0.15 s. Layer filters `.blur(5)` + `.alphaThreshold(min: 0.5, color: ice)`, which gives the gooey merge. Fill tint shifts to `frost`. Word y +24 pt. Flakes detach under gravity g = 900 pt/s². | inQuint | Follow-through |
| 3.20–3.45 | Plate out | Plate exit, α and y +10. | inQuint | |
| 3.30–3.75 | Globe out | Anticipation squash: scaleY 0.96, scaleX 1.03 at 3.30–3.38. Then the globe scales 1→0.86 with blur 0→10 and α→0 by 3.72. Scrim α→0 over 3.40–3.80. | backIn then inQuint | Anticipation, clean exit |

**Acceptance checklist**
- **0.15:** A globe with a dark interior is clearly visible, mid-jolt (offset or tilted at least 3°). Flakes are bursting upward from the bed. The scrim is visibly dusky-blue.
- **0.5:** The snow fills the upper globe in a fan. No flake is outside the glass. Bokeh is visible outside.
- **0.9:** A visible vortex: flakes form spiral arms, not a uniform ellipse. There are at least 2 visible flake sizes plus `snowflake` symbols.
- **1.4:** The swirl is expanded (the inhale) and the globe is at rest.
- **2.0:** "Shhh" is mostly assembled. The left glyphs are solid and the right ones are still in flight.
- **2.6:** A crisp, solid, glowing word with sparkle texture. Gold glints are visible. The plate on the plinth reads "Merry Christmas · <App> muted" legibly at 100% zoom.
- **3.1:** Gooey drips under the letters (merged, not dotted). The plate is still visible.
- **3.5:** The globe is shrinking or blurring and the word is gone.
- **3.8:** Fully transparent.

---

### 3.2 Snowman: "Peek-a-Shh"

**Concept.** A character piece with real appeal. A big, shaded snowman pops up from a snow drift in the right third, faces left, and shushes. The word is **breathed out** of his mouth as frosty breath that resolves into the hero type in the left-centre. Then he winks, waves and ducks back down. Frost crystals grow in from the corners.

**Build**

Sizes are for 1512×982:
- **Snowman.**
  - Height H_s = 0.62h ≈ 610 pt, anchored at x = 0.70w. The base is hidden in the drift.
  - Radii: bottom 0.19H_s, middle 0.14H_s, head 0.105H_s. Each ball overlaps the next by 0.18 of its radius.
  - Ball shading (top-left key light):
    - Base radial gradient centred (−0.35r, −0.4r): `#FFFFFF` → `snowLit` 0.55r → `#B9CCE6` at 1.05r.
    - Core shadow: radial at (+0.45r, +0.5r), `shadowSnow` α 0.35, `.multiply`.
    - Rim: a 3 pt `frost` α 0.6 stroke masked to the right 120° arc.
    - Outline: 2 pt `night` α 0.28.
    - Ambient occlusion at each junction: an ellipse 1.2r×0.25r, radial `steel` α 0.4 → 0.
- **Face.**
  - Coal eyes: ellipses 11×14 pt with 3 pt `ice` catchlights at the upper-left.
  - Brows: arcs, 4 pt, `coal`.
  - Mouth: 5 coal dots on a smile arc that **purse into a 3-dot "o"** for the shush.
  - Blush: 26 pt radial `#FF8FA3` α 0.35.
  - Carrot: a tapered quad path 58 pt long, pointing left, with the `carrot` gradient and 3 ridge strokes in `#C4501A`.
- **Wardrobe.**
  - Beanie: `holly` dome with a ribbed band (vertical `cranberry` strokes every 7 pt) and a pompom (r 18, shaded like a ball).
  - Scarf: `holly`, with 2 `ice` α 0.8 knit stripes, plus a hanging tail.
  - Tail and pompom are pendulums driven by the body's acceleration: lag 0.10 s, spring response 0.5, damping 0.35.
- **Arms.**
  - Two-bone twigs: upper 70 pt, fore 62 pt. Tapered paths 9→3 pt in `#5A3A22` with a `#8A6142` highlight side.
  - The hand is a 3-prong fork. The "finger" is the middle prong, 26 pt.
  - Animate shoulder and elbow angles (forward kinematics), so motion arcs naturally.
- **Drift.** A full-width bank at the bottom, 90 pt tall, with a wavy top (2 sines, A 14/6 pt).
  - Fill: `snowLit` → `#D3E0F2`.
  - Top edge: 1.5 pt `night` α 0.22 outline, plus a cast shadow above it on the screen: linear `night` α 0.18 → 0 over 30 pt.
- **Frost corners.**
  - Per corner: one batched branching path, 4 levels, 34 segments, segment length 40→12 pt, branch angle ±28–42° by hash.
  - Stroke: `ice` α 0.75, width 1.6 pt, plus a parallel `frost` α 0.5 at width 4 underneath.
  - Reveal with `trimmedPath(from: 0, to: p)`.
  - Under the crystals: a corner radial `#DCEFFF` α 0.45 → 0 at 0.28·diagonal.
  - Scrim: spotlight centred on the hero text (0.36w, 0.40h).
- **Text layout.** The hero is centred at (0.36w, 0.40h). The plate sits 0.11h below it.

**Particles**

| Emitter | Count | Spec |
|---|---|---|
| Snowfall far | 300 | 1–2.2 pt, 25–45 pt/s, α 0.4, sway 6 pt |
| Snowfall mid | 220 | 2.5–5.5 pt, 60–110 pt/s, sway 14 pt @ 0.4–0.8 Hz, twinkle |
| Bokeh | 12 | 18–42 pt, 150–220 pt/s, α 0.18 |
| Breath plume | 90 | Spawn 1.20–1.55 s at the mouth. Direction −160° ± 18° (up-left). v0 280–520 pt/s, drag 2.6/s, curl A 12 pt. Size-over-life 3→14 pt (outQuint). α-over-life 0→0.7 (first 15%) → 0. Lifetime 0.7–1.0 s. Colour `frost`. |
| Pop-up puff | 50 | At 0.35 s, from the drift top at the snowman's x ± 90 pt. Upward v0 200–420 pt/s, g = 1200, 2–6 pt, life 0.5 s |
| Exit puff | 60 | Same as pop-up, at 3.30 s |

Total ≈ 730. Blur layers: hero glyph entrance blur (bbox).

**Beat sheet**

| t (s) | Beat | What animates | Easing | Principle |
|---|---|---|---|---|
| 0.00–0.35 | Frost snap | Scrim in. Corner tints α in. Crystal trim 0→0.55. | outExpo | Staging: frame first |
| 0.10–0.30 | Peek | The drift rises 0→90 pt (outExpo, 0.25 s). The pompom pokes up 40 pt above the drift and holds 0.08 s. | outBack | Anticipation |
| 0.30–0.75 | Pop up | Body y via spring (response 0.45, damping 0.68). Stretch scaleY 1.12 / scaleX 0.92 while the velocity is positive. Landing squash at ~0.62: 0.90 / 1.08, settled by spring (response 0.32, damping 0.5) with the pivot at the base. Head lags 50 ms. Pompom and scarf lag 100 ms. Pop-up puff. | Spring | Squash & stretch, overlap |
| 0.75–0.95 | Notice | Eyes dart toward the camera (pupils +4 pt, 0.08 s). Blink at 0.84–0.89 (lids close fully, 2 frames held). Brows up 5 pt. | outQuint | Appeal, hold |
| 0.95–1.05 | Wind-up | The left (camera-side) shoulder pulls back +10° and the body leans back 2°. | backIn | Anticipation |
| 1.05–1.35 | Shush | The shoulder swings on an arc to finger-at-lips (shoulder −115°, elbow +95°). Spring response 0.38, damping 0.72. The elbow trails the shoulder by 40 ms. The head tilts 6° toward the camera, the body leans forward 4°, the mouth purses, and the eyes become half-lidded and knowing. | Spring | Arcs, follow-through |
| 1.20–1.85 | Breath to word | Breath plume. Glyphs emerge from the mouth one at a time, 55 ms stagger. Each travels a quadratic arc (control point 120 pt above the midpoint) with scale 0.15→1, blur 10→0, position spring (response 0.5, damping 0.68). Glow pulse when the last glyph lands. | Spring | Arcs, staging |
| 1.65–2.10 | Plate | Toast plate entrance (§2.3). | outExpo | |
| 2.10–2.60 | Hold | Breathing: body scaleY 1 ± 0.012 at 0.6 Hz. Hero floats ±3 pt at 0.5 Hz. Crystal trim 0.55→1 (linear). Blink at 2.42. | Sine | Readable hold, 0.5 s with the word fully in from 1.85 |
| 2.55–3.10 | Wink + wave | The arm drops from the lips (0.12 s, inQuint), then waves: shoulder −70° + 24°·sin(2π·2.4·τ), with the elbow following the same sine phase-lagged 0.07 s at 1.4× amplitude. The right eye winks 2.62–2.80 (squash the lid, cheek up 3 pt). The head counter-tilts 4°. | Sine, spring in/out | Follow-through, appeal |
| 2.85–3.15 | Word out | The glyphs are blown back toward him and away: each moves x +90, y −20, blur→8, α→0, 30 ms stagger, 0.26 s. The plate fades and drops 10 pt. | inQuint | |
| 3.15–3.55 | Duck | Crouch squash 0.92 / 1.05 (3.15–3.25, backIn), then drop out of frame by H_s + 40 pt with stretch 1.08 (3.25–3.55, inQuint). Exit puff at 3.30. The drift lowers 90→0 (3.35–3.65). | backIn → inQuint | Anticipation, exit |
| 3.30–3.80 | Thaw | Crystal trim 1→0, corner tints α→0, scrim α→0. | inOutCubic | Clean end |

**Acceptance checklist**
- **0.15:** Frost is visible in all four corners (crystal strokes, not just a gradient). The drift is rising. The pompom is peeking. No snowman body yet.
- **0.5:** The snowman is mid-rise and visibly stretched (taller than its rest proportions). The puff particles are airborne.
- **0.9:** The snowman is at rest, about 60% of screen height, with three-tone shading, rim light, a hat and a scarf. Eyes closed or blinking.
- **1.4:** The finger twig is at the lips. The head is tilted and the mouth pursed. A breath plume is leaving the mouth. 1–3 glyphs are in flight between the mouth and the left-centre.
- **2.0:** The full "Shhh…" is crisp and glowing in the left-centre. The plate is entering below it.
- **2.6:** One eye is winking. The arm is up and waving. Word and plate are fully legible. The scrim gives a dark ground behind the text on the grey stand-in.
- **3.1:** The glyphs are dispersing, blurred and drifting right. The snowman is still up, the arm down.
- **3.5:** The snowman is mostly below the frame, stretched. The exit puff is visible. The frost is receding.
- **3.8:** Fully transparent.

---

### 3.3 Avalanche: "Buried in Snow"

**Concept.** Keep the premise: a crack, a burial, a carved word, a slide-off. Every surface gets mass and shading, so the screen never becomes a flat white flash.
- The snow body is a shaded, textured, lit volume at roughly 90% luminance, not 100%.
- The leading front is a churning, multi-layer billow with a cast shadow onto the screen.
- The word is genuinely **carved**: an inset with an inner shadow and a lit lower lip.

**Build**
- **Snow body.**
  - Fill: vertical gradient `snowLit` (top) → `#D6E2F3` (0.7h) → `#C3D3EB` (bottom).
  - Grain: 420 static dots, 1–2 pt, half `ice` α 0.7 and half `midSnow` α 0.35, two batched paths, scrolling with the body.
- **Front edge.** A row of 18 lobes (circles), r 70–130 pt, spaced across w with ±20 pt jitter. Each lobe:
  - Base fill `snowLit`.
  - Radial highlight at the upper-left (`ice` α 0.8 → 0 at 0.6r).
  - Underside shadow: radial at (0, +0.55r), `shadowSnow` α 0.45, `.multiply`.
  - 1.5 pt `night` α 0.2 rim on its lower half.
  - Churn: the centre offset rolls on a circle of 16 pt at 1.8–2.6 Hz, and r breathes ×(1 ± 0.10) at 1.3 Hz.
- **Back layer.** A second lobe row in `midSnow`, 0.6× parallax, trailing 0.12 s. It gives depth behind the front.
- **Cast shadow.** Below the front, a linear gradient `night` α 0.30 → 0 over 46 pt. This separates the snow from white UI.

**Particles**

| Emitter | Count | Spec |
|---|---|---|
| Crack dust | 40 | 0.30–0.55 s from crack points. v0 down 30–90 pt/s, g = 600, 1–2.5 pt, `midSnow`/`ice` |
| Powder puffs | 36 | Ahead of the front by 0–110 pt. r 60–160 pt, radial `ice` α 0.65 → 0, plus a 10% `frost` tint. Drawn in **one blur layer (radius 10) bounded to the band** front ± 200 pt (not full-screen). Each puff rolls forward 1.2× the front speed and expands ×1.3 over 0.5 s. |
| Chunks | 240 | Ejected from the front at 0.45–1.25 s, spawn rate ~300/s. Direction 90° ± 35° (down/forward). v0 220–520 pt/s, g = 1400. Size 4–16 pt, two-tone (body `#DCE6F5`, top-left highlight `ice`, 1 pt `steel` α 0.3 edge). Lifetime 0.55 s. Size-over-life 1→0.6. |
| Settle haze | 120 | 1.25–2.2 s. Drift up −10 to −35 pt/s with curl A 16 pt. 2–5 pt, α 0.5 → 0 |
| Surface snowfall | 150 | Mid plane, from 1.4 s, 50–80 pt/s |
| Glints | 40 | Over the surface, `sparkle` 8–14 pt, 70% `ice` and 30% `emberHot`, 0.15 s flashes in 1.5–2.8 s |
| Carve chips | 60 | 12 per glyph at the carve head. v0 240–420 pt/s up-right (−60° ± 25°), g = 1500, 2–5 pt, life 0.45 s |
| Slide curtain | 160 | 2.85–3.6 s, released along the departing top edge. Fall 120–300 pt/s, sway 10 pt, α 0.8 → 0 over 0.6 s |

Peak simultaneous count stays ≤ 1,100. Blur layers: the powder band layer, plus the carve inner-shadow layer (word bbox).

**Carved word** (hero size and font per §2.3, centred at (w/2, 0.44h)):
1. **Top rim**: the text in `steel` α 0.55 at offset y −2 pt, drawn behind.
2. **Lower lip**: the text in `ice` at offset y +3 pt, drawn behind.
3. **Interior**: the text filled with a vertical gradient `shadowSnow` (top) → `midSnow` (bottom).
4. **Inner shadow**: `clipToLayer` with the text, then draw the text inverted (a big rect minus the text) in `steel` α 0.6, offset y +6, blur 6.

Target contrast: interior versus surface ≥ 3:1. The plate sits 0.12h below and **drops in like a tag stuck into the snow**: y −24 → 0, spring response 0.4, damping 0.55, with a tiny settle-dust puff (12 particles).

**Beat sheet**

| t (s) | Beat | What animates | Easing | Principle |
|---|---|---|---|---|
| 0.00–0.08 | Impact | All layers jolt +10 pt y (spring response 0.25, damping 0.4). The top ledge (a 0–56 pt snow cornice band, same shading as the body) fades in over 0.06 s. | Spring | Impact |
| 0.00–0.30 | Fracture | The crack runs from x = w/2 outward at 4,500 pt/s. It is a jagged polyline at y ≈ 64 ± 14 pt: segments 18–34 pt, angle jitter ±35°, plus 8 branches of 20–80 pt. Stroke `night` α 0.75 at 3 pt, a 1.5 pt `ice` line 2 pt below it, and `frost` glow (blur 6, `.plusLighter`, bounded to a 120 pt-tall band). | outQuint (trim) | Staging, two-edge read |
| 0.30–0.45 | Lurch & hesitate | The ledge drops 14 pt (0.30–0.37, outQuint), holds 0.08 s, crack dust falls. Micro-shake A 3 pt. | outQuint, hold | Anticipation |
| 0.45–1.25 | Cascade | Front y: 70 → h + 160 on `gravity` (cubic-bezier 0.55, 0, 1, 0.45) over 0.8 s. The body fills above the front. Lobes churn, puffs lead, chunks spray. Shake A 9 pt, envelope proportional to front velocity, peaking near 1.05 s. | gravity | Weight, secondary motion |
| 1.25–1.45 | Settle | The whole mass bounces: y +16 → 0 (spring response 0.3, damping 0.5). Shake decays τ 0.18. Settle haze rises. | Spring | Follow-through |
| 1.35–1.85 | Carve | Each glyph is revealed by a left→right wipe mask, 70 ms stagger, 0.22 s each, outQuint. A 3 pt `ice` highlight sweeps the carve head. Chips spray from the head. | outQuint | Overlap, staging |
| 1.80–2.10 | Tag | The plate drops in (spring) with settle dust. | Spring | |
| 2.00–2.60 | Sheen | A diagonal light band (−20°, 260 pt wide, linear `ice` 0 → 0.18 → 0, `.plusLighter`) crosses the surface from left to right. It catches the carved lower lips. Glints twinkle. | inOutCubic | Hold with life |
| 2.70–2.85 | Creak | The mass lurches up −6 pt (backIn). A new crack runs along y = 0.18h (same renderer, 0.12 s). Micro-shake 2 pt. | backIn | Anticipation |
| 2.85–3.55 | Slide off | The mass splits into 3 horizontal slabs at the crack lines, y = 0.18h and 0.62h. Each translates down h + 220 on `gravity` over 0.65 s with delays bottom 0 / mid 40 ms / top 80 ms, and rotates ±1.2° (hash sign). The word and plate ride the middle slab. A 30 pt `night` α 0.25 shadow gradient appears under each slab's lower edge. The curtain falls from the top slab edge. | gravity | Shear, overlap |
| 3.40–3.80 | Clear | The curtain and stray flakes fade out. | inOutCubic | Clean end |

**Acceptance checklist**
- **0.15:** A dark-and-light crack is visible across the top, about 60% of the width, still propagating. The ledge is visible above it. The rest of the screen is untouched.
- **0.5:** The crack is complete, the ledge has dropped, dust is falling, and the front is just starting (≤ 15% of the height).
- **0.9:** The front is at about 50–60% of the height: shaded lobes with blue undersides, powder puffs ahead, chunks flying, a cast shadow under the front. The body above shows grain, not flat white.
- **1.4:** The screen is fully buried. The surface is visibly graded top→bottom (not one value). The haze is rising. The first glyph or two are being carved, with chips.
- **2.0:** "Shhh…" is fully carved: inset with a dark top rim, a lit lower lip and a shadowed interior, contrast ≥ 3:1. The plate is landing.
- **2.6:** The sheen band is crossing the right half. Glints are visible. Everything is legible.
- **3.1:** Three slabs are sliding at visibly different offsets. Desktop shows at the top. A powder curtain trails the top slab.
- **3.5:** Only the top slab's tail and the curtain remain.
- **3.8:** Fully transparent.

---

## Review round 1

Reviewed from the light and dark contact sheets at t = 0.15 … 3.8. Notes are in priority order. Numbers refer to 1512×982 pt.

### Snow globe: CHANGES (minor)

The staging, the swirl at 0.9 and 1.4, the solidify at 2.6 and the exit at 3.5 all land. Three things remain: the impact has no punch, the plinth reads as a flat ribbon, and the melt eats the ellipsis.

1. **The eruption is late and soft.** At 0.15 every flake is still sitting in the bed.
   - Start the launch at **t = 0.02**, with per-flake delay 0–0.05 s (hash).
   - Raise v0 to **650–1,300 pt/s** and keep drag at k = 3.4/s.
   - Target at t = 0.15: ≥ 60% of flakes are more than 0.45R above the bed, forming a fan-shaped plume (±55°).
   - Collapse the bed height 0.20R → 0.05R by 0.12 s (outExpo), not 0.25 s.
2. **The slap does not read.** Make the impact visible:
   - Impact squash about the plinth base: scaleX 1.06 / scaleY 0.94 at 0.00–0.05, recovering with spring(response 0.3, damping 0.45).
   - Translational shake A 16 → **26 pt**, τ 0.16 → 0.20.
   - Rotation wobble ±5° → **±8°**.
   - Glass flash: rim stroke α 0.45 → 0.95 → 0.45 over 0–0.15, and the specular crescent shifts +10 pt against the shake direction, lagging 40 ms (secondary motion).
3. **The plinth reads as a red banner.** Give it volume:
   - Add a **top face**: an ellipse 0.86D × 0.10D, lighter `#E0485C` → `holly`, whose back edge sits behind the sphere.
   - Make the front-face top edge follow that ellipse's front arc. It must be convex toward the viewer, not concave as now.
   - Add a 2 pt `#FFD98A` specular line on the gold band at the front-centre.
   - Add a darker `cranberry` α 0.6 band on the bottom 25% of the front face.
4. **Collar.** Add a 0.06D-tall dark ring (`night` α 0.7 with a `frost` α 0.3 top rim) where the sphere meets the plinth. Today the glass just intersects the red shape.
5. **The melt eats the ellipsis.** At 3.1 the "…" reads as ",..". Exclude the ellipsis glyph from drip anchors, and let its dots only drop 10 pt and fade.
6. **Interior depth.** The far-plane flakes at 0.5 and 0.9 are too sparse to see. Raise the far plane's α to 0.55 and its count 180 → 240, and give it a 0.5× parallax offset against the shake.

### Snowman: CHANGES (minor)

This is the strongest of the three. The character appeal, the wink at 2.6 and the duck at 3.5 are on target. Fix the exit artefact and the layout collision.

1. **Bug: the plate text distorts on exit (3.1).** It reads "Merry Chr**j**stmas · Google Chrome m**y**ted": the per-glyph blur and offset is being applied to the subtitle. The plate must exit as **one rigid unit**: α 1 → 0, y +10 pt, 0.22 s, inQuint, no blur and no per-glyph offsets. Only the hero glyphs disperse.
2. **The hero collides with the snowman (2.0, 2.6).** The trailing "…" touches the breath plume and the hat brim. Add a layout constraint: the hero's right edge ≤ snowmanX − 1.6·headR − 48 pt. Resolve it by shifting the hero centre left, to a minimum of 0.30w, and only then scale the font down, to a minimum of 0.11·w.
3. **The rest pose is wrong.** At 0.5 and 0.9 the camera-side arm is raised above the shoulder, so it reads as waving before the shush.
   - Rest pose is **shoulder −25° below horizontal, elbow +15°**, for both arms.
   - Only the wave beat (2.55+) lifts above horizontal.
   - During the pop-up, the arms trail the body by 80 ms and flop down with spring(response 0.4, damping 0.45). That is follow-through, not a pose.
4. **The breath plume lingers.** It is still dense at 2.0. Cap the plume lifetime so the last particle is dead by **1.90**, and taper α-over-life to 0 by 85% of life.
5. **The hero exit direction.** At 3.1 the glyphs blur in place. Per spec they must travel: x **−110 pt** (away from him, leftward), y −30 pt, rotation ±6° (hash), with the 30 ms stagger running right→left. The glyph nearest his mouth goes first, as if he blew them away.
6. **Scale.** The snowman measures about 0.48h above the drift. The target is H_s = 0.62h. Grow all radii by ×1.25 and keep the base buried 0.10·H_s into the drift.
7. **The scrim on light backgrounds.** The spotlight centre is visibly darker than the corners, which reads as a smudge over light UI. Drop the r = 0 stop α 0.52 → **0.44**, and centre the scrim on the hero (it currently looks screen-centred).

### Avalanche: CHANGES (major)

The crack (0.15, 0.5), the carved type (2.0) and the plate all work. The front and the slide-off still break the illusion.

1. **The front reads as glossy bubbles (0.9).** The thin curved rim strokes inside each lobe are spec highlights on glass. Remove them entirely.
   - **Merge the lobes into one silhouette**: union all lobes into a single path. Shade that path with one vertical gradient spanning front − 220 pt → front: `snowLit` → `#C9D8EE` → `shadowSnow` α 0.9 at the lip.
   - Per-lobe highlight: a soft radial only, `ice` α **0.30**, r = 0.55r, offset (−0.3r, −0.35r). No hard edge, no stroke.
2. **Make it cauliflower, not a bead row.**
   - Add 26 sub-lobes (r 22–48 pt) along the upper contour of the main lobes, and 14 lead lobes (r 50–90) that protrude 30–80 pt ahead of the mean front.
   - Front y per lobe varies by ±40 pt (hash), so the front edge is ragged, not a straight line.
   - Churn: a lobe's radius breathes ×(1 ± 0.10), but its centre also rolls *forward-and-down*: the circular path of 16 pt plus a 22 pt/s downward slip that is reset by hash. This makes it boil.
3. **Powder must veil the lip.** Draw the powder puffs **after** the lobes, centred on the lip at y = front − 20 … front + 140, α 0.55, blur 14 (band layer). At least 50% of the lobes' lower edges must be softened by powder. Today the puffs sit behind the lobes and are invisible.
4. **Chunks read as sugar cubes.** The 1 pt blue outline makes them geometric.
   - Drop the outline. Use irregular blobs (4–6 point quads with randomised radii 0.7–1.0) in two tones.
   - Add motion streaking: stretch along velocity by length = |v| × 0.018 s (capped at 3× size).
5. **The slab gaps are heavy black bands (3.1)** on the dark desktop. Each gap is 30–40 pt of raw desktop with flat, unlit edges. Fix:
   - Cap the slab separation: delays 0 / 25 / 50 ms (not 0 / 40 / 80), so the gaps stay ≤ **14 pt** for the first 0.25 s.
   - Give each slab edge thickness: the **top lip** is a 6 pt `snowLit` band with a 1.5 pt `ice` highlight. The **underside** is an 18 pt gradient `shadowSnow` → `steel` α 0.8, so the slab looks like a thick block.
   - Fill each gap with 40 falling powder particles (2–5 pt, α 0.7) plus a 10 pt blur puff strip `ice` α 0.35. A gap must read as snow crumbling, not as a hole.
   - Open the crack as a dark hairline first (2 pt `steel`, 2.70–2.85), then widen.
6. **The sheen at 2.6 reads as a lens glitch.** It is a hard bright wedge at the right edge.
   - Make it a soft band: 260 → **420 pt** wide, peak α 0.18 → **0.12**, and gradient stops 0 / 0.5 / 1 with no hard edge. Clip it to the snow body.
   - Start it so its centre is on-screen by 2.05. It currently crosses mostly off-screen.
7. **The settled surface is too flat (1.4–2.6).** The grain is invisible at 100%.
   - Grain: raise the `midSnow` dots to α 0.5 and size 1.5–2.5 pt. Add 6 large, low-contrast drift undulations: horizontal sine bands of `shadowSnow` α 0.06, 80–140 pt tall, wavelength 600–900 pt. This gives the snowfield form.
   - Add a 24 pt `shadowSnow` α 0.25 → 0 ambient-occlusion band along the top edge of the screen, so the bank has a top on dark backgrounds.
8. **The ledge at 0.15 and 0.5 is beads.** The cornice band uses the same bubble lobes as the front. Apply notes 1–2 at scale ×0.4, and add a 3 pt overhang lip with a `steel` α 0.5 underside.
