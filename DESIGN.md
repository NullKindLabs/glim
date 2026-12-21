# Glim dashboard

[Raycast design analysis from VoltAgent](https://github.com/VoltAgent/awesome-design-md/blob/main/design-md/raycast/DESIGN.md) informs the dark canvas, one-pixel borders, white primary action, compact shortcut labels and selective category colour. Use native SF typography and SF Symbols for macOS.

The header keeps scan and hardware access visible at every size. A coral spectral wave identifies the active display. Its metadata comes from the last manual scan. The centre grid adapts to window width and uses one control per card, with an icon, live numeric readout and direct adjustment. Keep favourite modes and their hotkeys together. Use the footer for activity, cached state and shortcut hints.

Each display gets its own pin preferences. Populate supported defaults on scan, honour explicit removals and keep user-added controls across partial scans. Never scan on opening or resizing the dashboard.

## Hardware settings

Use the full window, with a persistent back action, monitor name and Scan or Apply. At widths below 840 points use a category menu instead of the sidebar. Separate adjustable controls from read-only diagnostics. Keep the search field and live mode visible while scrolling. Show the current and proposed values together during batch edits. Pin controls directly from each row.

## Visual identity

**Tagline:** *Everything your external monitor needs, in one place.*

### Symbol geometry (`100 × 100` viewBox)

The Glim mark pairs three forward-skewed vertical capsules with an upright four-point optical glint. Keep these exact coordinates and paths across all vector uses:

- **Capsule group:** `transform="translate(50 50) skewX(-16) translate(-50 -50)"`
- **Capsules (`width="16"`, `rx="8"`):**
  - Left: `x="16" y="31" height="46"`
  - Middle: `x="42" y="10" height="80"`
  - Right: `x="68" y="45" height="32"`
- **Glint (centered at `83, 23`):** `M83 6 C85 18 88 21 99 23 C88 25 85 28 83 40 C81 28 78 25 67 23 C78 21 81 18 83 6 Z`
- **Colour fill:** Shared vertical `linearGradient` (`gradientUnits="userSpaceOnUse"`, `y1="10"` → `y2="90"`): `#FFAB70` (0%) → `#FF654F` (50%) → `#EB4058` (100%). Glint: `#FFD59F`.
- **Monochrome variants:** Single-colour solid fills (`#08090B` ink on light, `#FFFFFF` white on dark or imagery).

### Lockups

Horizontal lockups pair the colour mark with a custom, tightly kerned bold geometric **Glim** wordmark rendered strictly as closed SVG outline paths (no `<text>` elements or runtime font dependencies), featuring a circular `i` dot and optical overshoot on `G` and `m`.

- `lockup-dark.svg` / `.png` — colour mark + `#F7F7F5` wordmark for `#08090B` and dark graphite surfaces.
- `lockup-light.svg` / `.png` — colour mark + `#08090B` wordmark for `#F7F7F5` and light surfaces.

### App icon

- **Canvas:** `1024 × 1024` transparent PNG/SVG with an `824 × 824` continuous-corner macOS squircle tile centred at `(100, 100)` (`100 px` standard transparent margins).
- **Surface:** Dark graphite anodized gradient (`#272A31` → `#0A0B0E`), soft ambient coral and warm glint glow behind the mark, full-tile ambient sheen, subtle micro-grain to avoid dark banding, and delicate machined outer/inner bevels. No text.
- **macOS bundle icon:** `Glim.icns` generated via `iconutil` with vector-rendered assets at all required sizes (`16`, `32`, `64`, `128`, `256`, `512`, `1024`).

### Palette & semantic roles

| Token | Hex | Role |
|---|---|---|
| Obsidian | `#08090B` | Primary dark canvas; wordmark & ink mark on light surfaces |
| Graphite | `#1A1B1F` | Elevated cards, chips, controls and borders on dark |
| Alabaster | `#F7F7F5` | Primary text on dark; light editorial canvas & lockup background |
| Glim Coral | `#FF654F` | Core brand accent, active display highlight, spectral wave |
| Warm Glint | `#FFD59F` | Four-point glint fill, warm ambient highlights, subtle badges |
| Signal Mint | `#55D6A0` | Connected / healthy DDC/CI status and live telemetry |
| Mark Ramp | `#FFAB70 → #FF654F → #EB4058` | Reserved for the symbol gradient and hero accent bars |

### Accessible pairings (WCAG 2.1)

| Foreground | Background | Ratio | Rating | Usage |
|---|---|---:|---|---|
| `#F7F7F5` | `#08090B` | 18.57:1 | AAA | Primary copy, headlines, dark lockup wordmark |
| `#08090B` | `#F7F7F5` | 18.57:1 | AAA | Primary copy, light lockup wordmark, ink mark |
| `#F7F7F5` | `#1A1B1F` | 16.04:1 | AAA | Card titles, control labels, readouts |
| `#FFD59F` | `#08090B` | 14.48:1 | AAA | Eyebrow metadata, glint accents, warm highlights |
| `#FFD59F` | `#1A1B1F` | 12.51:1 | AAA | Highlighted labels on elevated cards |
| `#55D6A0` | `#08090B` | 10.92:1 | AAA | Live status text and ready indicators |
| `#55D6A0` | `#1A1B1F` | 9.43:1 | AAA | Status pills inside dashboard cards |
| `#FF654F` | `#08090B` | 6.85:1 | AA | Active labels, icons and interactive coral states |
| `#FF654F` | `#1A1B1F` | 5.92:1 | AA | Selected card indicators and focus accents |
| `#08090B` | `#FF654F` | 6.85:1 | AA | Dark text on coral buttons or badges |
| `#EB4058` | `#08090B` | 5.13:1 | AA | Gradient base / subtle warm accents on dark |

Avoid setting small text in `#FF654F` (`2.71:1`) or `#55D6A0` (`1.70:1`) on `#F7F7F5`; pair light backgrounds with `#08090B` ink instead.

### Typography

- **Primary UI & editorial — SF Pro:** `SF Pro Display` (Semibold / Medium, `-0.02em` to `-0.025em` tracking) for headlines and monitor titles; `SF Pro Text` (Regular / Medium) for controls and body copy.
- **Technical & telemetry — SF Mono:** Regular / Medium with tabular numerals for VCP codes (`0x10`), percentages (`82%`), refresh rates (`144 Hz`), firmware identifiers and shortcut hints (`⌘⇧G`).
- **Wordmark:** Never re-typeset the Glim lockup with system fonts; always use the outline SVG/PNG lockups in `assets/glim/`.

### Active display waveform

The signature coral spectral wave uses 38 fine overlapping curves from `Spectrum` in `Sources/Glim/Palette.swift`:
`y = 0.5 + (t - 0.5) * 0.54 + 0.22 * sin(8 * f + 3 * t) + 0.09 * cos(14 * f - 2 * t)` for `t = i / 37`, stroked with a left-to-right gradient fading from transparent through `#FF654F` and `#FFAB70`.

### Clear space, minimum sizes & usage

- **Clear space:** Maintain at least `0.25×` mark width on all four sides of the symbol and lockup (measured from the outer edge of the skewed bars and glint).
- **Minimum sizes:** Standalone mark `16 × 16 px` (`16 pt`); horizontal lockup `64 px` wide; menu-bar / small mono icon `16 × 16 pt` using `mark-white.svg` or `mark-ink.svg`.
- **Do:** Keep exact capsule proportions, `-16°` skew, upright glint, and generous dark/light contrast behind the mark. Use monochrome marks on photography, busy surfaces, or single-ink print.
- **Don't:** Skew or rotate the glint, re-angle the capsules, outline the mark, change the gradient direction, substitute a typed font for the lockup wordmark, crop inside the clear-space zone, or place the full-colour icon text over the app tile.

### Production assets (`assets/glim/`)

- **Vector marks:** [mark.svg](assets/glim/mark.svg), [mark-ink.svg](assets/glim/mark-ink.svg), [mark-white.svg](assets/glim/mark-white.svg)
- **Vector lockups:** [lockup-dark.svg](assets/glim/lockup-dark.svg), [lockup-light.svg](assets/glim/lockup-light.svg)
- **Transparent PNG exports:** [mark.png](assets/glim/mark.png), [mark-ink.png](assets/glim/mark-ink.png), [mark-white.png](assets/glim/mark-white.png), [lockup-dark.png](assets/glim/lockup-dark.png), [lockup-light.png](assets/glim/lockup-light.png)
- **App icon:** [app-icon.svg](assets/glim/app-icon.svg), [app-icon.png](assets/glim/app-icon.png), [Glim.icns](assets/glim/Glim.icns)
- **Identity board:** [brand-board.png](assets/glim/brand-board.png)
