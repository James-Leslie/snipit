# SnipIt

A menu bar screenshot tool for macOS (snip + edit), in Swift with AppKit. Keep the UI
simple, elegant and beautiful.

- **Capture:** Snip Area (drag out a region), Capture Window (the front window, no
  prompt), Capture Full Screen (the display under the pointer).
- **Edit:** every capture opens in a small editor. **D** draws freehand, **R** draws
  rectangles, **H** highlights, **⌘Z** undoes, **⌘S** saves to Downloads, **Esc** copies
  and closes.
- **Shortcuts:** each capture has a global shortcut, off until turned on in Settings.
  ⇧⌘S, ⇧⌘W and ⇧⌘A are suggested; any can be re-recorded.
- **Presence:** menu bar only, starts at login. It is in the Dock and ⌘-Tab only while
  one of its windows is open.

`README.md` is the user guide: Snip and Edit, each with an animation, then install. Keep
it short and in step with behaviour. It names no capture shortcuts, and its pictures
show no real desktop.

## Build

Command Line Tools only; there is no Xcode project.

    make run       # build build/SnipIt.app and launch it
    make install   # build, copy to /Applications, launch
    make test      # run the tests
    make icon      # regenerate the app icon
    make pictures  # regenerate the README animations from the app's own code

`SnipIt --open image.png` opens a file in the editor; `SnipIt --settings` opens Settings.

To update the installed app after a change: `make test`, then `make install`. Settings
and recent snips carry over. The build signs with a keychain certificate named
`SnipIt Signing` if there is one; without it the app is ad-hoc signed, and each rebuild
loses its Screen Recording permission.

## Git

Commit straight to `main` and push it. No branches and no pull requests, which are turned
off for the repository on GitHub.

## Code

- `AppDelegate` – menus, the capture flow, Dock presence, the quit prompt
- `HotKey` – `KeyCombo` (a shortcut) and `HotKey` (one registered with the system)
- `Shortcuts` – each capture's shortcut and whether it is on
- `SettingsWindowController` – Settings and its shortcut recorder
- `ScreenCapture` – stills of a display or the front window (ScreenCaptureKit)
- `SelectionOverlay` – the dimmed screen and guide lines for dragging out an area
- `EditorWindowController`, `CanvasView`, `ToolbarButton` – the editor
- `Annotation` – strokes, rectangles and highlights, smoothing them, and flattening them
  into the image
- `Snip` – the image: PNG, clipboard, save to Downloads
- `RecentsStore` – recent snips, in `~/Library/Application Support/SnipIt/Recents`
- `StatusIcon` – the menu bar icon, drawn on the pixel grid

Settings are stored in the `com.jamesleslie.SnipIt` defaults.

## Deliberate

- **Editor dragging is done by hand** (`performDrag`). macOS caches which areas drag a
  window, so the canvas couldn't otherwise switch between moving the window and drawing.
- **Annotations are in image pixels, top-left origin**, so the same numbers draw on
  screen and into the flattened image.
- **Freehand lines are smoothed as they are drawn, not as they are recorded**
  (`Annotation.smoothed`). An annotation keeps the pointer's own samples.
- **A highlight tints the snip; it isn't painted on.** It is two blends, multiply then
  screen, so text under it stays sharp and it shows on a dark snip. A layer can only
  blend with what is beneath it, so highlights have their own view between the image and
  the canvas (`CanvasView.highlights`), and always lie under the ink.
- **Closing the editor always copies.**
- **⌘ shortcuts are listed only in `AppDelegate.makeMainMenu`** and reach the front
  window through the responder chain. D, R, H and Esc are plain keys in the editor window.
- **`AppDelegate.updatePresence` alone decides Dock presence.** On gaining a window it
  steps aside to SystemUIServer and back (`wakeMenuBar`); otherwise macOS draws the menu
  bar menus but ignores clicks on them. Not to the Dock: a hidden Dock slides into view
  when it is brought to the front.
- **Hotkeys are off while Settings records a shortcut**, so pressing one already in use
  records it instead of taking a snip.
- **⌘Q with a window open asks** whether to quit or close. The answer can be remembered
  and changed in Settings. Quit from the menu bar icon never asks.
- **One copy at a time.** A second launch quits itself.
