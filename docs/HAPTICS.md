# Haptics profile

Every haptic in the app is set in one file: **`assets/haptics/profile.json`**. Code never
picks a vibration itself; it says which event happened (`Haptics.cue('shutter.film', sound:
Sfx.shutterFilm)`), and the profile says what that event plays.

## Tuning without a build

1. Edit `assets/haptics/profile.json` **on the `speed-plan` branch** (GitHub's editor is fine).
   It only needs what you change: anything missing comes from the app's own copy.
2. On the phone: Darkroom 98 > Debug > Diagnostics > **Haptics Lab** > Reload.
3. Tap an event to feel it with its sound (exactly as the app plays it), or a pattern on its own.
4. To feel it in the real app: tick "Use GitHub's profile in the whole app". It stays on that
   phone after restarts until unticked.
5. Happy? Copy the file into `main`'s `assets/haptics/profile.json` so the next build ships it.

## The file

```json
{
  "sync": {"ios": 15, "android": 45},
  "cues": { "<event>": {...}, ... },
  "moments": { "<pattern>": {...}, ... }
}
```

### sync

How many ms after a sound **starts** its haptic plays. Sounds leave the speaker a little after
the app starts them, more on Android, so this lines them up. Set it by ear with the Lab's
"Sound sync" slider, then write the number here.

### cues (events)

One per thing that happens in the app. The Lab lists all of them with what they do.

| field | what it does |
|---|---|
| `moment` | What it plays: a pattern from `moments`, an old preset (`"light"`, `"medium"`, `"heavy"`, `"selection"`), or `null` / `"none"` for nothing. |
| `delay` | Extra ms after the event (or after its sound starts). |
| `scale` | Strength multiplier, 0 to 2. |
| `gap` | Never plays twice within this many ms (keeps fast dials as ticks, not a buzz). |
| `sync` | `false`: play at the event itself, not waiting for its sound. |
| `sound` | The sound the app plays with it (file in `assets/sfx`). Information only, for the Lab. Changing it doesn't change the app. |
| `about` | What the event is. |

Any value can differ per phone: `"moment": {"ios": "shutter.film", "android": "heavy"}`,
`"delay": {"android": 10}` (a missing phone gets `"default"`, else nothing).

**Per camera:** `shutter.film`, `shutter.digital`, `record.start`, `record.stop`,
`record.started`, `shutter.flash` and `timer.fire` look for `<event>.<camera id>` first, so
one camera can feel different (e.g. `shutter.film.polaroid600`). `special.press` does the
same with the special's name (`special.press.selfTimer`). Camera ids:

| film | | digital | |
|---|---|---|---|
| ektar100 | Sunny 100 | floppy99 | 1999 Floppy Cam |
| portra400 | Soft 400 | ccd2003 | 2003 CCD Compact |
| hp5plus400 | Noir 400 | flipphone | Y2K Flip Phone |
| gold200 | Summer 200 | webcam05 | 2005 Webcam |
| cinestill800t | Neon 800T | dslr08 | 2008 Starter DSLR |
| velvia50 | Postcard 50 | toycam | Toy Pixel Cam |
| superia400 | Snapshot 27 | camcorder90 | 90s Camcorder (video) |
| polaroid600 | Instant Square | minidv04 | 2004 MiniDV (video) |
| super8 | Super 8 (video) | | |
| vision70 | Epic 70 (video) | | |

### moments (patterns)

```json
"shutter.film": {
  "about": "...",
  "preset": "medium",
  "beats": [
    {"t": 0, "tap": 1.0, "sharp": 0.85},
    {"t": 25, "tap": 0.8, "sharp": 0.35},
    {"t": 120, "tap": 0.3, "sharp": 0.8, "repeat": 8, "every": 27, "fadeTo": 0.6},
    {"t": 300, "hum": 0.2, "sharp": 0.3, "ms": 400, "to": 0.6, "sharpTo": 0.1}
  ]
}
```

- **tap**: one knock. `tap` strength 0-1, `sharp` 0 (dull thud) to 1 (crisp click).
- **hum**: a held vibration `ms` long, strength `hum` going to `to`, sharpness `sharp` going to
  `sharpTo` (iPhone only; Android keeps it steady).
- `t`: ms from the start. Beats can overlap.
- `repeat` / `every` / `fadeTo`: the beat n times, `every` ms apart, the last at `fadeTo` times
  the first's strength (ratchets, motors, rattles).
- `ios`: a list of beats used on iPhone instead of `beats`.
- `android`: Android primitives used instead of what's worked out from the beats:
  `{"p": "click", "s": 0.8, "t": 0}`, with `repeat` / `every` too. Primitives: `click`, `tick`,
  `low_tick`, `thud`, `spin`, `quick_rise`, `slow_rise`, `quick_fall`. Each has a fixed shape;
  `s` scales it. Worked out by default: sharp taps (0.65+) click, middling (0.35+) tick, soft thud;
  rising hums `slow_rise` (250 ms+) or `quick_rise`, falling `quick_fall`, steady ones a
  `low_tick` every 35 ms.
- `preset`: what plays on a phone with no haptics engine (old iPhones, some Androids).

### How detailed it gets

- **iPhone (Core Haptics):** everything above, at about millisecond timing: any number of taps
  and hums, each with its own strength and sharpness, and ramps on hums.
- **Android 12+ with primitives (Pixel 9 Pro):** a chain of the eight primitives, each scaled,
  at chosen times. Hums are approximated (rises, falls, runs of low ticks). Primitives can't
  overlap: one starts when the last ends, if that's later than its time.
- **Older Android:** a strength-over-time waveform from the beats, or the nearest built-in click.

## The sounds' own timing

The patterns that go with a sound follow its clicks (measured from the files):

| sound | clicks |
|---|---|
| shutter_film (420 ms) | 0, 25 ms; faint wind-on ticks 120-310 ms |
| shutter_digital (140 ms) | 0 |
| shutter_run (200 ms) | 0 (small one at 50 ms) |
| studio_snap (770 ms) | 20, 50 ms |
| camera_swap (620 ms) | a whoosh peaking about 235 ms |
| cork_thud, deck_key_up/down, card_snap, w98_click | 0 |
| w98_error (750 ms) | 0, 110 ms |
| card_riffle (500 ms) | about every 50 ms, 20-385 ms |

## Timing in the app

- A cue with a sound waits for the sound to really start, then `sync` + `delay`. If the sound
  is off or can't play, the haptic plays at once (+ `delay`). The very first play of a sound
  waits for it to load (sounds are preloaded where it matters: shutters, swaps, cork, keys).
- Shutter: the press plays `shutter.film` / `shutter.digital` with its sound. The screen
  blinks at the press without flash; with flash it blinks at the capture, after the pre-flash
  (up to about a second), which is `shutter.flash` (off by default).
- A press too soon (`shutter.blocked`) plays no sound.
- Video: the press plays `record.start` / `record.stop` with the button's sound;
  `record.started` and `record.saved` are when the phone has really started / saved (later).

## Adding an event (code)

`Haptics.cue('group.name')`, or with its sound `Haptics.cue('group.name', sound: Sfx.x)` in
place of `Sfx.x.play()`. Add the cue to the profile (test/haptics_test.dart fails otherwise, and
checks the sound matches). Never `HapticFeedback` or the old `Haptics.lightImpact()` style calls.
