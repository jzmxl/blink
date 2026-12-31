# Blink

An iPhone app that picks the best second of every day from your camera roll and joins them into a film of the month or year. It comes in three looks: Year wall, Pick the second and Tear-off calendar.

**Nothing leaves the phone.** There is no internet code, no account and no tracking. Photos is never allowed to download anything for the app. Films and choices are left out of iPhone and iCloud backups. `test/private.sh` checks this on every build and stops the build if it isn't true.

- `ios/Core` holds the rules for picking a second. `test/run.sh` checks them.
- `ios/Sources` is the app.
- `test/media` is a pretend camera roll made from public-domain pictures by `tools/media.py`. No real photos are in this repo.
- Each push builds an unsigned `Blink.ipa`. To publish a release, open Actions, choose "Build iPhone app" and press "Run workflow".

Days run from midnight to midnight in the time zone the phone is in now, so a late-night clip from abroad can land on the day before or after.

Test pictures come with scikit-image: coffee, rocket, cat, grass and brick (CC0), and astronaut, Hubble deep field and moon (NASA, public domain).
