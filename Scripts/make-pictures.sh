#!/bin/bash
# Regenerates the README's two animations, docs/snipping.gif and docs/editing.gif, from the
# app's own code. The editing one opens a real editor window behind everything for a few
# seconds, and needs the terminal to have Screen Recording permission.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=.build/pictures
mkdir -p "$OUT"
FLAGS=(-O -parse-as-library -swift-version 6 -default-isolation MainActor)
quiet() { "$@" 2>&1 | { grep -v "ld: warning: search path" || true; }; }

quiet swiftc -O Scripts/pictures/sample.swift -o "$OUT/sample"
"$OUT/sample" "$OUT/sample.png"

cat Sources/SnipIt/SelectionOverlay.swift Scripts/pictures/snipping.swift > "$OUT/snipping.swift"
quiet swiftc "${FLAGS[@]}" Sources/SnipIt/{Snip,Annotation,ScreenCapture}.swift "$OUT/snipping.swift" -o "$OUT/snipping"
"$OUT/snipping" "$OUT/sample.png" docs/snipping.gif

quiet swiftc "${FLAGS[@]}" $(ls Sources/SnipIt/*.swift | grep -v AppDelegate.swift) Scripts/pictures/editing.swift -o "$OUT/editing"
"$OUT/editing" "$OUT/sample.png" docs/editing.gif
