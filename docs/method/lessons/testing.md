# Testing, finding faults, speed, agents

## Tests
- A new test for a fix: break the fix once and run it. New tests have passed with and
  without the fix.
- **A kind stand-in hides the bug.** A fake that signs in at once, a clock that never jumps,
  a notification that never replaces another: copy the real one's rules from its source. A
  new setting gets a test with the app's real setup (a Debug switch missing from an
  allowlist passed every test and failed every photo).
- A test that fails now and then is a finding: two of three were real bugs. Slow build
  machines show faults a fast one hides.
- Rules hang on state, not on the clock, where they can: in widget tests `DateTime.now`
  doesn't move with `pump()`.
- Most red builds came from a new overlay or a layout breaking on one screen size, not from
  logic: test every screen in the smallest upright and sideways size.
- Lock gains in with ceilings: reads per server call, frames asked for at rest, widgets
  rebuilt per change.

## Finding what nobody reported
- **Made-up people with a number** (Ark's `test/years.dart`, Duel's `storm.dart`): thousands
  of mixed steps, an outside record that shares no code with the app, compared after each
  step. Everything random comes from the run's number, new ids too, or a fault can't be
  looked at again. Keep the player as complete as the app, or it reports what it lacks.
- Each fix makes the next kind of fault visible. Then somebody reads it all who doesn't know
  the findings.
- Ask of every rule: and if they've already left, have nothing, or are away? Three different
  things, often taken for one.
- Reproduce by simulation, not by guessing: several sizes, pictures every few hundred ms,
  and a check per frame (boxes that overlap). Then look at the pictures.
- Keep a log in the app that outlives restarts, with a Copy report button: a session far
  away sees nothing else.

## Speed
- Measure first, without a build where possible: a switch in the app, a plan the app fetches
  from a branch (Darkroom's `speed-plan`). Else ship the measuring along with the next real
  change.
- A slow frame nobody can explain: have the report name what ran during it.
- Count calls to the phone while the screen is at rest. (A sound package asked Android for
  every player's position on every frame, for ever.)
- Frame times arrive late, in batches: match them by `frameNumber`, and judge by the
  screen's own rate (8.3 ms at 120 Hz).
- An opening waits only for what the first screen needs, with a short limit.

## Agents and big edits
- A separate big piece goes to an agent in its own worktree: goal, files to read, files not
  to touch, tests to run, commit, report. It starts from `main`: tell it to merge the work
  branch first. Give each its own files. Analyze after every merge: a clean merge has failed
  to compile. Look at its pictures before believing "fixed".
- Scripted edits: replace an exact text that's asserted to be there once; look at `git diff
  --stat` before committing.
