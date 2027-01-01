---
name: try-out
description: Clear a product's "try it" list. Claude proves everything it can by itself, and what's left becomes one short walk on Luca's phone. Use when Luca asks what to test, try or check, says "try-out", or has just got a new build, and by yourself in a planner round when more than seven things wait to be tried.
---
# Try-out

Luca's phone time is the scarcest thing there is. On 2027-01-01, 132 things in seven apps
waited to be tried; most of them a test could have settled. **A good one: five minutes, one
go, and the list is empty.**

## 1. Collect
Every item with status `check`, any other whose `claudeNote` asks Luca to try something, and
what was asked in the chat. Look at which build Luca has in hand (`meta/config.versions`,
the live site): what isn't in it can't be tried yet, so it isn't asked.

Then run the project's own checks once: they settle most items. Look by hand only at what
they don't cover, **used the way the "done when" says**: a test of one part can be green
while the whole is broken (a keyboard test without an opponent hid two bugs). On the live
site only look; what saves something runs on a local build.

## 2. Settle what you can, one by one
| The item | Then |
|---|---|
| Its "done when" can be shown here: rules, sums, two players, a wait, a lost connection, a layout, a page that opens | Show it: a test, two browsers, the live site, a picture. `done` |
| Luca has used it since, and said so or clearly built on it | `done` |
| Only taste is left (an opinion, not touch, speed or sound), and it's easy to change | `done`, with one line of news: what it is now, and that one word changes it |
| Only use over weeks can show it ("in your next five games") | The built part is tested: `done`, or out of the walk with `cue` |
| Half of it can be shown here | Split it: settle that half, and only the rest walks |
| Needs someone or something that isn't there (a second person, a car, a date) | Out of the walk; `cue` says when it can be tried |
| Only shows on the real thing: how it feels, sound, a locked screen, the camera, an account, an install | The walk |

`claudeNote` says honestly how it was settled ("a test plays it with two players"), never
"works" for what nobody has seen. Anything that can lose data or money is proven twice or
stays. Something turns out broken: it's a bug again. Luca is waiting for an answer: send the
walk without it, name the bug in one line, then fix it.

## 3. The walk
**Seven steps at most, one device, about five minutes.** The first step is the most
important, as Luca may stop halfway; the rest in the order of the screens, so nobody goes
back and forth. Things on the same screen are one step. More than seven: the rest waits for
a later walk, and the planner says so.
- Each step is what to do and what should happen, in one or two short lines: "Start two
  climbs of 1 minute, close the app. Each end makes a sound."
- Everything is ready beforehand: the right build, a link that opens in the right place,
  something to try it on. Waiting time is filled with the next step.
- Every button named has been seen in the build Luca has. Nothing technical, no "see if it's
  okay": say what right looks like.

Send it as one numbered message, with the version to have. The cards on the planner get the
same words (`claudeNote`) and the same `order`, so it can be done from there too.

## 4. The answer
Any words do: "2 stutters, rest fine". What's named is a bug, made to happen here before
it's fixed. "All fine" settles the walk. If Luca says where the walk stopped, the rest
stays. No answer: don't ask again. The walk's first open step goes along with the next
message about a new build, once.

## 5. Learn
What did Luca find that could have been found here? Add that test, or that look to
`docs/method/finish/SKILL.md`. Next time the walk is shorter.
