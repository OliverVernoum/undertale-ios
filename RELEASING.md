# Before the first public release

## Decisions
- [ ] A name and icon that cannot be taken for an official app.
- [ ] Mad Mew Mew: `Engine/src/ios/extras_mewmew*` holds texts, timings and attack patterns copied from a fan port. Get its author's permission, or take the fight out.
- [ ] The logo-style lettering of the menu titles: our own builds take it from a picture of the fan font Monster Friend. Ask its author, else the public version keeps the game's dialogue font for titles.
- [ ] Ask the Butterscotch project whether they mind, and offer them our engine fixes.
- [ ] Which address may be public. Every commit so far carries a private e-mail address, so publish a fresh copy without this history.

## Must be true
- [ ] Undertale played from start to end on a real iPhone, and the start of every DELTARUNE chapter.
- [ ] Imported on a phone that never had a build with the games inside: both games, with music.
- [ ] The app's look is made from the imported game (`LookMaker`), also when the app is left and reopened meanwhile.
- [ ] A clean first start without any game, and clear messages for wrong folders.
- [ ] Every fight in the DELTARUNE dojo ends and goes on to the next one.
- [ ] Speed measured on the oldest iPhone we name.
- [ ] `SourceURL` in `App/Info.plist` is the public repository (the About page shows it; the AGPL asks for it).
- [ ] Working notes (`handoffs/`, `CONTRACT.md`) are not in the public copy.

## Each release
1. Raise `MARKETING_VERSION` in `tools/make_xcodeproj.py` and run it.
2. Publish only the app from the build server, never one filled by `tools/fill_ipa.sh`.
3. `python3 tools/check_public.py App.ipa` must say "No game or mod files."
4. Tag the exact source of that build.
