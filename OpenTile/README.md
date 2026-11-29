<p align="center">
  <img src="Resources/Logo/logo.png" width="160" alt="OpenTile logo">
</p>

# OpenTile

**Free and open source (MIT)** · macOS 13 Ventura and later

OpenTile is an open-source **scrolling tiling window manager for macOS**, modelled on
[TileMyMac](https://tilemymac.app). It keeps the same idea and adds more on top. All
the code is here to read, change and share.

Your windows sit side by side in one long row that is wider than the screen. Open an
app and it lands right after the window you're using. Nothing else changes size. Glide
along the row with a shortcut or a swipe. Think PaperWM or niri, as a native Mac menu-bar app.

## How it works

1. **Open anything.** Launch apps the way you always do. Each new window gets a spot in the row.
2. **It finds its place.** The new window lands right after the focused one, and every other
   window keeps its size.
3. **Glide along.** Hold **⌃⌥** and tap ← / →, or hold ⌃⌥ and scroll sideways on the trackpad.

## Features

| | |
|---|---|
| **Move around** | ⌃⌥ ← → focus left/right · ⌃⌥ ↑ ↓ within a stack · ⌃⌥ 1–9 jump to a window · ⌃⌥ Home/End |
| **Rearrange** | ⌃⌥⇧ ← → move a window along the row · ⌃⌥⇧ Home/End send it to either end |
| **Resize** | ⌃⌥ R cycles ⅓ · ½ · ⅔ · full (⌃⌥⇧ R backwards) · ⌃⌥ F fills the screen · ⌃⌥ − / = narrower/wider · drag an edge and the row adopts the width |
| **Swipe** | Scroll with ⌃⌥ held (trackpad or mouse wheel) to slide the row; the window nearest the middle takes focus when you stop |
| **Stack** | ⌃⌥ S stacks a window onto the one on its left · ⌃⌥⇧ S takes it back out · ⌃⌥⇧ = equal heights |
| **Full view** | ⌃⌥ Z grows the focused window to the whole screen; press again and it slides back into its spot |
| **Snap back** | ⌃⌥ E puts back windows that an app moved or resized by itself |
| **Spacing** | Gaps between windows and around the edges, plus how far off-screen windows peek in |
| **Focus ring** | A thin outline in your macOS accent colour around the focused window. It sits just above that window, so anything you open on top covers it. Colour, thickness and radius are adjustable |
| **Minimap** | A small map of the row at the bottom of the screen while you move around |
| **Two screens** | One row per display · ⌃⌥ , / . to switch screens · ⌃⌥⇧ , / . to send a window across. Windows never spill onto the neighbouring screen |
| **Reserved space** | Keep room along any edge of the screen for a widget strip or a second bar; windows stop short of it |
| **App Rules** | Per app: tile, float, or **one column**, where every new window opens under the previous one at a height you choose. Rules can also set a width or match on window title |
| **Light, Dark or Automatic** | OpenTile's own windows follow your choice |
| **Pick your own keys** | Settings › Shortcuts: click an action and press new keys, or switch it off. If the keys already belong to another OpenTile action or to macOS, you're told which **before** anything is saved |

### Extras beyond TileMyMac

* **Free and open source (MIT).** Read the code, change it, ship it.
* **Overview** (⌃⌥ O): every window in the row as a card. Pick one with the arrow keys or a click.
* **Scroll modes**: scroll just enough, always center, or center only when off screen. ⌃⌥ C centers on demand.
* **Float any window** (⌃⌥⇧ F) without writing a rule.
* **Guided setup**: the Welcome window checks your Mac (permission, Stage Manager, separate Spaces, launch at login) and has a practice list for the five shortcuts you need.
* **One-click shortcut style**: start every shortcut with ⌃⌥, ⌥ or ⌘⌥.
* **Back to normal any time**: pausing or quitting brings every window back on screen.
* **Remembers your row**: the order survives restarting OpenTile or the Mac.
* **Pause tiling** (⌃⌥ P) when you need a free-form desktop for a moment.
* **Scriptable**: a URL scheme and a CLI for Raycast, Alfred, Shortcuts, Keyboard Maestro and skhd.
* **Plain-text config**: everything in Settings is also in `~/Library/Application Support/OpenTile/config.json`. You can edit it, keep it in your dotfiles, and reload it from the menu. Bad values fall back to their defaults instead of breaking anything.
* **Launch at login** toggle.

OpenTile is written from scratch. If you prefer a config-file tool, Paneru
(also MIT) is another open-source scrolling window manager for macOS.

## Install

```bash
git clone https://github.com/Azaxek/OpenTile.git && cd OpenTile
scripts/build-app.sh            # or --universal for Intel + Apple silicon
cp -R build/OpenTile.app /Applications/
open /Applications/OpenTile.app
```

Requires the Xcode command-line tools (Swift 5.9+). Add `--dev` while hacking on
OpenTile so macOS keeps the Accessibility permission across rebuilds.

On first launch macOS asks you to allow OpenTile under **System Settings › Privacy &
Security › Accessibility**. OpenTile starts tiling as soon as you tick it. (When you
rebuild from source the signature changes. Remove OpenTile from that list and add it again.)

### Trackpad swipes

macOS keeps 3- and 4-finger swipes for Spaces and Mission Control, so OpenTile slides
the row with an ordinary scroll while you hold a modifier (⌃⌥ by default; change it in
Settings › General). Those scroll events are swallowed, so the app under the pointer doesn't
scroll as well.

## Scripting

```bash
open -g opentile://focus-right
open -g opentile://cycle-width
open -g opentile://focus-column/3
open -g opentile://settings        # also: reload, pause, resume
open -g opentile://launch-at-login/on

cli/opentile move-to-next-display   # thin wrapper around the URL scheme
```

Every action in Settings › Shortcuts has a kebab-case name, such as `focus-left`,
`move-right`, `full-view`, `snap-back`, `stack`, `unstack` or `toggle-float`. Run
`cli/opentile --help` to see them all.

## Config file

```jsonc
{
  "layout": { "gap": 10, "outerGap": 10, "peek": 12, "scrollMode": "keepVisible" },
  "newWindowWidth": null,                 // null = keep the app's own width, or 0.5 etc.
  "widthPresets": [0.333, 0.5, 0.667, 1],
  "focusRing": { "enabled": true, "color": "accent", "width": 3, "cornerRadius": 12 },  // or "#5E9EFF"
  "gesture": { "enabled": true, "modifiers": ["ctrl", "opt"], "sensitivity": 1, "invert": false },
  "appRules": [
    { "bundleID": "com.apple.MobileSMS", "appName": "Messages", "behavior": "stack", "stackHeight": 0.5 },
    { "bundleID": "com.apple.calculator", "appName": "Calculator", "behavior": "float" }
  ],
  "shortcuts": { "focusLeft": "ctrl+opt+h", "focusRight": "ctrl+opt+l", "fullView": "" }
}
```

Shortcut strings look like `ctrl+opt+shift+left`, `cmd+opt+=` or `⌃⌥Z`. An empty string
switches a shortcut off. Shortcuts you don't list keep their defaults.

## Architecture

```
Sources/TileCore     Pure Swift, no AppKit, fully unit-tested
  Strip.swift          the row: columns, stacks, focus, moves, full view
  LayoutEngine.swift   row → window frames: widths, scrolling, gaps, parking off-screen windows
  Config.swift         lenient Codable settings, app rules, shortcuts
  KeyCombo.swift       "ctrl+opt+left" ⇄ key codes / Carbon modifiers
Sources/OpenTile     The menu-bar app
  WindowManager.swift  tracks windows via Accessibility, one Strip per display, runs actions
  AX/                  AXUIElement wrappers and per-app observers
  Input/               Carbon global hot keys (+ macOS conflict check), scroll-gesture event tap
  Animator.swift       60 fps glide for on-screen windows; off-screen ones jump
  UI/                  focus ring, minimap, overview, Settings (SwiftUI), menu bar
```

Windows that scroll out of view are parked at the screen edge with a sliver showing
(`peek`). If another display touches that edge, they wait at the bottom of the screen instead.

```bash
swift test      # runs the TileCore test suite
```

## Known limitations

* Spaces: macOS has no public API for them, so switching Spaces rebuilds the row from
  the windows on the new Space (windows keep the widths they had).
* Apps with a minimum window size may end up wider than their column.
* Native full-screen windows (green button) are left alone.
