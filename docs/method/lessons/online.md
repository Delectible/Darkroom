# Servers, several devices, saving, outside data

- **No answer isn't "no".** A call nobody answered may have landed. Give it a number, ask
  where you are, send it again until it's heard. Nearly every stuck party in Duel was a
  phone and a server each sure of something else.
- What's paid or counted once has one name on all devices: a flag per device pays twice.
- Nothing is set up "once at the start" if it needs a user: people sign in later, start
  offline, link a device.
- Shown at once, saved a moment later: what if saving fails, or the page is closed? One
  broken value must not wipe the rest: keep what can be read, and the old file.
- A server without a scheduler: time rules apply at the next call, and a returning player's
  first call must see the outcome, not undo it.
- Firestore: a query sorted or filtered on a field skips documents without it, and they
  never expire. A rule that refuses a document that isn't there yet ends the listener for
  good.
- A Cloudflare free account may ask 50 things per turn: split the work.

## Outside data
- A free source can go empty without an error. (Seven versions "fixed" covers in the page;
  the source had stopped.) Ask it directly and count what really loads, title by title.
- Match by id when building, never by name while running.
- A refresh that loses too much is refused.
- In Claude's cloud, Node's `fetch` skips the proxy that adds saved keys unless
  `NODE_USE_ENV_PROXY=1` is set.
