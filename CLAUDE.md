# Snip

Snip is a bespoke macOS screenshot tool, replacing the one way I used Shottr. Pressing
⌘⇧S lets me drag to select a region of the screen, then opens that snip straight in a
small editor window. In the editor, **D** switches to freehand drawing and **R** to
drawing rectangles. **Esc** closes the window and copies the image, with any
annotations flattened in at full Retina resolution, to the clipboard. **⌘S** saves it to
Downloads.

It lives in the menu bar and starts at login. It has no Dock icon and stays out of
⌘-Tab, except while a snip window is open. The menu bar icon offers Snip Area, Capture
Full Screen, and Recent Snips. Nothing else: no settings window, no colour picker, no
other tools. It is written in Swift with AppKit, and the UI should stay simple, elegant
and beautiful.

`README.md` is the user-facing guide: installing, using, and changing the shortcut.
Keep it in step when behaviour changes.

## Building

There is no Xcode project; the Command Line Tools are enough.

    make run       # build build/Snip.app and launch it
    make install   # build, copy to /Applications, launch
    make stop      # quit the running copy (run and install do this for you)
    make test      # run the tests
    make icon      # regenerate Resources/AppIcon.icns from Scripts/make-icon.swift

`Snip --open image.png` opens a file straight in the editor, for working on the editor
without taking a screenshot.

The app is ad-hoc signed, so its signature changes on every build and macOS drops its
Screen Recording permission each time it is reinstalled.

## Layout

- `AppDelegate.swift` – menu bar item, menus, capture flow, Dock/⌘-Tab presence, login
  item, quit prompt
- `HotKey.swift` – the global shortcut (Carbon hotkey API; needs no permission)
- `ScreenCapture.swift` – stills of each display via ScreenCaptureKit
- `SelectionOverlay.swift` – the frozen, dimmed screen you drag a region out of
- `EditorWindowController.swift`, `CanvasView.swift`, `ToolbarButton.swift` – the editor
- `Annotation.swift` – strokes and rectangles, and flattening them into the image
- `Snip.swift` – the image model: PNG export, clipboard, save to Downloads
- `RecentsStore.swift` – recent snips, kept in `~/Library/Application Support/Snip/Recents`
- `StatusIcon.swift` – the menu bar icon, drawn on the pixel grid so it stays crisp

## Things that are deliberate

- Window dragging in the editor is done by hand (`performDrag`), not with
  `isMovableByWindowBackground`. macOS caches which areas drag the window, so the canvas
  could not switch between "drag moves the window" and "drag draws" when a tool changed.
- Annotations are stored in image pixels with a top-left origin, so the same numbers
  draw on screen and into the flattened image.
- Closing the editor always copies.
- The editor's ⌘ shortcuts are the key equivalents of the main menu built in
  `AppDelegate.makeMainMenu`. That is the only place they are listed; the menu items reach
  the frontmost editor through the responder chain. D, R and Esc are plain keys handled
  by the editor window.
- Snip becomes a regular app (Dock and ⌘-Tab) only while a snip window is open; macOS
  ties those two together. `AppDelegate.updatePresence` is the one place that decides.
- ⌘Q with a snip window open asks whether to quit or just close the window. The answer
  can be remembered in the `QuitChoice` default. Quit from the menu bar icon never asks.
- Only one copy runs at a time; a second launch quits itself.
