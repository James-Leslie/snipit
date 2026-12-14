<img src="docs/icon.png" width="96" alt="">

# SnipIt

A tiny screenshot tool for macOS that lives in the menu bar.

## Snip

<img src="docs/snipping.gif" width="640" alt="Animation: dashed guide lines follow the pointer across a dimmed desktop to the corner of a chart, then a bright rectangle is dragged out around it with a label giving its size.">

Snip an area, capture a window or capture the full screen from the menu bar icon. Each
can be given a keyboard shortcut of your choice in **Settings**.

## Edit

<img src="docs/editing.gif" width="640" alt="Animation: in the Snip editor, a red freehand line is drawn under the chart's subtitle with the Draw tool, then a red rectangle is dragged around one bar with the Rectangle tool, and the chart's title is highlighted in yellow with the Highlight tool.">

The snip opens straight in a small editor. Draw freehand (**D**), draw rectangles (**R**)
or highlight (**H**), and undo with **⌘Z**. **Esc** copies the snip and closes it; **⌘S** saves it to Downloads.
**Recent Snips** in the menu reopens earlier ones.

## Install

Needs macOS 26 or later and the Command Line Tools (`xcode-select --install`).

    git clone https://github.com/James-Leslie/snipit.git
    cd snipit
    make install

On first run, SnipIt opens its Settings so you can turn on the shortcuts you want. Allow it
under **System Settings → Privacy & Security → Screen & System Audio Recording**, then
reopen it.
