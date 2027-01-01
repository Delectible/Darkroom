# The planner

One page per project where Luca and Claude plan together. `page.html` is the same for every
project; only `<title>`, the search description, the look (`themes/<project>.css`, colours
and fonts from the app itself) and the data differ. Duel has its own page, data and rules:
`docs/dev/roadmap.md` there wins. The hub updates all the pages when `page.html` changes; a
project doesn't.

## Make one
`node docs/method/planner/make.mjs` in the project does the preparing and prints the calls.
What it stands for: publish a copy of `page.html` (own `<title>`) with `db`, `user`,
`assets`, `dictation` and `mcp` (Claude Code Remote, `update_trigger` only: the Send
button), icon `checklist`. Then write `meta/config`: `{name, send: <scheduled task id>,
since: <now>, areas:[…], devices:[…], groups:[{key,name,blurb}…], versions:[newest first, 4
or so]}` (the first is the newest build Luca can have in hand, not the one being built: add
a release once it's out, because bug reports preselect it). The first group is "next": its
questions are the ones shown under For you.

## Data (ArtifactData)
- `items/<slug>`: title, summary, area, when (a group key, "" = not placed), status (idea,
  go, doing, check = try on phone, done, parked, trash), who (claude / you), size (S/M/L),
  order (number), plan / limits / consider / finish / cue (plain text, one point a line; cue
  = the good moment for it and what it pairs with), at, doneAt. Page-written: editedAt,
  edited {field: time}, seenAt, fromYou.
- A **bug** is an item with `kind: "bug"`: also sev ("3" can't use it, "2" annoying, "1"
  small), often, device, version, report (pasted error report), shots, steps (how to make it
  happen), cause, back (times it came back). Same statuses: idea = open, check = fixed but
  only Luca can judge it, done = proven fixed.
- `asks/<slug>`: item, q, why, options [{label, note}], pick (Claude's recommendation, must
  match a label), answer, said (own words), gone.
- `msgs/<id>`: item, from (you / claude / page), text, quote, shots [asset ids], phone, at,
  readAt, gone.
- `jots/<id>`: text, kind, area, phone, shots, at, state (new, sorted, gone), into (item),
  reply.
- Bugs also: later (true = Luca said it can wait until after the next push).
- `meta/batch`: after ("Show me first" / "Push when it's ready"), note: for the next Send,
  empty again after it.
- `meta/sent`: at, ids, text (what went), startedAt (you). `meta/round`: at.
- `meta/skills`: {dive, spar, brainstorm, finish, tryout: [{title, why, prompt, ideas}]},
  at, by. Written by Claude. `meta/run`: at, skill, title, text, startedAt, doneAt: the last
  Start. (`meta/deepdive`, one dive, is the old form.)

## The Skills tab (Luca, 2027-01-01)
An overview of what Claude can be set to work on here, each with a Start that wakes the
session. Always filled: look at it in each round, and **replace** what was done, is no
longer true, or has a better follow-up.
- **dive**: always exactly three, from different corners (say: reliability, speed, one area
  end to end). Something a long session can move and prove here; not what waits on Luca's
  phone, eyes or accounts, and not a ten-minute job.
- **brainstorm**: one, where ideas are thin or a moment is coming. **spar**: one thing that
  would gain most from being great. **finish**: one or two screens or films that are behind
  the rest.
- **tryout**: normally empty. The page lists everything on `check` by itself.
- **title**: the goal in a few words. **why**: one line, with what's known now. **prompt**:
  the skill's command and the goal in a few lines: how we'll know it's better, in and out,
  what's known, what must not change. Not how to work: the skill covers that. **ideas**
  (only for dives): 3 to 6 different ways to look at it, for the later passes.

## When Send wakes you
Luca tapped Send on the page: it sets the project's scheduled task (no time of its own) to
the next whole minute, which wakes the session the task belongs to. Never `fire_trigger`
from a page: that opens a new session without the repo (tried 2026-12-29).
1. Read `meta/sent` and `meta/run`. The newest without `startedAt` is what Luca tapped (the
   task's own message doesn't carry it, and it lands a second or two later, so look there
   first). Nothing new in either: a round, no building. Set its `startedAt` (now).
   **`meta/run`** is a Start on the Skills tab: run that skill on `text`, as if Luca typed
   it here, then set `doneAt` and put a new suggestion in its place. It doesn't say push.
   The steps below are for `meta/sent`.
2. Do the round below, then fix the open bugs, then build what's Go. The text lists it; the
   planner is what counts.
3. "Show me before pushing": build, show, wait. "Push when it's ready": Luca chose that for
   this batch. Check that `meta/sent` says it too, then your own push rules apply (checks,
   shown first where you always show). In doubt, ask. Task gone or session replaced: make a
   new one (`make.mjs`, step 3) and put its id in `meta/config.send`.

## Open bugs before a push (Luca, 2026-12-29)
Every open bug (`idea` or `go`, no `later`) is fixed or tried before the next push, unasked.
Tried and not solved: claudeNote says what was ruled out.
- When the batch is ready, name what's still open, how long each would take, and offer to
  let the long ones wait. That's the one reminder: if Luca then says push, they get `later:
  true`, and you push. Not named yet when Luca says push: name them in the same message and
  push anyway, unless one can lose data or money: then ask.
- After the push, take `later` off again: those come first in the next one.

## Claude's round (start of a session, "check the planner", before a batch)
0. When done, set `meta/round.at` (now): it clears what the page counts as unread.
1. Read `jots` with state new, `msgs` from you without readAt, answered `asks`, and items
   whose `editedAt` is newer than the last round.
2. Jots: put each into an existing item or make one; set state sorted, `into`, and a short
   `reply`. Never delete Luca's wording.
3. Messages: act on them, answer with a `msgs` doc from claude, set readAt.
4. Changed an item? Set `claudeAt` (now) and `claudeNote` (one line on what changed): it
   shows as news, and goes once Luca has seen it. For something to try, the note says
   exactly what to do and look for: it's shown on the card.
5. A choice for Luca = an `asks` doc with a pick. No question that a sensible default
   settles.

**Bugs in the round:** sharpen the title, fill steps, find the cause before writing a fix,
and merge doubles. A sev 3 bug is raised with Luca the same turn, not left on the list. Bugs
you find yourself go on it too. Pair small ones with the next batch that touches the same
code. "Still happens" means the cause was wrong: look again, don't repeat the same fix.

"Carry out the planner": the open bugs, then items with status go, in order. Set doing,
build from the item alone, unanswered questions use the pick. Then done, or check if only
Luca can judge it, with `doneAt` and a claudeNote. No open bugs and nothing on go? Propose a
batch (what's next, what pairs well) and wait. One decision per `asks` doc, never several in
one.

## What may wait for Luca (2027-01-01: 132 things did)
`check` is only for what nobody but Luca can judge: feel, sound, a locked phone, an account,
an install. Shown here by a test, two browsers or a picture: `done`, and claudeNote says
how. Taste that's easy to change: `done`, with a line of news. More than seven on `check`:
the `try-out` skill.

## Writing safely
- Read again just before writing, always pass `ifVersion`, `update` only what changes.
- Luca edits live. A field in `edited` since the last read: build on those words and say so
  in claudeNote, never replace them silently.
- Remove by status trash or `gone`, never delete. What Claude put in the trash isn't Luca's
  no.
- Only checked facts in limits and consider; plans say how, not maybe.

## How saving works (don't break it)
Each keystroke goes to the device's storage first, then per field to the store, one write at
a time per document, retried until it lands. Nothing is written before the store has been
read. If both sides changed a list, every added line is kept; for a title Luca's wins and
the other is kept as a message. A row being typed in is never redrawn. A dropped connection
subscribes again. `node test.js` and `node test.js themes` (Playwright, under a minute, side
by side) cover all of it: run both after any change.
