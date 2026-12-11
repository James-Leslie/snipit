# Snip

A tiny screenshot tool for macOS. Press **⌘⇧S**, drag over part of the screen, mark it
up if you want, and press **Esc** to copy it.

## Install

You need macOS 26 or later and Apple's Command Line Tools (`xcode-select --install`).

    git clone https://github.com/James-Leslie/snip.git
    cd snip
    make install

This builds Snip, copies it to `/Applications` and opens it. A dashed-frame icon appears
in the menu bar.

The first time it runs, macOS asks for permission to record the screen. Turn Snip on
under **System Settings → Privacy & Security → Screen & System Audio Recording**, then
reopen Snip. macOS asks again each time you reinstall.

Snip starts at login from then on. You can turn that off from its menu.

## Use

Press **⌘⇧S** and drag out the area you want. Esc cancels. The snip opens in a small
editor:

| Key | What it does |
| --- | --- |
| **D** | Draw freehand |
| **R** | Draw a rectangle |
| **⌘Z** / **⇧⌘Z** | Undo / redo |
| **⌘S** | Save to Downloads |
| **Esc** | Copy to the clipboard and close |

Press D or R again to put the tool down. With no tool selected, dragging moves the
window.

The menu bar icon also offers **Capture Full Screen** and **Recent Snips**, which
reopens any of your last 10.

## Quit

Choose **Quit Snip** from the menu bar icon. Pressing ⌘Q in a snip window asks whether
you want to quit or just close the window, because quitting switches the shortcut off.

## Change the shortcut

    defaults write com.jamesleslie.Snip HotKey "ctrl+shift+s"

Then quit and reopen Snip. Use any mix of `cmd`, `ctrl`, `opt` and `shift` with a
letter or digit. To go back to ⌘⇧S:

    defaults delete com.jamesleslie.Snip HotKey
