<img src="docs/icon.png" width="96" alt="">

# Snip

A tiny screenshot tool for macOS that lives in the menu bar. Aim with the guide lines and
drag over part of the screen:

<img src="docs/snipping.png" width="640" alt="A dimmed desktop with dashed guide lines crossing at the pointer, lined up on the corner of a chart.">

It opens straight in a small editor. Mark it up, then press **Esc** to copy it:

<img src="docs/editor.png" width="640" alt="The Snip editor showing the chart with a red underline and a red rectangle drawn on it, above a toolbar with Draw, Rectangle, Undo, Save and Copy buttons.">

## Features

- **Snip an area**, **capture a window** or **capture the full screen** from the menu bar
  icon. Each can be given a keyboard shortcut of your choice in **Settings**.
- Draw freehand (**D**) or rectangles (**R**) on a snip, and undo with **⌘Z**.
- **Esc** copies the snip and closes it. **⌘S** saves it to Downloads.
- **Recent Snips** in the menu reopens earlier ones.

## Install

Needs macOS 26 or later and the Command Line Tools (`xcode-select --install`).

    git clone https://github.com/James-Leslie/snip.git
    cd snip
    make install

On first run, Snip opens its Settings so you can turn on the shortcuts you want. Allow it
under **System Settings → Privacy & Security → Screen & System Audio Recording**, then
reopen it.
