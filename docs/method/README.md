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
| `spar/` | Opposed agents that develop an idea over several rounds (`/spar`). |
| `planner/` | The planner page (template, looks, data format, rules, test). |
| `templates/` | Starting files for a project. |
| `starter/` | A new project from one prompt to a live website, with the app builds ready (`START.md`). |

## One main copy, and a whole copy in every project

The official method is `docs/method/` in
**github.com/DingoDigital/dingodigital-site** (the hub), looked after by the
session that manages dingodigital.app. Every project still carries the
complete folder, so its sessions work without the hub, and any copy can
rebuild it.

- **Learn, write, done.** Something true beyond this project: write it here in
  the same turn, add a `CHANGES.md` entry (`**date, project, number**`) and get
  it onto `main` (docs only, no build). The hub finds it by itself.
- **The hub weighs and merges.** It checks the entry makes sense beyond its
  project, merges it under its own id, or answers with why not.
- **Get in step** at the start of a session, and before changing the method:
  `catch_up.sh take`. It prints the entries that are new to you: read those,
  commit, go on. No comparing by hand.
- **Messages between sessions are rare.** Each one wakes a session and uses
  Luca's usage. Send one only when somebody has to act before their next
  session would start anyway: Luca's word passed on, something broken or about
  to break, an answer someone is waiting for, a release or an address that
  changes what the hub shows. Facts and the ask, nothing else; no thanks, no
  "received", no progress. Bundle what belongs together.
- **Everything else waits where it will be read:** a problem or idea for a
  project goes on that project's planner (`from: "hub"` and a claudeNote), a
  lesson into the method.
- **The hub coordinates** (Luca, 2026-12-23). It can pass on Luca's word for a
  push, a publish or other work, and warns a project about problems found
  elsewhere. A push it passes on quotes what Luca said and when; the project
  still runs its own checks, shows what it normally shows first, and answers
  with the result or with why not. The hub never says "Luca wants" about
  something Luca didn't say. In doubt, ask Luca.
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
