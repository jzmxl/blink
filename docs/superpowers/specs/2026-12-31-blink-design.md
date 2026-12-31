# Blink: one second a day

Approved in chat, 31 December 2026.

## Intent
An iPhone app that goes through the camera roll, finds the best second of every day and joins them into a film of the month or year. It works on years already on the phone, starting with 2026, and carries on into 2027.

**The rule above all others: nothing goes to the cloud.**

## Goals
- Finds a clip for each day by itself: faces, movement, a steady and sharp picture.
- Days with no video use the moving part of a Live Photo, then a photo with a slow zoom.
- The person has the last word: swap the clip, move the second, hide the day.
- Month or year films, upright or widescreen, with the date on screen and their own music if wanted.
- Three looks with a switch: Year wall, Pick the second, Tear-off calendar.

## Non-goals
Accounts, sharing feeds, filming inside the app, editing the originals, a widget.

## What would make it a failure
- Any upload, or any copy that iOS would upload for us.
- A film full of saved TikToks, screenshots or blurred pocket footage.
- Having to sort 365 days by hand before getting anything.

## Privacy, exactly
- No networking code, no packages. CI fails the build if networking APIs or frameworks appear in the sources or the built app.
- Photos is always asked with `isNetworkAccessAllowed = false`. A clip that is only in iCloud is skipped, and its day is listed.
- Everything the app writes is marked to be left out of backups. Films stay in the app.
- "Save to Photos" warns first that iCloud Photos would upload the film.
- Hidden photos are never read. Originals are never changed. Test footage in the repo is public-domain only.

## Approaches
1. **Read each second, draw it and write one film as we go (chosen).** Steady memory for any length, copes with mixed sizes, HDR and rotation, and one place draws the date. More code.
2. One giant AVComposition of 365 clips. Less code, but it is fragile with mixed HDR, rotation and hundreds of sources.
3. Pre-cut a small copy of every day's second. Smooth playback, but it leaves copies of private videos lying around.

On-screen playback uses three players taking turns, so nothing has to be made first.

## My calls
- iOS 18 or later, SwiftUI, no packages. The working name is Blink.
- Saved videos (TikTok, WhatsApp, screen recordings) are skipped unless switched on.
- A day runs midnight to midnight on the phone's current time zone.
- Films are 30 frames a second, 1080 by 1920 or 1920 by 1080, H.264, SDR.
