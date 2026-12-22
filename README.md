<div align="center">

<a href="https://github.com/NullKindLabs/glim/releases/latest">
  <img src="assets/github/hero.svg" alt="Glim — Everything your external monitor needs, in one place." width="100%">
</a>

<br>

[![Version](https://img.shields.io/badge/version-v0.0.2-FF654F?style=flat-square&labelColor=1A1B1F)](https://github.com/NullKindLabs/glim/releases/tag/v0.0.2)
[![Platform](https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-F7F7F5?style=flat-square&labelColor=1A1B1F)](#install)
[![Protocol](https://img.shields.io/badge/DDC%2FCI-Brand--Agnostic-55D6A0?style=flat-square&labelColor=1A1B1F)](#features)
[![License](https://img.shields.io/badge/license-MIT-FFD59F?style=flat-square&labelColor=1A1B1F)](LICENSE)
[![Swift](https://img.shields.io/badge/SwiftUI-Native-57C2FF?style=flat-square&labelColor=1A1B1F)](#architecture)

<p><strong>No brand lock. No clunky OSD buttons. No background polling.</strong><br>
A native macOS Dock & menu-bar utility for real hardware DDC/CI control, cursor-aware F1/F2 smart keys, safe vendor-code discovery, and streaming monitor-only AI control.</p>

<p>
  <a href="#install"><strong>Install DMG</strong></a> ·
  <a href="#watch-glim-in-38-seconds"><strong>Video</strong></a> ·
  <a href="#features"><strong>Features</strong></a> ·
  <a href="#ask-glim"><strong>Ask Glim</strong></a> ·
  <a href="#hardware--discovery"><strong>Discover</strong></a> ·
  <a href="#cli-automation"><strong>CLI</strong></a> ·
  <a href="#build-from-source"><strong>Build</strong></a>
</p>

</div>

<img src="assets/github/wave-divider.svg" alt="" width="100%">

<div align="center">
  <img src="assets/github/showcase.svg" alt="Glim Live Dashboard, Ask Glim Auto-mode streaming, and Smart Keys floating HUD" width="100%">
</div>

<br>

## Watch Glim in 38 Seconds

https://github.com/user-attachments/assets/530071fb-6a30-4fa4-873f-d02d007eae92

<sub>1080p · 30 fps · H.264 + AAC · Full-bitrate download on the <a href="https://github.com/NullKindLabs/glim/releases/tag/v0.0.1">v0.0.1 release</a></sub>

<br>

## Features

<table>
<tr>
<td width="50%" valign="top">

### Dynamic DDC/CI Dashboard
- Works with **any DDC/CI monitor** — zero manufacturer allowlist
- **Cache-first architecture** — never spams monitors on launch, resize, or reconnect
- **Partial-scan safe** — missed replies are marked unconfirmed, never erased
- **Live sliders** with request coalescing, or turn Live off for **cross-category batch Apply**
- **Software dimming fallback** when firmware or HDR locks hardware brightness

</td>
<td width="50%" valign="top">

### Smart Keys & Floating HUD
- Native **`F1`/`F2`** brightness, **`⇧F1`/`⇧F2`** fine step, **`⌥F1`/`⌥F2`** linked displays
- Optional **`F10`–`F12`** mute & volume control on supported external displays. In Settings, enable **Smart volume keys** to see which controls the selected display supports and rescan if needed. macOS handles keys for unavailable controls.
- **Follows cursor** across multi-monitor setups (including negative coordinates)
- Per-display **non-activating HUD** with configurable position, duration, and scale
- **Up to 9 favourite snapshots** per monitor (`⌃⌥1`–`⌃⌥9`)

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Ask Glim — Streaming AI (`⌘⇧A`)
- **Monitor-only focus** — politely declines off-topic prompts
- **Auto mode (default ON)** applies safe explicit changes instantly with verified readback & **one-click Undo (`⌘Z`)**
- **Manual mode** keeps inline **Apply / Dismiss** cards
- Live **streaming replies** with phase pill, elapsed timer, skeleton shimmer, and Reduce Motion support
- Supports **Antigravity (`agy`)**, **Claude Code (`claude`)**, and **OpenAI** (Keychain) — plus offline local help

</td>
<td width="50%" valign="top">

### Vendor Discovery & Safety
- Guided `0xE0–0xFF` scanner: **snapshot → change one OSD option → compare → save replay-only mapping**
- **Export / Import** shareable `glim.vendor-map/1` JSON profiles (no serials/UUIDs; imported maps start unverified)
- Non-standard binary **`0/1` Mute (`0x8D`)** detection & per-display confirmation
- Decodes advertised info codes (`0xB6`, `0xC8`, `0xDF`, etc.) and flags `silent` codes
- **Write-only reset codes** (`0x01, 0x04–0x08, 0x0A`) are never read or offered

</td>
</tr>
</table>

<img src="assets/github/wave-divider.svg" alt="" width="100%">

## Install

> **Requirements:** Apple silicon Mac (M1/M2/M3/M4), **macOS 14 Sonoma or later**, and a DDC/CI-capable external display connection.  
> **Note:** `v0.0.2` is **macOS Apple Silicon only**. Windows and Linux are planned on the roadmap.

### Download DMG (GitHub Releases)

1. Download **`Glim-0.0.2-arm64.dmg`** (and optionally `SHA256SUMS.txt`) from [Releases](https://github.com/NullKindLabs/glim/releases/latest).
2. Open the DMG and drag **Glim** into **Applications**.
3. Because `v0.0.2` is **ad-hoc signed** (no paid Apple Developer notarization yet), macOS Gatekeeper quarantines the download on first launch. You **do not** need to re-sign it yourself — pick either option:

   - **Option A — No Terminal:** Open **Glim**, dismiss the warning dialog, then go to **System Settings → Privacy & Security → Open Anyway**.  
     *(On macOS Sequoia+, right-click → Open no longer bypasses Gatekeeper.)*
   - **Option B — One command (fastest):**
     ```sh
     xattr -cr /Applications/Glim.app
     ```
4. *(Optional, for `F1`/`F2` & `F10`–`F12` smart keys)* Open Glim, press **`⌘,`**, click **Grant Access…**, and enable **Glim** under **System Settings → Privacy & Security → Accessibility**.

> **Verify checksum (optional):**
> ```sh
> shasum -a 256 -c SHA256SUMS.txt
> ```

> **Upgrading from Luma:** Glim automatically copies existing preferences from `local.luma.monitor` on first launch (leaving the old domain untouched), falls back to the legacy Keychain OpenAI key entry, and still imports `luma.vendor-map/1` vendor maps.

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌃⌥Space` | Toggle the dashboard / command palette |
| `⌃⌥1` – `⌃⌥9` | Apply favourite slot 1–9 on the selected display |
| `⌘⇧A` | Open **Ask Glim** streaming assistant |
| `⌘⇧H` | Open **Hardware settings** |
| `⌘,` | Open **Keyboard & Display** settings |
| `⌘[` | Return to the dashboard |
| `⌘Z` | Undo the last Ask Glim auto-applied batch |
| `⌘.` / `Esc` | Cancel an active stream (keeps partial text) or close panel |
| `F1` / `F2` | External display brightness (`⇧` fine · `⌥` linked displays) |
| `F10` / `F11` / `F12` | Mute / volume *(off by default — enable in `⌘,`)* |

---

## Ask Glim

Press **`⌘⇧A`** to open the streaming conversational assistant for your selected monitor.

- **Auto | Manual toggle** (default **Auto**):
  - **Auto** applies safe, explicit requests (including scene phrases like *"set up for night reading"*) right away with readback verification, compact inline pills, and **Undo (`⌘Z`)**.
  - **Manual** — plus advice prompts (*"Suggest…"*), volume jumps `> +20`, and confirm-only controls (`0x0C`, `0xDC`, geometry, verified vendor codes) — pauses for explicit **Apply / Dismiss**.
  - **Blocked from AI:** Input source (`0x60`), Power (`0xD6`), Language (`0xCC`), OSD (`0xCA`), factory resets, and unverified vendor codes.
- **Zero-call local answers:** *“What can you do?”*, connected display count/list queries, saving current settings as a favourite, and missing-feature requests (HDR, ECO/RTS, local dimming, overdrive, low blue light, missing backlight) answer locally with zero provider calls and include **Open Discover** where relevant.
- **Supported providers:**
  - **Antigravity** (`agy` in sandboxed plan mode with `--output-format stream-json`)
  - **Claude Code** (`claude` with tools disabled, `--output-format stream-json --include-partial-messages --verbose`, prompt sent over stdin)
  - **OpenAI** (`gpt-4.1-mini`, `stream: true`, `store: false`, API key stored in macOS Keychain)
- **Privacy:** Common secret patterns are blocked from chat. CLI tools must be installed in `~/.local/bin`, `/opt/homebrew/bin`, or `/usr/local/bin` and signed in separately.

---

## Hardware & Discovery

- Press **Scan** once per display to populate the cache. Startup, reopening, reconnecting, and resizing never run DDC requests.
- **Hardware settings (`⌘⇧H`)** groups controls into **Picture**, **Colour**, **Audio**, **Display**, **System**, **Pinned**, and **Read only**.
- **Discover** scans individual vendor codes or `0xE0–0xFF`, compares before/after snapshots, verifies imported mappings read-only, and exports/imports **`glim.vendor-map/1`** JSON files (without serial numbers or UUIDs).
- **Dashboard customization:** Use **Add controls** (grouped & searchable) or pin directly from Hardware settings. A one-time **N new controls · Review** banner appears after manual scans discover unseen controls.
- **Local brightness suggestions:** After 3 manual brightness adjustments in the same 4-hour block across days, Glim offers a clickable suggestion stored strictly on-device (no camera, screenshots, or cloud inference).

---

## CLI Automation

Use the bundled binary for headless diagnostics and scripting:

```sh
/Applications/Glim.app/Contents/MacOS/Glim --scan
/Applications/Glim.app/Contents/MacOS/Glim --display "27" --get 0x10 --json
/Applications/Glim.app/Contents/MacOS/Glim --set 0x10=45 --json
/Applications/Glim.app/Contents/MacOS/Glim --preset Night --json
```

`--scan` reports readable controls, decoded `info` codes, skipped `writeOnly` reset codes, and `silent` (advertised, no reply) codes. `--set` enforces the same `ControlSafety` and `Hardware.allows` validation as the app.

---

## Architecture

```mermaid
flowchart LR
    UI["SwiftUI App\nDashboard · Hardware · Ask Glim · HUD"] --> Store["Store\nCache · Batch Queue · Undo · Profiles"]
    Store --> Safety["ControlSafety & Capabilities\nMCCS · MuteEncoding · VendorMap"]
    Store --> AI["Ask Glim Streaming\nagy · claude · OpenAI SSE · Local Help"]
    Store --> Keys["Smart Keys\nCGEventTap · Cursor Targeting"]
    Safety --> DDC["Bundled m1ddc + m1ddc.patch\nCoreDisplay / IOAVService"]
    DDC --> Monitor["External Monitor\n(DDC/CI)"]
```

## Build from Source

Requires Apple Command Line Tools (`xcode-select --install`) on Apple silicon:

```sh
./build.sh
./test.sh
./Tests/SmartControls/run.sh
open .build/Glim.app
```

To build a public **ad-hoc signed DMG** and SHA-256 checksum:

```sh
./release.sh 0.0.2
# Outputs: .build/release-dist/Glim-0.0.2-arm64.dmg and SHA256SUMS.txt
```

`build.sh` fetches a pinned revision of [waydabber/m1ddc](https://github.com/waydabber/m1ddc), applies `m1ddc.patch` for capability and raw VCP queries, bundles its MIT license, and builds the `.app` bundle. Local builds default to the `"Glim Local Signing"` certificate if present (keeping Accessibility grants across updates) and fall back to ad-hoc signing (`GLIM_SIGN_IDENTITY=-`).

---

## Brand Palette

From [DESIGN.md](DESIGN.md) — derived from Glim's vector identity and Raycast-inspired dark surfaces:

| Token | Hex | Role |
| --- | --- | --- |
| Obsidian | `#08090B` | Primary dark canvas |
| Graphite | `#1A1B1F` | Elevated cards, pills, and borders |
| Alabaster | `#F7F7F5` | Primary ink on dark |
| Glim Coral | `#FF654F` | Brand accent, active state, spectral wave |
| Warm Glint | `#FFD59F` | Glint highlight & warm badges |
| Signal Mint | `#55D6A0` | Healthy DDC/CI & verified readbacks |

---

<details>
<summary><strong>Limitations & Manual QA Matrix</strong></summary>

### Limitations
- **Manual scans required:** Glim does not poll monitors in the background; press **Scan** after connecting or changing physical OSD settings.
- **Software dimming:** Starts a click-through shade at 50% on the selected external display (`100%` clears it, `0%` keeps 20% visibility). Cannot brighten past physical output.
- **Unconfirmed binary mute refused:** Non-standard `0/1` Mute (`0x8D`) encodings are refused by smart mute until confirmed (`mutedValue` set).
- **Built-in & Apple displays:** Built-in displays always pass keys straight through to macOS. Apple-vendor (`0x0610`) external displays use `DisplayServices` only when supported.
- **Event tap & serialization:** Smart keys require Accessibility permission. Rapid holds coalesce and serialize behind active dashboard/assistant writes.
- **Unsigned distribution:** `v0.0.2` is ad-hoc signed; Accessibility must be re-granted after updating an ad-hoc build.
- **Offline test scope:** `./test.sh` and `./Tests/SmartControls/run.sh` test pure parsing, validation, routing, queue, and policy logic without touching hardware or paid AI APIs.

### Manual QA Matrix

| Area | Scenario | Steps | Expected result |
| --- | --- | --- | --- |
| Real hardware | Built-in passthrough | Move pointer onto built-in display, press `F1`/`F2` (and `F10`–`F12` with Volume enabled). | macOS handles keys natively; external monitor is unchanged and no Glim HUD appears. |
| Real hardware | External cursor & negative coords | Arrange an external monitor left/below primary (negative coordinates), move pointer onto it, tap and hold `F1`/`F2` and `⇧F1`/`⇧F2`. | Only that monitor adjusts; rapid holds coalesce smoothly and HUD shows on that display at configured position/scale. |
| Real hardware | DDC volume & mute | Enable Smart volume keys, press `F11`/`F12` and hold `F10` on a DDC audio monitor (test MCCS `1/2` and binary `0/1` if available). | Volume steps smoothly; holding `F10` toggles mute once per press (no repeat chatter); unconfirmed binary mute does not write. |
| Real hardware | Linked displays & disconnect | Check two external displays under Linked Displays, press `⌥F1`/`⌥F2`, unplug one, press again, then check **Clear offline**. | Both adjust while connected; unplugged display drops cleanly without crashing or stalling; offline entry remains until cleared. |
| Sleep | Sleep & wake listener recovery | With listener `Active`, sleep the Mac (or close lid / sleep displays), wake it, then press `F1`/`F2`. | Status switches to `Paused (sleep)` during sleep, clears held-key state, refreshes displays on wake, and resumes `Active` without sticky repeats. |
| Fullscreen | HUD & dashboard over fullscreen app | Enter native fullscreen on an external display, press `F1`/`F2` and drag HUD slider; toggle dashboard with `⌃⌥Space`. | Non-activating HUD appears over the fullscreen Space without stealing focus or exiting fullscreen; dragging keeps HUD visible until release. |
| Quit | Clean teardown & hotkey release | Hold/adjust a control, trigger quit (`⌘Q`), then press `F1`/`F2`, `F10`–`F12`, `⌃⌥Space`, and `⌃⌥1`. | Software shade (if active) and HUD dismiss immediately; event tap and Carbon hotkeys unregister so macOS regains all keys; relaunch preserves settings without prompting. |

</details>

## Roadmap

- [x] macOS Apple Silicon `v0.0.1` — dashboard, hardware discovery, Ask Glim streaming + Auto/Undo, smart keys, CLI, `glim.vendor-map/1`
- [ ] Apple Developer ID signing, notarization & Homebrew Cask
- [ ] Time-based / sunrise–sunset preset scheduling
- [ ] Community `glim.vendor-map/1` monitor profile repository
- [ ] Shared Rust DDC core + Windows & Linux builds (Tauri)
- [ ] Optional local stdio MCP server mode (approval-gated)

## License & Credits

Released under the [MIT License](LICENSE) · Copyright © 2026 [NullKindLabs](https://github.com/NullKindLabs).  
DDC/CI transport on Apple silicon is built on [waydabber/m1ddc](https://github.com/waydabber/m1ddc) (MIT License, bundled in `Contents/Resources/m1ddc-LICENSE`).  
Visual identity tokens and assets live in [DESIGN.md](DESIGN.md) and `assets/glim/`.
