# Before the first public release

## Decisions
- [ ] A name and icon that cannot be taken for an official app.
- [ ] Mad Mew Mew: the fight in `Engine/src/ios/extras_mewmew*` is adapted from a fan port by DeadDuck. Oliver has permission; keep it in writing.
- [ ] Here Come the Cats is in the public apps. Paledoptera invites ports, and Oliver has the yes of Waitress for the songs; keep it in writing. It ran on Android's emulator and in WebKit on a Mac; not tried on a real iPhone, and the iOS simulator's graphics cannot run it.
- [ ] The logo-style lettering of the menu titles: our own builds take it from a picture of the fan font Monster Friend. Ask its author, else the public version keeps the game's dialogue font for titles.
- [ ] Ask the Butterscotch project whether they mind, and offer them our engine fixes.

## Must be true
- [ ] Undertale played from start to end on a real iPhone, and the start of every DELTARUNE chapter.
- [ ] Imported on a phone that never had a build with the games inside: both games, with music.
- [ ] The app's look is made from the imported game (`LookMaker`), also when the app is left and reopened meanwhile.
- [ ] A clean first start without any game, and clear messages for wrong folders.
- [ ] Every fight in the DELTARUNE dojo ends and goes on to the next one.
- [ ] Speed measured on the oldest iPhone we name.

## Each release
1. Say what is new in `WHATSNEW.txt`. Every push to `main` that builds is offered to everyone as an update; its number becomes the version.
2. Publish only the app from the build server, never one filled by `tools/fill_ipa.sh`.
3. `python3 tools/check_public.py App.ipa` must say "No game or mod files."
4. Tag the exact source of that build.
