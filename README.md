# WindowHome

A macOS menu bar tool for sending the focused window home or to one of five shared work zones. Rust stores a separate layout for each set of display UUIDs.

If you’re anything like me, you have a spot on your monitors for each app. My calendar goes here, my notes go over there, and my terminal lives up in the corner. I also keep a few zones open for whatever I’m working on, sometimes tiled side by side. I built WindowHome around that habit. I give each app a “home” by saving its size and position. When I need to focus on a terminal session, one shortcut brings the window into my work zone. When I’m done, another shortcut sends it right back home.

![WindowHome demo showing how to save a home, draw zones and move windows across two displays using keyboard shortcuts](docs/windowhome-demo.gif)

## Install

WindowHome supports Apple Silicon on macOS 13 or later. Install and launch with

```sh
brew install --cask msull/windowhome/windowhome
open -a WindowHome
```

The [public tap](https://github.com/msull/homebrew-windowhome) hosts signed releases. To upgrade, quit WindowHome and run `brew update && brew upgrade --cask windowhome`, then reopen it. See [release instructions](RELEASE.md) for signing, notarization, upgrades and the Homebrew tap.

## Build and run

On macOS with Rust 1.95+ and Xcode command line tools, run

```sh
scripts/build.sh
open "dist/WindowHome Dev.app"
```

**WindowHome Dev** has its own bundle ID (`local.sully.WindowHome.dev`) and shares saved layouts with WindowHome. Quit the installed app before launching Dev because both register the same global shortcuts.

By default the build signs the app ad hoc and checks a round trip across the Swift/Rust interface. At launch, the app icon appears for a second, then the four-pane icon in the menu bar briefly fills in. On first use, grant WindowHome Dev access in System Settings → Privacy & Security → Accessibility. Retry the shortcut. After rebuilding, macOS may need you to remove and re-add the app to that list.

## Resize with arrow keys

Hold **Control Option Command** and press an arrow key to resize the focused window without changing saved positions.

| Key | Action |
| --- | --- |
| ↑ | Fill the usable display area. Press again to move to the next display at its full usable size. The cycle wraps around. |
| ↓ | Use the full width while keeping the current height and vertical position. |
| ← | Use the left half of the width while keeping the current height and vertical position. |
| → | Use the right half of the width while keeping the current height and vertical position. |

WindowHome uses the display with the most overlap and respects the menu bar and Dock. Maximizing keeps the window on the desktop without entering macOS full-screen mode.

## Preview

Press **Control Option Command P** or choose **Preview** in the menu bar. A dashed gold outline marks the frontmost app’s home. Solid outlines mark saved work zones 1–5 for the current display setup. Shared edges get separate outlines and labels. Press **H** or a zone number with the same modifiers to move directly there.

Preview keeps keyboard focus and passes clicks through. It disappears after four seconds, when you press the shortcut again, or when you use another WindowHome command. It never changes saved positions.

## Move once

Press **Control Option Command G** or choose **Move with Grid…** in the menu bar. Grids appear on all displays. Click the first corner, move the pointer to preview, then click the opposite corner to move the focused window. Your saved positions stay unchanged.

All grids use these two clicks. Escape or right-click cancels. Clicking another screen starts over there. Click the same cell twice to select just that cell.

## Try it

1. Focus Switchboard in its usual spot and press **Control Option Command K** to **Keep** the current position as its home. Alternatively, press **Control Option Command Shift H** and click two corners on any display's 12 × 8 grid.
2. Press **Control Option Command Shift 1** and click two corners of a work area. The second click saves the zone and moves the window. Escape or right-click cancels before saving.
3. Press **Control Option Command H** to send the focused window home, then **Control Option Command 1** to bring it back to work. Use 1 through 5 for different zones. Shortcuts use physical US key positions.
4. Repeat for each monitor setup. The menu also saves the current position as a zone. Saving again replaces just that slot. Quit from the menu.

Homes use the app bundle ID, so multiple windows of one app share a home. Only the focused window moves. Zones are shared by all apps. No automatic moves happen on focus or display changes. An unavailable shortcut is marked in the menu.

## How it works

Rust in `src/lib.rs` resolves placements, validates geometry and saves to `~/Library/Application Support/WindowHome/layouts.json`. The sorted display UUIDs select a profile. Each placement stores the destination UUID and fractions of its usable area. Moving a display or changing its resolution preserves the placement. If a dock presents different UUIDs, define a new profile.

Swift in `native/` implements the menu, system hotkeys, AppKit grid panels and Accessibility calls. The focused window is captured before opening panels. Drawing saves before attempting the move. Apps may clamp dimensions or decline resizing. Full-screen windows are excluded. Saving existing bounds requires the whole window inside a single usable display.

## Checks

Run `scripts/check.sh` for the complete local CI and packaging checks. Individual checks follow.

```sh
cargo fmt --all --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked
scripts/build.sh
# With WindowHome quit, briefly register global shortcuts and exit
"dist/WindowHome Dev.app/Contents/MacOS/WindowHome Dev" --check-hotkeys
```
