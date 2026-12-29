# The planner

One page per project where Luca and Claude plan together. `page.html` is
the same for every project; only `<title>`, the search description, the look
(`themes/<project>.css`, colours and fonts from the app itself) and the data
differ. Duel has its own page (`docs/dev/roadmap.md` there) with the same rules.

## Make one
`node docs/method/planner/make.mjs` in the project does the preparing and prints
the calls. What it stands for: publish a copy of `page.html` (own `<title>`) with
`db`, `user`, `assets`, `dictation` and `mcp` (Claude Code Remote,
`update_trigger` only: the Send button), icon `checklist`. Then write
`meta/config`: `{name, send: <scheduled task id>, since: <now>, areas:[…], devices:[…], groups:[{key,name,blurb}…],
versions:[newest first, 4 or so]}` (the first is the newest
build Luca can have in hand, not the one being built: add a release once it's
out, because bug reports preselect it). The first group
is "next": its questions are the ones shown under For you.

## Data (ArtifactData)
- `items/<slug>`: title, summary, area, when (a group key, "" = not placed),
  status (idea, go, doing, check = try on phone, done, parked, trash), who
  (claude / you), size (S/M/L), order (number), plan / limits / consider /
  finish / cue (plain text, one point a line; cue = the good moment for it
  and what it pairs with), at, doneAt. Page-written:
  editedAt, edited {field: time}, seenAt, fromYou.
- A **bug** is an item with `kind: "bug"`: also sev ("3" can't use it, "2"
  annoying, "1" small), often, device, version, report (pasted error report),
  shots, steps (how to make it happen), cause, back (times it came back).
  Same statuses: idea = open, check = fixed and waiting for his "Works".
- `asks/<slug>`: item, q, why, options [{label, note}], pick (Claude's
  recommendation, must match a label), answer, said (own words), gone.
- `msgs/<id>`: item, from (you / claude / page), text, quote, shots [asset
  ids], phone, at, readAt, gone.
- `jots/<id>`: text, kind, area, phone, shots, at, state (new, sorted,
  gone), into (item), reply.
- Bugs also: later (true = Luca said it can wait until after the next push).
- `meta/batch`: after ("Show me first" / "Push when it's ready"), note: for the
  next Send, empty again after it.
- `meta/sent`: at, ids, text (what went), startedAt (you). `meta/round`: at.

## When Send wakes you
Luca tapped Send on the page: it sets the project's scheduled task (no time of its
own) to the next whole minute, which wakes the session the task belongs to. Never
`fire_trigger` from a page: that opens a new session without the repo (tried 2026-12-29).
1. Read `meta/sent`: `text` is what went (the task's own message doesn't carry
   it, and it lands a second or two later; so look there first, also when that
   message says "no line follows"). Nothing new there: a round, no building. Set its `startedAt` (now), so the
   page says you started.
2. Do the round below, then fix the open bugs, then build what's Go. The text
   lists it; the planner is what counts.
3. "Show me before pushing": build, show, wait. "Push when it's ready": Luca
   chose that for this batch. Check that `meta/sent` says it too, then your own
   push rules apply (checks, shown first where you always show). In doubt, ask.
Task gone or session replaced: make a new one (`make.mjs`, step 3) and put its
id in `meta/config.send`.

## Open bugs before a push (Luca, 2026-12-29)
- Every open bug (`idea` or `go`, no `later`) is fixed, or a fix is tried,
  before the next push. No need to be asked. Tried and not solved: say so in
  claudeNote, with what was ruled out.
- Luca says push and some are still open: say so **once**, which ones and how
  long each would take. What Luca says can wait gets `later: true`; then push.
  Luca just says push again: the rest gets `later: true` too, push.
- Something will take long: say it early, offer to put it off.
- After the push, take `later` off again: those come first in the next one.

## Claude's round (start of a session, "check the planner", before a batch)
0. When done, set `meta/round.at` (now): it clears what the page counts as unread.
1. Read `jots` with state new, `msgs` from you without readAt, answered
   `asks`, and items whose `editedAt` is newer than the last round.
2. Jots: put each into an existing item or make one; set state sorted,
   `into`, and a short `reply`. Never delete his wording.
3. Messages: act on them, answer with a `msgs` doc from claude, set readAt.
4. Changed an item? Set `claudeAt` (now) and `claudeNote` (one line on what
   changed): it shows as news, and goes once Luca has seen it. For something to
   try, the note says exactly what to do and look for: it's shown on the card.
5. A choice for him = an `asks` doc with a pick. No question that a
   sensible default settles.

**Bugs in the round:** sharpen the title, fill steps, find the cause before
writing a fix, and merge doubles. A sev 3 bug is raised with him the same
turn, not left on the list. Bugs you find yourself go on it too. Pair small
ones with the next batch that touches the same code. "Still happens" means the
cause was wrong: look again, don't repeat the same fix.

"Carry out the planner": items with status go, in order. Set doing, build
from the item alone, unanswered questions use the pick. Then check (needs
his phone) or done, with `doneAt` and a claudeNote.
Nothing marked go? Propose a batch (what's next, what pairs well) and wait.
One decision per `asks` doc, never several in one.

## Writing safely
- Read again just before writing (long jobs: he may have edited meanwhile),
  always pass `if_version`, and `update` only the fields that change.
- He edits live. If a field is in `edited` since the last read, build on
  his words and say so in claudeNote; never replace them silently.
- Remove by status trash / `gone`, never delete.
- Page and data are separate: republishing never touches the data.
- Only checked facts in limits and consider; plans say how, not maybe.

## How saving works (don't break it)
Each keystroke goes to the device's storage first, then per field to the
store, one write at a time per document, retried until it lands. Nothing is
written before the store has been read. If both sides changed a list, every
added line is kept; for a title his wins and the other is kept as a message.
A row being typed in is never redrawn. A dropped connection subscribes again.
`node test.js` and `node test.js themes` (Playwright, under a minute, side by
side) cover all of it: run both after any change.
