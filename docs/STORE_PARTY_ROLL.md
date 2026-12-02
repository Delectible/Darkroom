# Party Roll: store settings and answers

What has to change in Google Play Console and App Store Connect before
Party Roll goes to production. Everything else about Darkroom stays as it
is (no accounts, no ads, no analytics, nothing leaves the phone unless you
use Party Roll).

What Party Roll actually sends, for reference (privacy policy, "Party Roll"):

| What | Why | Kept |
|---|---|---|
| Photos taken for a party (and a small copy) | the other guests and the party's web link see them | 30 days after the reveal, or until a host deletes them; a reported photo until we've looked at it |
| The name you give at a party | shown on your photos and in the guest list | with the party |
| A random key made on the phone | signs every request, so no one can act as you; no account, no email | with the party (blocks you make: until you unblock) |
| Reports and blocks | moderation | until looked at / with the party |

Stored on Cloudflare (our server provider). Sent over HTTPS only. Not sold,
not used for ads or tracking, not shared with anyone else.

The **Party Roll rules screen** (agree before your first party) is in the
app (2.5.5): Apple and Google both require terms people agree to before
they can share photos with others.

**The listing itself must change too:** the English description says "No
account needed, data is never collected", which stops being true with Party
Roll (and "polaroid" is a brand name). Draft below, under Store listing.

---

## Google Play Console

### 1. App content > Data safety (edit the form)

**Does your app collect or share any of the required user data types?** Yes
(it was No).

**Is all of the user data collected by your app encrypted in transit?** Yes.

**Which of the following methods of account creation does your app
support?** None of these (no accounts). If it asks for a deletion URL, it
shouldn't with no accounts; if it insists, use
`https://darkroomcamera.app/privacy/#party-roll` and the email.

**Do you provide a way for users to request that their data is deleted?**
Yes: by email (darkroomphotoapp@gmail.com), and a host can delete a party's
photos; everything goes 30 days after the reveal on its own.

Data types to tick, each with these answers:

- **Photos and videos > Photos**
  - Collected: Yes. Shared: No (Cloudflare is a service provider, which
    Google doesn't count as sharing).
  - Processed ephemerally: No.
  - Required or optional: **Optional** (only if you use Party Roll).
  - Purpose: **App functionality**.
- **Personal info > Name**
  - Collected: Yes. Shared: No. Ephemeral: No. Optional.
  - Purpose: App functionality.
- **App activity > Other user-generated content** (reports, and the guest
  list's names)
  - Collected: Yes. Shared: No. Ephemeral: No. Optional.
  - Purpose: App functionality.
- **Device or other IDs**
  - Collected: Yes (the random Party Roll key; it isn't an advertising ID
    or a hardware ID, but it's an identifier the server keeps). Shared: No.
    Optional. Purpose: App functionality, and **Fraud prevention, security
    and compliance** (it signs requests).

Leave unticked: location, contacts, financial, health, messages, audio,
files and docs, calendar, app info and performance (crash reports stay on
the phone), web browsing.

### 2. App content > Content rating (retake the questionnaire)

- **Does the app allow users to interact or exchange content with each
  other?** Yes.
  - Users can share photos with other users: **Yes**.
  - Users can communicate (chat/messages): No.
  - Shares the user's location: No.
- The rest stays as before (no violence, no gambling, etc.).
- Expect the rating to gain "Users Interact". The rating itself should stay
  the same.

### 3. App content > Target audience and content

Unchanged (not aimed at children). Party Roll is fine with that. Don't tick
any under-13 age group (that would bring Families policy rules for shared
content).

### 4. Policy: User-generated content (no form, but checked in review)

Google's UGC policy needs all of these, which Party Roll now has:
- terms people agree to before sharing (the rules screen)
- a way to report photos and people (Report, in the photo viewer)
- a way to block people (Block, with Report)
- moderation that acts on reports (hosts in the app; you, on the moderator
  device or the review page, within a day)
- objectionable content removed (Remove, Remove + take them out)

### 5. Store listing (both stores; English is yours, draft for your OK)

Must change (not true any more): "No account needed, data is never
collected." Suggested:

> No account needed. Your photos stay on your phone unless you join a Party Roll, and nothing is ever used for ads or tracking.

New paragraph, after the digital cameras one:

> Start a Party Roll for a party, wedding or trip. Everyone joins with a QR code or link and shoots with the cameras you picked, and nobody sees the photos until they all come out together, the next morning or minutes after each shot. Only the host needs Pro; guests join free.

New feature line:

> - Party Rolls: a shared camera roll for events, revealed all at once.

Also: "Write notes on polaroid photos" → "Write notes on instant photos"
(no brand names). Apple's Promotional Text (170 characters, changeable any
time without review) can carry the Party Roll line too.

Then: every language translated from the approved English and uploaded
("Play Store listing" action, store both). Screenshots: one or two of Party
Roll (the invite with its QR, the board after the reveal).

### 6. Nothing to do

Ads: still No. App access: still not needed (no login). Financial features,
health, government: No. Permissions: Party Roll adds none.

---

## App Store Connect

### 1. App Privacy (Edit, then Publish)

**Do you or your third-party partners collect data from this app?** Yes (it
was No).

Data types and answers (each: used for **App Functionality** only; **not
used for tracking**):

- **User Content > Photos or Videos**
  - Linked to the user: **No** (no account; the random key isn't tied to who
    someone is). If you'd rather be cautious, Yes is also defensible; No is
    accurate.
- **Contact Info > Name** (the name given at a party)
  - Linked to the user: No.
- **User Content > Other User Content** (reports, guest names)
  - Linked to the user: No.
- **Identifiers > User ID** (the random Party Roll key: it works like an
  account ID with no account behind it)
  - Linked to the user: No.

Not collected: location, contacts, health, financial, browsing, search,
purchases (Apple handles Pro), usage data, diagnostics (crash reports stay
on the phone).

Privacy policy URL: unchanged (the page now has the Party Roll section).

### 2. Age rating (Edit in App Information)

Apple's current questionnaire:
- **User-Generated Content: Yes** (photos shared at a party).
- **Messaging and Chat: No.**
- **Advertising: No.**
- The rest as before.
This can move the rating up a band (to 13+ in the new scheme). That's
expected for any app where strangers can share photos.

### 3. App Review: notes for the reviewer (in the version's App Review
Information)

Reviewers must be able to try Party Roll, and hosting needs Pro. Write
something like:

> Party Roll lets guests at an event shoot into a shared roll. To try it as
> a guest, open Darkroom > Corkboard > Party Roll > Join, and enter the code
> **XXXXXXXXXX** (a test party running during review), or open
> https://darkroomcamera.app/p/XXXXXXXXXX on the device. Photos you take go
> to the party; each photo has Report (and Block) in its viewer. Hosts can
> delete photos and remove guests. Every report reaches our moderators
> within a day. Users agree to the Party Roll rules before their first
> party.

Before submitting: start a test party on your phone that runs a week (the
longest allowed) and put its code in the note. Also add a photo or two so
the board isn't empty.

### 4. Guideline 1.2 (user-generated content): what Apple checks

All present once the rules screen is in:
- a filter/terms: rules people agree to (the rules screen)
- report offensive content: Report on every photo
- block abusive users: Block
- contact information in the app: Help > Contact us (already)
- act on reports within 24 hours: the moderator device with push alerts;
  the review page as a backup

### 5. Export compliance

Unchanged: HTTPS only (standard encryption, exempt);
`ITSAppUsesNonExemptEncryption` is already false.

### 6. Nothing to do

Sign in with Apple: not needed (no accounts). Push notifications
entitlement: not needed (moderator alerts come through the ntfy app). App
Tracking Transparency: not needed (no tracking).

---

## Website

Done already: privacy policy Party Roll section (1 Dec 2026), home page line.
If the rules screen links to "Terms and privacy", point it at
`https://darkroomcamera.app/privacy/`; a short terms section (the rules, and
that we can remove content and block a phone) can go on the same page.
