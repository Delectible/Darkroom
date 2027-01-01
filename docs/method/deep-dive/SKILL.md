---
name: deep-dive
description: One long session on one goal, layer after layer, checked at every step, until looking further stops paying off. Use when Luca says "deep dive" (with or without a goal), or asks for something to be gone through thoroughly while Luca is away ("I'll be asleep, make it fast"), or asks again for a check that was already done and still finds problems. For many new ideas use brainstorm; for one open question argued out by opposed agents use spar.
---
# Deep dive

Any words will do, or none: "deep dive", "make it fast, I'm off to bed", "check it again".
The test of a good one: **Luca asks the same thing again the next day, or just uses it, and
finds nothing.** So a first list of fixes is the beginning, not the result. "Thorough",
"keep going" and "take your time" are in the word already.

## 1. The goal, while Luca is still here
`docs/method/BRIEF.md`, steps 1 to 4, with the findings of the last dives. No goal, or only
"make sure it's all good": take the best of the three on the planner's Skills tab
(`meta/skills`; none there: choose by what could hurt most if it's wrong) and give the rest
one light look. If something would clearly gain more by now, take that. Put right what's
off, and say in a line what you made of it:

- **too wide** ("improve everything"): choose the two or three areas where Luca's last
  requests and bugs cluster, and do those to the bottom. The rest gets one light look.
- **too narrow** ("make this button faster" when the whole screen is slow): take the cause.
- **aimed at the wrong thing**: say what's really behind it, with what you've seen.
- **a ten-minute job**: do it, then start on the better goal beside it.
- **not possible to check here** (a real phone, an account): do the part that is, and
  collect the rest in one short list for Luca.

**Then start at once.** Luca is often already leaving: spend two minutes finding what only
Luca can give, send the message, and collect the rest afterwards. An answer that comes later
is worked in. Anything that must be allowed, signed in or answered by Luca is found and
asked for **now**, not at 3 am.

**Usage is low, or the goal is small:** the same, with a map of the five daily paths, one
pass by hand, one fresh reader, and the last fixes read once. Say that it was the small one.

## 2. A ledger
One file outside the repo (the scratchpad), and its short form where the project keeps its
state, committed. It holds the goal, the map, every measurement, every finding (found,
cause, fixed, proven, or left and why), what was tried and didn't help, and which pass
you're in. Write it as you go: a long session gets summarized and containers end. After
either, the ledger is read first.

## 3. The map
List **everything** the goal touches before fixing anything: each screen, path, file kind,
size, device, state (empty, one, thousands; first start; offline; dark; turned; big letters;
an old version's data). That list is what "all of it" means here. A part that's left out is
written down as left out. Mark the five paths Luca uses daily and the three places that can
lose something: those come first. Don't write out every combination; that's what the player
below is for.

Then a **baseline**: a way to measure or prove it that can be run again, in numbers or in
tests, with life-sized (made-up) data. "It feels faster" isn't one. Where nothing can
measure it yet, building that is the first job.

**The strongest tool is a player with an outside record:** a script that uses the thing like
a person, thousands of steps with everything that can happen mixed in, and keeps its own
plain list of what should be true. Each run has a number, so a failure can be played again.
Build one wherever the goal has states, files, devices or turns (in Ark it found faults that
reading and tests had missed).
- The record works the truth out from what was done, never with the app's own code: else
  both are wrong together.
- A stand-in for the phone, the server or a plugin follows the real one's rules, read in its
  source: the same id replaces, calls overlap, it stops halfway. A kind one hides the bug.

## 4. Passes
Each pass goes over the map once, in this order:
1. **Look**: measure, run, read, take pictures and really look at them. Collect; don't fix
   yet, except what's proven to lose something: that at once.
2. **Ask why** until the cause is one that explains all of it. The same mistake is then
   looked for **everywhere** in the project, not only where it showed.
3. **Fix** the biggest first, one at a time, the simplest way that lasts. A bug gets a test
   that fails without the fix.
4. **Prove** it with the same measurement, and check that nothing beside it got worse. What
   didn't help is taken out again, not left in.
5. **Write it down**, commit to the working branch. Every commit works by itself.

**No two passes in a row look the same way.** The second search with the same eyes finds
nothing, and that proves nothing. **Never left out:**
- **By hand.** Do the ordinary things in the running app, with real taps, drags, keys and
  typing, several in a row without starting over: write, mark, change, undo, leave, come
  back. Look at every message that appears. (The day after Ark's first dive, with all its
  numbers better, Luca still met bold that stuck and a message at each save.)
- **Your own fixes.** What did they break, and what did they make visible? Go over them each
  pass; after the very last change a new reader gets only the changes, and looks for the one
  that's wrong. (That's how Ark's wrong deletion was found.)
- **A layer down**, wherever the goal leans on a plugin, the system or a server: read what
  it really does with what you give it. Biggest finds, seldom looked for.
- **Fresh eyes.** An agent that gets the goal and the map, **not** your findings. One at a
  time, each with other glasses, after a round of fixes. Check what it says before believing
  it. Count what holds: 12, 11, 8, 7, 4, 2, 2 in one dive. That falling row says how much is
  left better than any feeling. Usually three to five in all; more only while they still
  find what matters.

Then the ones that fit:
- the worst case: huge, empty, broken, interrupted, twice at once, no connection, a slow
  machine
- years of use, an old version's data, two devices that disagree
- the code from below: every caller, every timer, everything that holds on or never lets go
- what happens when nothing happens: left alone for an hour, in a pocket
- the other way round: assume that it's still bad, and prove it

## 5. When to stop
**Diminishing returns** means all of these, not a feeling:
- Every part of the map was looked at, by at least two different ways of looking, one of
  them by hand where it can be touched.
- **Two passes in a row**, with different glasses, one of them fresh eyes, found nothing
  that Luca would notice or that could lose something. Smaller things are fixed, but don't
  start the count again.
- The last change was read by someone who didn't make it.
- What's left is written down, each with why it isn't worth it, or what it needs.

Before that, "the big things are done" is the sign to go a layer deeper. After that, stop,
even if hours are left: no fixes for the sake of fixing, no change of taste that nobody
asked for. Then take what's left of the time only for something Luca named. A time Luca
gives is the latest end, not a target. Leave its last part for the whole test run, a real
build if the project allows one without a release (slow build machines show faults that fast
ones hide), and the report. Usage running low ends it properly too: commit, ledger, report.

## 6. Going on alone
- Don't end the turn to report progress or to ask "shall I go on?". The answer is yes. A
  short line now and then says where you are.
- Something is stuck: try two other ways, write it down, go on with the next part. One
  blocked thing never stops the dive.
- Something runs long (a build, a test): one background command that waits, and work on
  another part meanwhile. Looking again and again reads the whole conversation each time.
- A choice that's Luca's (how it looks or behaves, dropping a feature): take the one that's
  easy to undo, or leave it, with a question on the planner and your pick.
- Where sessions can be put to sleep, one reminder to yourself (`send_later`) picks the work
  up from the ledger. Remove it at the end.
- **More time isn't more permission.** Nothing is pushed, published, sent, bought or deleted
  because Luca is away. The project's rules and limits hold: never loosen a test or a limit
  to get a better number.
- Something found outside the goal goes on the planner. Fix it only if it's dangerous.

## 7. Tell Luca
Short, for a phone, most important first:
- **Before and after** in numbers, or what works now that didn't.
- The three findings that mattered most, in plain words.
- What was left and why. What only a phone can show is "not proven", never "fine": one short
  list to try.
- How it ended: "two passes found nothing more", or honestly "time ran out, this part of the
  map wasn't reached".
- The one question or word that's needed from Luca, if any.

Then put a new suggestion in its place on the planner (`docs/method/planner/README.md`, "The
Skills tab"): what you now know would gain most.

**Learn from it.** When Luca reports something in the area within days, it's a miss of the
dive: find out which way of looking would have shown it, and add that above, in place of a
weaker line. What's true for other projects goes into the matching `lessons/` file
(`docs/method/README.md`).
