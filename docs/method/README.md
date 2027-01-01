# Development Method

How Luca and Claude build things, in one place, for every project. A mistake made in one
project isn't made in the next. `METHOD.md` is what every session reads; it points to the
rest. Setting it up: `ADOPT.md` (an existing project), `starter/START.md` (a new one).

## One main copy, and a whole copy in every project
The main copy is `docs/method/` in **github.com/DingoDigital/dingodigital-site**, kept by
that project's session: **the hub**. Every project carries the complete folder, so it works
without the hub and can rebuild it.

- **Learned something true beyond this project?** Write it in here the same turn, with an
  entry in `CHANGES.md` (`**date, project, number**`), and get it onto `main`: cherry-pick
  just that docs commit onto a fresh `origin/main` in a separate worktree and push that.
  **Never push your work branch for this**: unpushed app work would go out with it. Can't?
  It waits for the next push. No message: the hub finds it. This goes for every file here,
  skills included. "Would this have helped another project?" is the whole test.
- **In step:** `catch_up.sh`. It prints what's new and keeps what you wrote until the hub
  has weighed it. Yours was left out or reworded: it shows you the lines.
- **The hub weighs:** each entry keeps its own id; left out means the entry stays, with why.
  It also reads the projects' own notes, so a lesson nobody sent is found.
- **Two versions differ:** what Luca said last wins, then the one with evidence, then the
  newer.
- **Prune:** before adding a line, look for the one it replaces. What a test, a script or
  the code enforces doesn't need a line. A step nobody misses is dropped.
- **What Luca must hear about:** changes in how Claude works with Luca. Not the rest.

## Messages between sessions
One message wakes a session that may hold a whole week: easily 300,000 tokens of Luca's
usage. So only when somebody must act **before that session would wake by itself**: Luca's
word passed on, something broken or about to break, an answer that's waited for, a release
or address the hub shows. "For information" and "no reply needed" are never sent: that goes
in `CHANGES.md` or on that project's planner (`from: "hub"` and a claudeNote).

The hub may pass on Luca's word for a push, a publish or other work (Luca, 2026-12-23). It
quotes what Luca said, never more; the project runs its own checks, shows what it always
shows first, and answers with the result or why not.

The planner pages are updated by the hub, for all projects at once.
