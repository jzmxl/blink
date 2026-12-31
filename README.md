# Blink

An iPhone app that picks the best second of every day from your camera roll and joins them into films. It comes in three looks: Year wall, Pick the second and Tear-off calendar.

- Several clips a day, up to 10 seconds each, with zoom, turn, flip, brightness, volume, captions and big moments
- Rewind, which shows this date in every year of your camera roll
- Projects with clips from any date, which can be sent to somebody else who has Blink
- Trips found from where photos were taken, with a film ready to make for each
- Notes, a daily reminder, a camera, a widget, and a backup file that adds to what's there
- Films of any dates, upright, widescreen or square, in HD or 4K, with filters, speed, and cuts on the beat of your own music

**Nothing leaves the phone.** There is no internet code, no account and no tracking. Photos is never allowed to download anything for the app. Films and choices are left out of iPhone and iCloud backups. `test/private.sh` checks this on every build and stops the build if it isn't true.

- `ios/Core` holds the rules: picking a second, framing, film timing, finding beats and naming places. `test/run.sh` checks them.
- `ios/Resources/places.bin` is a list of towns, made by `tools/places.py` from [GeoNames](https://www.geonames.org) data ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)). It's inside the app, so nothing is looked up online.
- `ios/Sources` is the app.
- `test/media` is a pretend camera roll made from public-domain pictures by `tools/media.py`. No real photos are in this repo.
- `ios/Extras` is the widget. It needs an app group, so it's in `Blink-Widget.ipa` only. `Blink.ipa` works with any signing tool.
- Each push builds both, unsigned. To publish a release, open Actions, choose "Build iPhone app" and press "Run workflow".

Days run from midnight to midnight in the time zone the phone is in now, so a late-night clip from abroad can land on the day before or after.

Test pictures come with scikit-image: coffee, rocket, cat, grass and brick (CC0), and astronaut, Hubble deep field and moon (NASA, public domain).
