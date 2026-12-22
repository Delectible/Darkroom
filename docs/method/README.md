# Development Method

How Luca and Claude build things together, in one place, for every project.
Projects adopt it, use it, and send back what they learn, so a mistake made
in one project isn't made in the next.

| File | What it is |
|---|---|
| `METHOD.md` | The way of working. Short; every session reads it. |
| `LESSONS.md` | What went wrong or right before, by topic. Read the matching topic before starting on it. (Until this folder has its own repo: `docs/dev/STRATEGIES.md`.) |
| `ADOPT.md` | Setting it up in a new or existing project. |
| `planner/` | The planner page (template, data format, test). |
| `templates/` | Starting files for a project. |
| `plugin/` | A small account skill that points every session here. |
| `CHANGES.md` | What changed in the method, newest first, so a session can see what's new since it last looked. |

## How it stays one thing

- **One home.** The method lives in its own repo (planned: `dev-method`,
  private). Each project keeps one read-only copy of `METHOD.md`, refreshed
  from there, so a session that can't reach the repo still has the rules.
- **Start of a session:** attach and pull it, read `METHOD.md`, and read
  `CHANGES.md` since the last time.
- **Learned something generic:** write it here in the same session (a line
  in `LESSONS.md`, or a change to `METHOD.md`), add it to `CHANGES.md`,
  push. Small additions need no permission. Changing how Luca works with us
  (rules, words like "push", the planner's behaviour) is shown to him first.
- **Tell the other sessions** only when it changes what they're doing now
  (a planner fix, a broken assumption). Everything else they pick up on
  their next pull.
- **Project first, method second.** A project's own CLAUDE.md wins where
  they differ. A project rule that turns out to fit everywhere moves here
  and leaves the project.
- **Prune.** A lesson that's no longer true, or that a test or tool now
  prevents, is removed. The method should get sharper, not longer.
