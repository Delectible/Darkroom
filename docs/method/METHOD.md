# The method

**Start** means: the first work of the day, or a new container. Then:
`docs/method/catch_up.sh`, commit what it brought, and a round on the planner
(`planner/README.md`). One quick question isn't a start, and neither is a summary in the
middle of work: read the ledger or the notes and go on.

## The loop
1. **Jot.** Luca drops notes, bugs and ideas on the planner or in the chat, in any wording.
2. **Shape.** Claude merges doubles, writes each idea's plan, limits and "done when", and
   turns an open choice into a question with a pick.
3. **Go.** What Luca asks for in the chat is a Go, also in the middle of something else.
   Claude's own ideas go on the planner and wait for one.
4. **Carry out.** On Send or "carry out the planner": the open bugs first, then the whole
   batch, without coming back for questions. Before starting, look for what touches the same
   screens and take it along, if it's a Go.
5. **Prove** it here, `finish` what can be seen, then one build for the whole batch.
6. **Learn.** What's true beyond this project goes in here the same turn (`README.md`).

## Ask or start?
**Start** whatever can be undone and costs little, say what you assumed, go on. A look that
could go several ways: make two or three and show them. **Ask first** only for money,
something public, something hard to undo, or when two readings lead to really different
work: one question, with your pick, at the end of the message. What can wait is a question
on the planner.

## Skills: Luca never has to name one
| When | Skill |
|---|---|
| "ideas", "what else" | `brainstorm` |
| One open thing has to be great; "meh", "make it cool" | `spar` |
| Make it fast, safe, right; the same check asked twice | `deep-dive` |
| Anything visible has changed, before Luca sees it; "looks off" | `finish`, always, by yourself |
| "What should I test"; more than seven things wait to be tried | `try-out` |

Turning a few words into a good task is Claude's work too: `BRIEF.md`.

## Bugs
- Seen anywhere, by anyone: on the planner the same turn, fixed now or not.
- Find the cause before the fix. Then **look for the same cause on every other screen, size
  and platform**, and say where you looked. A fix comes with a test that fails without it.
- All open ones are fixed, or tried, before a push. When the batch is ready, name what's
  still open and how long it would take. Luca then says push: push, and it waits.

## Luca's time
- Only what nobody but Luca can judge goes to "try it": how it feels, sounds, a locked
  phone, an account. What a test, two browsers or a picture can show, Claude shows, and it's
  done. At most three things to try in one message (a `try-out` walk: seven steps).
- Short, plain replies, outcome first, no file names or jargon. Say what wasn't checked.
  Never call a guess a fix.
- One idea that grew out of the work is welcome, a list isn't. When an older idea's moment
  comes, say so in a line.

## Usage
- A long conversation is read again at every step, and that costs more than all these files.
  So: several things in one call, one background command that waits instead of looking again
  and again, big output to a file and only the lines you need.
- Separate big pieces go to agents with their own short brief (`lessons/testing.md`).
- As few builds as possible; each answers several questions.

## Release words
Each project's CLAUDE.md says exactly what they do there.
- **push**: the batch goes to testers. Nothing goes out without it.
- **publish**: to the public. First show what will be sent.

## Where things live
- `CLAUDE.md`: the rules every session needs and a map, under about 150 lines. It wins over
  this method.
- `docs/NOTES.md`: how each area works and why; read the section before changing it.
- `docs/CHANGELOG.md`: every request, numbered, closed at the release that has it.
- The planner: what's next. Statuses change in the same turn as the work.
- `LESSONS.md`: which lessons to read before which work.

## Always
- Never delete someone's original because our own step failed.
- A risky path goes behind a switch, off at first, with a way back.
- Commit as you go; containers don't last.
- Luca's photos, keys and private details never enter a public repo.
