# Adopting the method in a project

A **new** project: `starter/START.md` does all of this and more. This page is for one that
already exists.

Say: "set this project up with our development method, take it from dingodigital-site".
Claude then:

0. Copies `docs/method/` whole from there, and tells the hub's session, which adds this
   project to `PEERS`. Commit, then run `docs/method/catch_up.sh`: it makes the skills work
   as commands.

1. Reads what's there first: CLAUDE.md, docs, open lists, recent history.
2. Fills in `templates/CLAUDE.md`, merging it with an existing one. Project rules stay;
   anything the method already says is removed from it.
3. Adds `docs/NOTES.md` and `docs/CHANGELOG.md` if missing.
4. Makes the planner (`planner/README.md`): a new artifact from the template, its own
   `meta/config`, then the existing ideas and lists, tidied, with plans and questions.
5. Shows Luca the planner and the few choices only Luca can make: what "push" and "publish"
   mean here, which devices Luca tests on.
6. Looks for lessons in the old project worth writing into `lessons/` (`README.md`).

An older list or roadmap stays untouched until Luca says the planner replaces it.
