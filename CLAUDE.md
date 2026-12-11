# SnipIt

SnipIt (snip + edit) is a bespoke macOS screenshot tool, replacing the one way I used Shottr. Snip Area
lets me drag to select a region of the screen, then opens that snip straight in a small
editor window. In the editor, **D** switches to freehand drawing and **R** to drawing
rectangles. **Esc** closes the window and copies the image, with any annotations
flattened in at full Retina resolution, to the clipboard. **⌘S** saves it to Downloads.
Capture Window takes the front window on its own (no shadow, transparent corners, no
prompt to choose one) and Capture Full Screen the whole of the display the pointer is on;
both open in the same editor.

It lives in the menu bar and starts at login. It has no Dock icon and stays out of
⌘-Tab, except while one of its windows is open. The menu bar icon offers Snip Area,
Capture Window, Capture Full Screen, Recent Snips and Settings. Settings holds the
shortcuts, Start at login, and what ⌘Q does; nothing else. No colour picker, no other
tools. It is written in Swift with AppKit, and the UI should stay simple, elegant and
beautiful.

Each capture has a global shortcut, and all three are **off until the user turns them on**
in Settings, which opens by itself on the first launch. Each starts as a suggested
shortcut (⇧⌘S area, ⇧⌘W window, ⇧⌘A full screen) and can be re-recorded to any other;
Reset puts the suggestion back.

`README.md` is the user-facing guide. Keep it short (Snip and Edit, each with an
animation, then install) and in step when behaviour changes. It names no capture
shortcuts, because the user chooses them. Its images live in `docs/`; none shows a real
desktop. `make pictures` regenerates the two animations from the app's own code, so run
it when the overlay or the editor changes how it looks.

## Building

There is no Xcode project; the Command Line Tools are enough.

    make run       # build build/SnipIt.app and launch it
    make install   # build, copy to /Applications, launch
    make stop      # quit the running copy (run and install do this for you)
    make test      # run the tests
    make icon      # regenerate Resources/AppIcon.icns from Scripts/make-icon.swift
    make pictures  # regenerate docs/snipping.gif and docs/editing.gif (Scripts/pictures/)

`SnipIt --open image.png` opens a file straight in the editor, for working on the editor
without taking a screenshot. `SnipIt --settings` opens Settings at launch.

The app is ad-hoc signed, so its signature changes on every build and macOS drops its
Screen Recording permission each time it is reinstalled.

## Layout

- `AppDelegate.swift` – menu bar item, menus, capture flow, Dock/⌘-Tab presence, quit
  prompt
- `HotKey.swift` – `KeyCombo` (one shortcut, and its text form) and `HotKey` (one
  registered global shortcut; Carbon hotkey API, needs no permission)
- `Shortcuts.swift` – the three captures, and which shortcut each has and whether it is on
- `SettingsWindowController.swift` – the Settings window and its shortcut recorder
- `ScreenCapture.swift` – stills of each display, or of the front window, via
  ScreenCaptureKit
- `SelectionOverlay.swift` – the frozen, dimmed screen you drag a region out of, with
  dashed guide lines crossing at the pointer while you aim
- `EditorWindowController.swift`, `CanvasView.swift`, `ToolbarButton.swift` – the editor
- `Annotation.swift` – strokes and rectangles, and flattening them into the image
- `Snip.swift` – the image model: PNG export, clipboard, save to Downloads
- `RecentsStore.swift` – recent snips, kept in `~/Library/Application Support/SnipIt/Recents`
- `StatusIcon.swift` – the menu bar icon, drawn on the pixel grid so it stays crisp

## Settings on disk

Everything is in the `com.jamesleslie.SnipIt` defaults:

- `HotKeyEnabled`, `WindowHotKeyEnabled`, `FullScreenHotKeyEnabled` – whether each
  capture's shortcut is on
- `HotKey`, `WindowHotKey`, `FullScreenHotKey` – a shortcut other than the suggested one,
  as text such as `ctrl+opt+s`
- `QuitChoice` – `quit` or `close` once the ⌘Q answer has been remembered
- `DidOfferShortcuts`, `DidSetUpStartAtLogin` – first-run steps already taken

## Things that are deliberate

- Window dragging in the editor is done by hand (`performDrag`), not with
  `isMovableByWindowBackground`. macOS caches which areas drag the window, so the canvas
  could not switch between "drag moves the window" and "drag draws" when a tool changed.
- Annotations are stored in image pixels with a top-left origin, so the same numbers
  draw on screen and into the flattened image.
- Closing the editor always copies.
- The ⌘ shortcuts inside SnipIt's windows are the key equivalents of the main menu built in
  `AppDelegate.makeMainMenu`. That is the only place they are listed; the menu items reach
  the frontmost window through the responder chain. D, R and Esc are plain keys handled
  by the editor window.
- SnipIt becomes a regular app (Dock and ⌘-Tab) only while a snip or Settings is open;
  macOS ties those two together. `AppDelegate.updatePresence` is the one place that
  decides. On becoming regular it steps aside to the Dock and back (`wakeMenuBar`),
  because macOS otherwise draws the app's menus but ignores clicks on them.
- While Settings is recording a shortcut, all of SnipIt's hotkeys are switched off, so
  pressing one that is already in use records it instead of taking a snip.
- ⌘Q with a window open asks whether to quit or just close the window. The answer can be
  remembered, and changed in Settings. Quit from the menu bar icon never asks.
- Only one copy runs at a time; a second launch quits itself.
