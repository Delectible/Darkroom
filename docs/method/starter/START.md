# From an idea to a live website, in one go

Luca hands over a repo (empty is fine; new ones live in the DingoDigital
organization) and an idea:

> New project in this repo, with our development method from
> DingoDigital/dingodigital-site: **name**.
> **What it is, who it's for, how it should feel.** Take it live.

"Take it live" covers the first version only; later ones wait for "push".
Claude then does all of this without stopping. Ask only what would waste the
work if guessed wrong, all in one go, before starting.

1. **Get the method.** The hub is public:
   `git clone --depth 1 https://github.com/DingoDigital/dingodigital-site` next
   to the repo.
2. **Choose.** `web` for pages, tools, lists, anything mostly text and
   pictures; `flutter` for games and heavy motion. Pick a name for the
   address, a colour and one line that says what it is.
3. **Start it:** `node dingodigital-site/docs/method/starter/new.mjs <repo> --name … --about …
   --kind … --colour …`, `npm install` or `flutter pub get`, commit the lock file.
4. **Write down** what he asked in `docs/VISION.md`, and make the planner
   (`planner/README.md`); link it in `CLAUDE.md`. What isn't in the first
   version goes on it.
5. **Design before code:** its own type, colour, motion and mark
   (`icon.svg`, `node tool/icons.mjs`). The starter's screen is a blank, never
   the design.
6. **Build** the smallest version that is good to use. Tests as you go, for the
   rules and for what a person does. Replace the starter's tests, don't drop them.
7. **Look:** screenshots of the built site, phone both ways and desktop.
8. **Live:** checks, commit, push, `node tool/deploy.mjs`, then the tests with
   `LIVE=https://…`, and open the address.
9. **Tell him** the address, what it does, what he should try first, and what
   wasn't tested. Tell the hub's session, which adds it to `PEERS`,
   the project list and the front page.

"Start the apps" comes later: `docs/PIPELINE.md` in the project.

**When something in here was wrong or slow, fix it here**, run
`node --test docs/method/starter/test.mjs`, and tell the hub (README).
