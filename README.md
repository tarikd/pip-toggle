# PiP Toggle

A Safari extension for macOS that sends the video you are watching to Picture in Picture.

It is made for sites like Prime Video, where extensions that only try the first video on
the page do nothing. PiP Toggle picks the video that is actually playing.

## Use

- **Toolbar button**: starts or stops Picture in Picture.
- **Option-P**: does the same, except while you are typing in a text field.
- **"Click to start Picture in Picture"**: appears on the video when Safari refuses to start it
  without a click inside the page.

If the toolbar button briefly shows "–", there is no video on the page. If it shows "!", Safari
does not allow extensions there.

## Install

You need Xcode, and an Apple Development certificate (Xcode creates one when you sign in with
your Apple Account).

1. Build the app, using your own team ID:

   ```sh
   xcodebuild -project "app/PiP Toggle/PiP Toggle.xcodeproj" -scheme "PiP Toggle" \
     -configuration Release -derivedDataPath build \
     CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM=YOUR_TEAM_ID
   ```

2. Move `build/Build/Products/Release/PiP Toggle.app` to Applications and open it once.
3. In Safari, open Settings > Extensions, turn on PiP Toggle and allow it on every website.
   Option-P only works on sites where the extension is allowed.

## Why a toolbar click is not enough

WebKit ignores a request to start Picture in Picture unless it comes from a user gesture inside
the page. A toolbar click does not count as one. PiP Toggle works around this in three ways:
Option-P is handled inside the page, any click on the page unlocks the videos already playing,
and the on-video button covers the rest.

## Layout

- `extension/`: the extension. The Xcode project uses these files directly.
- `app/`: the Mac app that Safari needs to load the extension.
- `tests/run.sh`: runs the extension in WebKit against test pages. Needs Node and Xcode. Test
  windows flash on screen while it runs.
