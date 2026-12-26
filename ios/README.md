# Tube Timer for iPhone

YouTube inside an app, with the same rules as the Mac app: only real watching counts, sittings end in a dance party, a daily limit, a small fun-video allowance, learning videos always OK, inappropriate videos blocked, earn-time quizzes, bedtime, and a parent PIN.

## How it works

- Kids watch the mobile YouTube site inside Tube Timer. A small script on the page reports which video is on screen and whether it's playing, and pauses any video Tube Timer hasn't checked yet.
- Each video is checked with the same rules as the Mac app (`TubeTimerCore`, shared logic with unit tests). Title, channel and category come from the video's public page; if YouTube won't answer, they're read from the page on screen.
- The dance party, "Ah ah ah" and earn-time screens are the same HTML files as the Mac app (`app/*.html`, `app/content/*.json`).
- iOS doesn't let apps watch other apps, so the parent makes Tube Timer the only YouTube: delete the YouTube app, then in Screen Time → Content & Privacy Restrictions turn off Safari and app installs. The app's setup guide walks through it.
- Everything stays on the phone. No accounts, no tracking.

## Build

Needs a Mac with Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
cd ios
brew install xcodegen && xcodegen
open TubeTimer.xcodeproj
```

Core tests (also run on Linux): `cd ios/TubeTimerCore && swift test`.

CI (`.github/workflows/ios.yml`) runs the core tests and the simulator UI tests on every push and saves screenshots. Run the workflow by hand with **Upload a build to TestFlight** checked to ship a build; it needs an App Store Connect API key with the **Admin** role (for Apple's cloud signing) and these repository secrets: `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY` (the .p8 contents), `APPLE_TEAM_ID`.

## Test hooks (launch arguments)

`-uitest-reset` clears saved data, `-pin 1234` sets a PIN and skips setup, `-noBedtime`, `-sessionMin N`, `-blockChannels "a, b"`, `-open URL`, `-preview party|nope|ask|funover|earn|locked|warning`, `-mute`.

## TestFlight notes

- TestFlight builds expire after 90 days. Run the workflow again (or ask for a scheduled rebuild) before then.
- TestFlight testers sign in with their own Apple Account, and Apple sets age limits on it. If the kid's Apple Account is refused, install the app on the kid's phone while it's signed in to the parent's Apple Account in the TestFlight app.
- The setup guide turns off app installs in Screen Time. Turn it back on for a minute when installing a TestFlight update.
