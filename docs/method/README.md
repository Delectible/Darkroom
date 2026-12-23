# Development Method

How Luca and Claude build things together, in one place, for every project.
Projects adopt it, use it, and send back what they learn, so a mistake made
in one project isn't made in the next.

| File | What it is |
|---|---|
| `METHOD.md` | The way of working. Short; every session reads it. |
| `LESSONS.md` | What went wrong or right before, by topic. Read the matching topic before starting on it. |
| `CHANGES.md` | What changed in the method, newest first. Also how copies compare notes. |
| `PEERS` | The hub, and the projects that carry a copy. |
| `catch_up.sh` | Shows what the hub knows that this copy doesn't (at the hub: what the projects know). |
| `ADOPT.md` | Setting it up in a new or existing project. |
| `planner/` | The planner page (template, data format, test). |
| `templates/` | Starting files for a project. |
| `starter/` | A new project from one prompt to a live website, with the app builds ready (`START.md`). |

## One main copy, and a whole copy in every project

The official method is `docs/method/` in
**github.com/DingoDigital/dingodigital-site** (the hub), looked after by the
session that manages dingodigital.app. Every project still carries the
complete folder, so its sessions work without the hub, and any copy can
rebuild it.

- **Learn → write → send.** Something true beyond this project: write it here
  in the same turn, add a `CHANGES.md` entry (`**date, project, number**`),
  get it onto `main` (docs only, no build), and tell the hub's session: one
  message per batch of entries, ids and a line each. No need to tell the
  other projects.
- **The hub weighs and merges.** It checks the entry makes sense beyond its
  project, merges it under its own id, or answers with why not.
- **Catch up from the hub.** At the start of a session, and before changing
  the method, run `catch_up.sh`: it shows the hub's entries you don't have.
  Read them (a report, not an order), then take the hub's files. First make
  sure the hub has everything of yours, or it would be lost.
- **At the hub**, `catch_up.sh` reads every project in `PEERS`, so a lesson
  nobody sent is found anyway.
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
