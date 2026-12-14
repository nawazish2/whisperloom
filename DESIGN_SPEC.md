# Whisperloom Design Specification (macOS 26 Liquid Glass)

> Single source of truth for design tokens, spacing, typography, motion, accessibility modes, and every pill state. Every UI screen and component must conform to these tokens.

---

## 1. Visual Principles

1. **System-first macOS 26 Liquid Glass.** Use native system controls, `glassEffect`, and `GlassEffectContainer` for floating chrome and pill controls. Never stack glass on glass. Keep large reading and editing areas solid/content-first for legibility on light, dark, busy, and tinted wallpapers.
2. **Restrained system palette.** Driven strictly by `Color.accentColor` and semantic macOS system inks (`.primary`, `.secondary`, `.tertiary`). No decorative gradients, neon accents, or artificial glow halos.
3. **8-pt spatial grid.** All padding, gaps, and dimensions snap to multiples of `4pt` / `8pt` (`4, 8, 12, 16, 24, 32, 40`).
4. **Concentric corner geometry.** Outer container radius minus padding equals inner radius (`R_inner = R_outer - inset`). Standard radii: `8pt` (controls/keycaps), `12pt` (rows/cards), `16pt` (containers), `Capsule` (pill HUD).
5. **Never steal focus, never fail silently.** The HUD `NSPanel` is pre-created at launch (`canBecomeKey == false`, `canBecomeMain == false`), shown in `< 100 ms` (target `< 20 ms`), and works across full-screen Spaces and multiple displays.

---

## 2. Typography Scale (SF Pro)

| Token | Font | Usage |
| :--- | :--- | :--- |
| `titleLarge` | `.system(size: 24, weight: .semibold)` | View headers (Home, Dictionary, History, Settings) |
| `titleSection` | `.system(size: 14, weight: .semibold)` | Section headers |
| `bodyPrimary` | `.system(size: 13.5, weight: .regular)` | Transcripts, settings labels, onboarding prose |
| `bodySecondary` | `.system(size: 12, weight: .regular)` | Subtitles, metadata, helper text |
| `caption` | `.system(size: 11, weight: .medium)` | Timestamps, keycaps, pill hints |
| `monoMetric` | `.system(size: 11.5, weight: .medium, design: .monospaced)` | Latency (`ms`), RAM (`MB`), WPM, WER percentages |

---

## 3. Motion Choreography

- **State morphing spring:** `Animation.spring(response: 0.22, dampingFraction: 0.86)` — interruptible and reversible so releasing a key mid-appear never glitches.
- **Dismissal curve:** `0.14s` fast ease-out opacity/scale settle.
- **Waveform:** Driven exclusively by **Core Animation (`CALayer` / `CAShapeLayer`)** outside SwiftUI layout passes (zero SwiftUI view invalidations at 60/120 fps), smoothed with real mic RMS/Bark envelopes.
- **Processing indicator:** Calm horizontal translucent shimmer sweep across the glass pill — **never a spinning `ProgressView`**.

---

## 4. Pill States (All 6 Designed)

| State | Visual Treatment | Interactive Behavior |
| :--- | :--- | :--- |
| **Idle** | Hidden (`orderOut`) — `NSPanel` remains pre-allocated in memory for `< 20 ms` reveal | Zero CPU, zero hit-testing |
| **Listening** | `GlassEffectContainer` capsule (or MacBook Notch Fusion) with live `CALayer` 24-bar real-RMS waveform, active recording dot (red for dictation, orange for Command Mode), live partial transcript, elapsed timer | Click `✕` or press `Esc` to cancel; tap shortcut when locked to finish |
| **Processing** | Calm horizontal shimmer sweep inside the morphing glass pill (`Transcribing…` / `Refining…`), no spinner | Non-blocking |
| **Too Quiet / No Speech** | Warm amber mic-slash symbol + concise hint (*"Didn't catch that — try speaking a bit closer"*) for `1.8s` | Non-intrusive auto-dismiss |
| **Done** | SF Symbol `checkmark.circle.fill` bounce + WPM badge + optional clickable underlined low-confidence words (*Click to fix or add to dictionary*) | Auto-dismisses in `0.9s` (or `4.5s` if user hovers to fix a word); `0ms` cooldown to start next dictation |
| **Error / Permission Revoked** | Clear orange status icon + plain human message (*"Accessibility was turned off"*) + one-click **Fix** button deep-linking to System Settings | Never fails silently |

---

## 5. Accessibility Modes (Deliberate Alternates)

- **Reduce Motion (`accessibilityReduceMotion`):** Replaces spring morphs and shimmer sweeps with instant opacity crossfades and a static stepped level meter.
- **Reduce Transparency (`accessibilityReduceTransparency`):** Replaces `.glassEffect` translucent surfaces with high-contrast solid `Color(nsColor: .windowBackgroundColor)` + crisp `1pt` semantic border.
- **Increase Contrast (`colorSchemeContrast == .increased`):** Elevates borders from `0.5pt` to `1pt` high-contrast strokes and promotes secondary labels to primary contrast.
- **VoiceOver & Keyboard:** Every icon-only button carries explicit `.accessibilityLabel`, every screen supports full Tab navigation, `Cmd+,` opens Settings, and `Cmd+W` closes the window cleanly while leaving the menu-bar agent running.
