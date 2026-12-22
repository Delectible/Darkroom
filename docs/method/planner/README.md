# The planner

One page per project where Luca and Claude plan together. `page.html` is
the same for every project; only `<title>`, the search description and the
data differ.

## Make one
Publish a copy of `page.html` (own `<title>`) with
`capabilities: {"db":{},"user":{},"assets":{},"dictation":{}}`, icon
`checklist`. Then write `meta/config`:
`{name, areas:[…], devices:[…], groups:[{key,name,blurb}…]}`. The first group
is "next": its questions are the ones shown under For you.

## Data (ArtifactData)
- `items/<slug>`: title, summary, area, when (a group key, "" = not placed),
  status (idea, go, doing, check = try on phone, done, parked, trash), who
  (claude / you), size (S/M/L), order (number), plan / limits / consider /
  finish / cue (plain text, one point a line; cue = the good moment for it
  and what it pairs with), at, doneAt. Page-written:
  editedAt, edited {field: time}, seenAt, fromYou.
- `asks/<slug>`: item, q, why, options [{label, note}], pick (Claude's
  recommendation, must match a label), answer, said (own words), gone.
- `msgs/<id>`: item, from (you / claude / page), text, quote, shots [asset
  ids], phone, at, readAt, gone.
- `jots/<id>`: text, kind, area, phone, shots, at, state (new, sorted,
  gone), into (item), reply.
- `meta/batch`: after ("Show me first" / "Push when it's ready"), note.

## Claude's round (start of a session, "check the planner", before a batch)
1. Read `jots` with state new, `msgs` from you without readAt, answered
   `asks`, and items whose `editedAt` is newer than the last round.
2. Jots: put each into an existing item or make one; set state sorted,
   `into`, and a short `reply`. Never delete his wording.
3. Messages: act on them, answer with a `msgs` doc from claude, set readAt.
4. Changed an item? Set `claudeAt` (now) and `claudeNote` (one line on what
   changed): that's what shows as "New from Claude".
5. A choice for him = an `asks` doc with a pick. No question that a
   sensible default settles.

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
`node test.js` (Playwright, ~40 s) covers all of it: run it after any change.
