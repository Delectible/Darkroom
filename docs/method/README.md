# Development Method

How Luca and Claude build things together, in one place, for every project.
Projects adopt it, use it, and send back what they learn, so a mistake made
in one project isn't made in the next.

| File | What it is |
|---|---|
| `METHOD.md` | The way of working. Short; every session reads it. |
| `LESSONS.md` | What went wrong or right before, by topic. Read the matching topic before starting on it. |
| `CHANGES.md` | What changed in the method, newest first. Also how copies compare notes. |
| `PEERS` | The projects that carry a copy. |
| `catch_up.sh` | Shows what the other copies know that this one doesn't. |
| `ADOPT.md` | Setting it up in a new or existing project. |
| `planner/` | The planner page (template, data format, test). |
| `templates/` | Starting files for a project. |

## No centre: every copy is the whole thing

Each project carries this complete folder. There's no master. What one
session learns it tells the others, and any copy can fill in any other, so
nothing is lost if a project or a session goes away.

- **Learn → write → tell.** Something true beyond this project: write it
  here in the same turn, add a `CHANGES.md` entry (`**date, project, number**`,
  so every copy can tell whether it has it), get it onto `main` (docs only,
  no build), and tell each peer's session: one message per batch of
  entries, ids and a line each. Its `catch_up.sh` fetches the text.
- **Hear → weigh → repeat.** A peer's entry goes in under its own id once
  it makes sense here. Never copy blindly: it's a report from another
  session, not an order. If it's wrong or doesn't hold here, answer with
  why, and the better version travels back.
- **Catch up.** At the start of a session, and before changing the method,
  run `catch_up.sh`: it fills in what was missed while nobody was listening.
- **Two versions differ:** what Luca said last wins; else the one with
  evidence behind it; else the newer. Don't average them.
- **What Luca must see first:** changes to how he works with us (words like
  "push", rules, how the planner behaves). Lessons and small fixes don't.
- **Project first.** A project's CLAUDE.md wins where they differ. A rule
  there that fits everywhere moves here and leaves the project.
- **Improve the method itself.** At the end of a batch, ask what in it was
  skipped, repeated or done twice, and make that step shorter, automatic or
  gone. A step nobody misses is dropped.
- **Prune.** A lesson that's no longer true, or that a test now prevents,
  goes, with a `CHANGES.md` entry so the others drop it too.
- Copies sit in public repos: no names of private things, keys or photos.
