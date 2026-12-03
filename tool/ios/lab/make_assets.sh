#!/bin/bash
# Lab only: the symbol variants under test (ours, and SwiftDraw's of the
# same rabbit as a known-good one).
set -ex
cd "$(dirname "$0")"
A=proj/Assets.xcassets
rm -rf $A; mkdir -p $A
echo '{"info":{"author":"xcode","version":1}}' > $A/Contents.json
cp -R ../../../ios/DarkroomWidgets/Assets.xcassets/Rabbit-*.symbolset $A/
swiftdraw rabbit-plain.svg --format sfsymbol --output out-draw.svg || swiftdraw rabbit-plain.svg --format sfsymbol
ls -la
[ -f out-draw.svg ] || mv rabbit-plain-symbol.svg out-draw.svg
sym() { # name file intent
  mkdir -p "$A/$1.symbolset"; cp "$2" "$A/$1.symbolset/$1.svg"
  if [ -n "$3" ]; then p="\"properties\":{\"symbol-rendering-intent\":\"$3\"},"; else p=""; fi
  echo "{\"info\":{\"author\":\"xcode\",\"version\":1},$p\"symbols\":[{\"filename\":\"$1.svg\",\"idiom\":\"universal\"}]}" > "$A/$1.symbolset/Contents.json"
}
sym rabbit.draw out-draw.svg template
sym rabbit.hier out-draw.svg hierarchical
sym rabbit.three ../../../ios/DarkroomWidgets/Assets.xcassets/Rabbit-eyeless.symbolset/Rabbit-eyeless.svg ""
mkdir -p /tmp/labshots; cp out-draw.svg /tmp/labshots/
