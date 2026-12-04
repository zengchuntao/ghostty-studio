<div align="center">

# Ghostty Studio

**Native macOS menu bar studio for Ghostty 1.4 — click-to-switch 822+ themes, run per-window & per-tab color schemes, and dial in Termius-grade typography without ever stealing focus.**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Ghostty 1.4+](https://img.shields.io/badge/Ghostty-1.4%2B-1e293b?style=flat-square)](https://ghostty.org/)
[![Swift 6 · Zero Deps](https://img.shields.io/badge/Swift%206-Zero%20Deps-F05138?style=flat-square&logo=swift&logoColor=white)](https://www.swift.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-21b568?style=flat-square)](LICENSE)

<br />

<img src="assets/hero-banner.svg" alt="Ghostty Studio floating frosted panel controlling Termius Dark and Termius Soft Light Ghostty windows side by side" width="100%" />

</div>

---

## Why Ghostty Studio?

Ghostty is fast, native, and ships with **819 built-in themes** — yet tweaking its look on macOS still hits three everyday walls:

1. **Manual config loops.** Comparing themes, fonts, or line height means editing `config.ghostty`, saving, reloading, and repeating.
2. **Global-only reloads.** Ghostty applies config changes to every open window at once. Want dark Navy (`Termius Dark`) for production SSH and crisp daylight (`Termius Soft Light`) for docs side by side? You can't do that from `config.ghostty` alone.
3. **Flat macOS highlights by default.** Out of the box, `bold-color` is unset (so bold headings don't brighten), `alpha-blending = native` introduces subtle dark haloes around bright colored text on dark backgrounds, and high `minimum-contrast` values wash muted comments into bright gray.

**Ghostty Studio** lives quietly in your macOS menu bar, never takes foreground focus away from your terminal or editor, and solves all three in pure Swift 6 with zero third-party dependencies.

---

## Features

- **Native Menu Bar & Zero Focus Steal** — Runs as an `LSUIElement` accessory app with a frosted, non-activating `NSPanel` (`acceptsFirstMouse`). Open it from the menu bar or via `⌥⇧G` (Carbon `RegisterEventHotKey` — **no Accessibility permissions required**), click to apply, or 📌 **Pin** it floating while you work. Your active app never loses focus.
- **True Per-Window & Per-Tab Themes** — Target **Global**, **Current Window**, **Current Tab**, or pick any specific window/tab from the 2-level target drawer. Overrides stream non-blocking OSC escape sequences directly to each terminal's TTY — instant even inside SSH, Vim, tmux, or TUI apps, cleanly reversible with **Reset to Global**, and automatically replayed after global font reloads.
- **Decisive Click-to-Switch across 822+ Themes** — Indexes all 819 Ghostty built-in themes, 3 bundled Termius themes (`Termius Dark`, `Termius Dark Mint`, `Termius Soft Light`), and any custom themes in `~/.config/ghostty/themes/`. Filter by **Featured**, **Dark**, **Light**, **Favorites**, or **All**, and search instantaneously. Hover highlights rows cleanly; single click commits decisively with zero accidental flicker.
- **Termius-Grade Typography & Highlight Engine** — Toggle `bold-color = bright`, `alpha-blending = linear-corrected`, 4-step `minimum-contrast` (`1.1` / `1.8` / `3.0` / `4.5`), `font-thicken` + strength slider (`0–255`), and `adjust-cell-height` (`Default` through `+20%`). Browse monospace fonts discovered via `ghostty +list-fonts`, and adjust per-window or per-tab font size independently via Ghostty 1.4 `set_font_size`.
- **Atomic, Validated Config Safety** — Every edit to `config.ghostty` is serialized with POSIX `flock`, preserves all comments and unrelated keys, creates a one-time `.before-ghostty-studio` backup before first write, and must pass `ghostty +validate-config` before atomic `rename` and focus-free `reload_config`.

---

## Fixing macOS Ghostty Highlight Crispness

<p align="center">
  <img src="assets/highlight-comparison.svg" alt="Before and after comparison showing bold-color bright, alpha-blending linear-corrected, and minimum-contrast 1.8 on Termius Dark" width="100%" />
</p>

Ghostty Studio exposes three macOS rendering controls in one compact card under **Typography**:

| Ghostty Key | Recommended | What It Fixes on macOS |
| :--- | :--- | :--- |
| `bold-color` | `bright` | Maps bold ANSI colors (`0–7`) to the luminous bright palette (`8–15`) so Markdown headers, prompts, and statuses pop immediately. |
| `alpha-blending` | `linear-corrected` | Blends glyph antialiasing in linear light space with macOS dark-text compensation, eliminating muddy dark haloes around cyan, emerald, and gold text. |
| `minimum-contrast` | `1.8` *(4 presets)* | Preserves intentional visual hierarchy — comments and metadata recede cleanly instead of being forced to harsh bright gray by `4.5`. |

---

## Comparison

| Capability | Ghostty Studio | Manual `config.ghostty` | CLI / TUI Theme Pickers |
| :--- | :---: | :---: | :---: |
| **Never steals focus from terminal / IDE** | ✅ Non-activating `NSPanel` | ❌ Switch to editor | ❌ Hijacks active pane |
| **Per-Window & Per-Tab independent themes** | ✅ Live OSC per TTY | ❌ Global only | ⚠️ Current shell only |
| **Works inside SSH, Vim, tmux & TUIs** | ✅ Direct TTY write | ⚠️ Global reload | ❌ Requires idle prompt |
| **Survives global font/typography reloads** | ✅ Auto-replays overrides | ❌ N/A | ❌ Lost on reload |
| **macOS highlight & contrast tuning UI** | ✅ 1-click toggles | ⚠️ Manual syntax | ❌ Themes only |
| **Pre-write `ghostty +validate-config` gate** | ✅ Atomic + backup | ❌ Manual check | ❌ Usually absent |
| **Dependencies & build time** | ✅ Zero deps (~2s `swiftc`) | — | ⚠️ Node / Python / Rust |

---

## Quick Start (30 Seconds)

```bash
git clone https://github.com/zengchuntao/ghostty-studio.git
cd ghostty-studio
./build.sh
```

What `./build.sh` does:
1. Compiles the Swift 6 sources directly with `/usr/bin/swiftc` (no SwiftPM downloads, no Xcode project required).
2. Bundles and ad-hoc signs `~/Applications/Ghostty Studio.app`.
3. Copies the 3 bundled Termius themes into `~/.config/ghostty/themes/` **only if they don't already exist** (never overwrites your custom files).
4. Installs a login `LaunchAgent` (`io.github.zengchuntao.ghostty-studio`) and opens the app silently in the background (`open -g`).

> Want to skip the auto-start LaunchAgent? Run `./build.sh --no-launch-agent`.

### Optional: Install the Termius Nerd Font Pack

Ghostty Studio works with any monospace font installed on macOS. For the signature Termius look (with powerline & Nerd Font glyphs), install the recommended pack via Homebrew:

```bash
brew install --cask \
  font-jetbrains-mono-nerd-font \
  font-fira-code-nerd-font \
  font-meslo-lg-nerd-font \
  font-cascadia-code \
  font-source-code-pro
```

### Clean Uninstall

```bash
./build.sh --uninstall
```

Stops and removes `~/Applications/Ghostty Studio.app` and the LaunchAgent plist. Your `config.ghostty` and `~/.config/ghostty/themes/` are left completely untouched.

---

## Bundled Termius Themes

Three custom Ghostty themes ship in [`themes/`](themes/) and are non-destructively installed on build:

| Theme | Mode | Background | Foreground | Cursor | Highlights |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Termius Dark** | Dark | `#141729` | `#eef2f7` | `#21b568` | Deep navy canvas, emerald cursor, luminous `bold-color = bright` palette |
| **Termius Dark Mint** | Dark | `#1d2033` | `#00e080` | `#b5bd68` | Classic slate-navy with signature mint foreground and tuned bright accents |
| **Termius Soft Light** | Light | `#f6f7fb` | `#1e2235` | `#1f8ef2` | Clean daylight counterpart with every ANSI color tuned to WCAG AA (`≥ 4.5:1`) |

---

## Under the Hood

Ghostty Studio uses a **Dual-Engine architecture** built directly on Ghostty 1.4's macOS primitives:

```text
┌─────────────────────────────────────────────────────────────────────────┐
│  Menu Bar UI (AppKit NSPanel [.nonactivatingPanel] + SwiftUI + Carbon)  │
└───────────────┬─────────────────────────────────────────┬───────────────┘
                │ Per-Window / Per-Tab                    │ Global Config
                ▼                                         ▼
┌────────────────────────────────────┐   ┌────────────────────────────────┐
│       Live TTY OSC Engine          │   │     Atomic Config Engine       │
│ 1. Read-only Ghostty AppleScript   │   │ 1. POSIX flock lockfile        │
│    enumerates windows/tabs/TTYs    │   │ 2. One-time backup on 1st edit │
│ 2. Non-blocking POSIX write to     │   │ 3. Stage & validate via        │
│    /dev/ttysNNN (O_NONBLOCK,       │   │    `ghostty +validate-config`  │
│    F_SETNOSIGPIPE, 100ms poll)     │   │ 4. Atomic rename + focus-free  │
│ 3. Streams OSC 4/10/11/12/17/19    │   │    AppleScript `reload_config` │
│    (reset via 104/110/111/112/…)   │   │ 5. Replay active OSC overrides │
└────────────────────────────────────┘   └────────────────────────────────┘
```

- **Zero Focus Steal Guarantees**: Never calls `NSApp.activate`, AppleScript `activate`, or `makeKeyAndOrderFront` with activation. AppleScript queries are guarded by an `NSWorkspace` running-app check so Ghostty is never accidentally launched in the background.
- **Self-Contained Codebase**: `Sources/Core/` (catalogs, TTY OSC bridge, atomic config manager, state controller) and `Sources/UI/` (non-activating panel, scope picker, theme & typography views) compile directly with `swiftc` in ~2 seconds.

---

## Requirements & Shortcuts

### Requirements
- **macOS 14.0 (Sonoma)** or later (Apple Silicon or Intel)
- **Ghostty 1.4.0+** installed at `/Applications/Ghostty.app`
- **Xcode Command Line Tools** (`xcode-select --install`) for building from source

### Keyboard Shortcuts & Interactions

| Input | Action |
| :--- | :--- |
| `⌥⇧G` | Toggle Ghostty Studio panel globally (no Accessibility permission needed) |
| Click theme / font row | Apply immediately to the selected scope |
| `↑` / `↓` | Move selection highlight through the theme list |
| `Return` | Apply the highlighted theme |
| `Esc` | Close the floating panel without reverting committed changes |
| 📌 Pin button | Keep the panel pinned on screen while interacting with other apps |
| Right-click menu bar icon | Quick menu: Open/Hide, Refresh Ghostty Windows, Quit |

---

## License

MIT © 2026 [zengchuntao](https://github.com/zengchuntao). See [LICENSE](LICENSE) for details.
