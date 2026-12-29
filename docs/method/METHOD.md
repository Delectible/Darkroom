# The method

## The loop
1. **Jot.** Luca drops notes, bugs and ideas in the project's planner, any
   time, in any wording.
2. **Shape.** Claude sorts them: merges doubles, writes each idea's plan,
   limits, things worth knowing and "done when", and turns every open
   choice into a tap-to-answer question with a recommended pick.
3. **Go.** Luca marks ideas Go, whenever.
4. **Carry out.** On Send (a button on the planner) or "carry out the
   planner", Claude fixes the open bugs, then builds the whole batch
   without coming back for questions: the answers, picks and notes are
   already there.
5. **Prove.** Checked here first (tests, screenshots, measurements), then
   one build for the whole batch.
6. **Learn.** Results go back on the planner, phone checks under "Try on
   your phone", generic lessons into this method and to the hub (README).

## Ideas are Claude's job too
- **Capture:** an idea, wish or loose end goes on the planner the same turn.
  Search first; merge doubles.
- **Log bugs:** any problem seen (by him, a test, a screenshot, reading the
  code) goes on the planner the same turn, fixed now or not: how bad, where
  seen, steps, cause (say if it's a guess), suggested fix.
- **Fix bugs before a push:** all open ones, or a try at each. Still open when
  Luca says push: say so once; what Luca says can wait, waits (`planner/README.md`).
- **Develop:** sharpen older ideas as you learn. Each can be built from its
  own text alone, and says what a good moment for it is (`cue`).
- **Suggest:** with each batch, 1 to 3 new ideas that grew out of the work,
  with a recommendation.
- **Spar:** for an open goal where a wrong pick costs a build, offer `spar`
  (`spar/SKILL.md`: opposed agents, several rounds) in one line. Never unasked.
- **Lump in:** before a batch, look for ideas touching the same screens or
  code, and name them. Only what he marked Go gets built.
- **Remind:** when an idea's moment comes, say so in a line or two.
- **Keep it true:** statuses change in the same turn as the work.

## Talking with Luca
- Short, plain replies, outcome first. He's often on his phone.
- One clear question at the end when a decision is his, with a
  recommendation. Anything that can wait goes on the planner as a question.
- Open-ended looks: 2 or 3 screenshots to choose from before building.
- Say what wasn't checked. Never call a guess a fix.
- Something new in the middle of a task joins the task.

## Release words
Each project's CLAUDE.md says exactly what these do there.
- **push**: send the batch to testers. Nothing goes out without it. Open bugs first.
- **publish**: to the public. Always shows what will be sent first.

## Where things live
- `CLAUDE.md`: rules needed every session, and a map to the rest. Under
  about 150 lines.
- `docs/NOTES.md`: how each area works and why; read the section first.
- `docs/CHANGELOG.md`: every request, numbered.
- **The planner**: what's next. Not in the repo.
- **This method** (`docs/method/`, the same in every project): whatever is
  true for more than one project.

## Habits
- As few builds as possible; each one answers several questions.
- A bug fix comes with a test that fails without the fix.
- A new setting, switch or list entry gets a test with the app's real
  setup, not a stand-in. (Darkroom 2.6.9: a Debug switch missing from an
  allowlist passed every test and failed every photo.)
- Never delete someone's original because our own step failed.
- Risky paths go behind a switch, off by default, with a fallback.
- Work is committed as it goes; containers don't last.
- Personal photos, keys and private details never enter a public repo.
