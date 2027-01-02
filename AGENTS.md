# Rules for everyone changing TapGloss

These apply to people and to coding agents. Users point TapGloss at whatever is
on their screen, including messages, bank pages and health records, and
[PRIVACY.md](PRIVACY.md) promises them that it stays on their iPhone.

## Nothing goes online by itself

- The app and its share screen have no networking code, web views, analytics,
  crash reporters, remote settings, iCloud sync or outside packages. Don't add
  any, not even for debugging or "anonymous" numbers.
- Recognize and translate text only with Apple's frameworks that work on the
  device. Never fall back to a cloud service, Apple's included.
- iOS may download languages from Apple. The user agrees to that first.
- `scripts/check-offline` enforces this on the source code and on the finished
  app, and runs before every build. If it fails, remove what it found. Don't
  loosen its lists to get a build through: that takes the owner's explicit yes,
  and a matching change to PRIVACY.md in the same commit. It only knows the
  usual ways of going online, so passing it isn't permission.

## What's on the screen is private

- Pictures, recognized text, translations and app names leave the app only when
  the user deliberately sends them: saving, copying, sharing, or reporting a
  problem. Show what will be sent first, and attach pictures only if asked to.
- History is off until the user turns it on. Turning it off deletes it, after
  asking first if there is anything in it.
- History stays out of iCloud and computer backups unless the user turns on
  "Allow History in iCloud backups". Keep everything that comes from a screen in
  the folder that `ImageStorage` manages. iOS always backs up UserDefaults, so
  nothing from a screen may be stored there.
- Delete temporary copies as soon as they have been used.
- Never write screen text or pictures to logs, error messages or file names, and
  don't put them in Spotlight, Handoff, widgets or notifications.
- If the app starts to store or send something new, update PRIVACY.md and
  PrivacyInfo.xcprivacy in the same commit.

## Everything the app shows is translated

- New or changed text needs a translation into every language of the menus, in
  the same commit. [docs/TRANSLATING.md](docs/TRANSLATING.md) says how.
- `scripts/check-translations` finds what's missing, on any computer. The build
  fails until it passes.

## This repository is public

- Never commit a real screenshot, or text, names or logs from someone's phone.
  Tests and pictures use made-up screens. To reproduce a report, redraw its
  layout with made-up text.
- Keys and passwords belong in GitHub's secrets.
