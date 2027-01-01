# From an idea to a live website, in one go

Luca hands over a repo (empty is fine; new ones live in the DingoDigital
organization) and an idea:

> New project in this repo, with our development method from
> DingoDigital/dingodigital-site: **name**.
> **What it is, who it's for, how it should feel.** Take it live.

"Take it live" covers the first version only, at its own address; later ones wait
for "push", and a place on the front page is asked each time.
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
4. **Write down** what Luca asked in `docs/VISION.md`, commit, and run
   `docs/method/catch_up.sh`: it makes the skills work as commands.
5. **Design before code:** its own type, colour, motion and mark
   (`icon.svg`, `node tool/icons.mjs`). The starter's screen is a blank, never
   the design. The page's
   first picture (`FIRST-FRAME` in `index.html`) is what the app opens from, and
   what dingodigital.app's way in ends on: keep the marks, no scripts in it.
   Then the planner, which needs the icon: `node docs/method/planner/make.mjs` prepares
   it and prints the few calls. What isn't in the first version goes on it.
6. **Build** the smallest version that is good to use. No server storage unless
   the idea clearly needs it (below). Tests as you go, for the
   rules and for what a person does. Replace the starter's tests, don't drop them.
7. **Look:** screenshots of the built site, phone both ways and desktop.
8. **Live:** checks, commit, push, `node tool/deploy.mjs`, then the tests with
   `LIVE=https://…`, and open the address.
9. **Tell Luca** the address, what it does, what Luca should try first, and what
   wasn't tested. Give it its tab on the hub page (`make.mjs`, last step), and
   tell the hub's session, which adds it to `PEERS`, the project list and asks
   Luca about the front page.

## Feels like an app, from the start
Already in: installs as an app, opens inside the installed Dingo Digital app
without browser bars, its colour behind the phone's bars, and a way in from the
front page (its colour opens, its mark lands where the first picture has it).
A way of its own comes when Luca asks for one.

## Storage on a server: only once it's clear the site gains from it
(Luca, 2026-12-25.) Until then, save on the device. Signs that it does: the
same data on two devices, people sharing or playing together, or something that
would hurt to lose with a phone. Then build it, and say so. Start from one that
works: `server/players.mjs` in Pawn Takes King (one person, several devices) or
`site/room.js` in Tonight (a room for two phones); hooking it up is in
`docs/PIPELINE.md`.

"Start the apps" comes later: `docs/PIPELINE.md` in the project.

**When something in here was wrong or slow, fix it here**, run
`node --test docs/method/starter/test.mjs`, with a `CHANGES.md` entry (README).
