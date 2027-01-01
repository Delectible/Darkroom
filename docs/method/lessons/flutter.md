# Flutter, Android, iPhone

## Movement
- Step it frame by frame in a widget test and compare where things are; a test that settles
  first never sees a jump. A new movement goes on one place and is looked at there before
  it's used everywhere. (Button words that rolled nicely on one button grew wildly on
  others.)
- Page changes: the standard one takes 450 ms and fades two whole screens at once, late at
  120 Hz. One page at a time under a veil of the background colour, about 280 ms in, 220 out
  (Duel's `page_change.dart`); keep `android:enableOnBackInvokedCallback="true"`.
- `AnimatedSize` drops the old child at once and closes an empty box: keep it, fading, until
  it's shut (Duel's `Fold`). `AnimatedSwitcher` is a loose Stack: give it a tight one when
  the size must hold.
- `MenuAnchor` and `showMenu` place a menu from its size on every frame: lay it out whole,
  place it once, animate the clip (Duel's `context_menu.dart`).
- A hidden spinner at opacity 0 still ticks: take it out of the tree.
- What pops up gets its own room; a fixed slot smaller than its content spills under the
  next.

## Drawing
- A `RepaintBoundary` saves recording, not drawing: detailed art that doesn't change is kept
  as an image (`Picture.toImageSync`), made again when the app comes back.
- Impeller dithers gradients in an 8x8 pattern that shows in exports: soft shading with
  `drawVertices`.
- Shader tests: `flutter test --enable-impeller` in CI; plain uniforms, no computed index.
  What passes only there stays behind Debug until a phone confirms it.
- `Image` forgets its frame on a new provider, also with `gaplessPlayback`: remember
  "already shown" yourself.

## 120 Hz on Android
The display mode alone left a Pixel near 60. Ask by mode id and rate, vote on Flutter's
`SurfaceView` (`setFrameRate`), opt out of the power-saving cap on Android 15+; again on
resume and when the surface is remade. Copy Sisyphus's `MainActivity.kt`. Judge by the gaps
between frames, not by what the display says. Offer 60.

## Dart
- **`Isolate.run` takes along everything its closure can see**: a window, a notifier, and it
  throws or hangs. Isolate work goes in a static function that's handed only its data. (Met
  in two apps.)
- A hot loop in a big function runs about 3x slower: give it a small one of its own
  (`@pragma('vm:never-inline')`), with typed lists of one kind.
- `rootBundle` reads files over 50 KB on another isolate, which a widget test never lets
  finish: load them in `tester.runAsync` first.

## Notifications and waiting
- On Android the same id replaces, also for one that's still to come: each moment its own
  id.
- "May be exact" is forgotten at a restart: ask again. Calls that plan alerts wait their
  turn.
- An iPhone keeps 64 planned notifications: set fewer ahead, the nearest first.
- A day isn't 24 hours: `DateTime(y, m, d - 1)`.

## Layout
- A form's main button at the end of a scrolling page falls off small phones: pin it under
  the scroll. A test that taps it without scrolling keeps it there.
- On an iPhone: text over the notch, the keyboard over the field, sideways, and its own back
  swipe are looked at separately.
