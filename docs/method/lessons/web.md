# Websites and browsers

- A local release build with the site's real headers, Playwright, a picture after each step.
  Block every host but localhost and the engine's own, or each run makes a user on the live
  server. Without a graphics chip, compare old with new; the milliseconds mean nothing.
- **Safari is another engine: measure it by itself.** What saves work in Chrome cost Safari
  2.5 s. WebKitGTK is its engine, though not Safari itself. Also try it on its side.
- **Test inside another page too.** The installed Dingo Digital app shows the others in a
  frame under a strip: places, storage and focus can fail only there.
- "The image loaded" isn't "it looks right": two logos loaded and were cut off.
- Write to storage in the tap, not after the redraw. A form reads its box on submit.
- Playwright's `addInitScript` runs on every reload and wipes what the app saved.
- The newest Playwright looks for its own Chromium: point it at `/opt/pw-browsers/chromium`.
- Chrome on Android holds pages to 60 frames a second; only `transform` and `opacity`, on
  the graphics layer, go faster.

## One site leading into another
Use the next app's own first picture, in its own layers, from the first moment. A simpler
drawing that fades into the real one looks broken. Compare the last frame with the app's
first by pixels. Move plain boxes, not parts inside an SVG. Release the app first, then the
site.

## Flutter on the web
- Run `flutter build web` before calling it done: tests never touch that compiler. (`{?key:
  const X}` crashes it in 3.47.8. Find such a thing with copies that differ in one suspect.)
- Each kind of drawing builds a shader the first time it's asked for, and what's under an
  opaque curtain is never drawn: late frames right after an opening. Ask for the few kinds
  you use early (Duel's `DrawAhead`).
- Something half faded gets a layer as big as the screen unless a clip bounds it.
- Text can be measured wrong after the window changes: `reassembleApplication()`, a moment
  after `didChangeMetrics`.
- Your own service worker: also make your own `web/flutter_bootstrap.js` without
  `serviceWorkerSettings`, or Flutter's takes yours away with it.
