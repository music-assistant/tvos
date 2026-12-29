# Music Assistant for Apple TV

Turn an Apple TV into a beautiful, fullscreen display for your [Music Assistant](https://www.music-assistant.io/) server — Now Playing, Party mode, and Music Quiz, shown natively on the big screen while your music keeps playing.

It's a native tvOS app (no browser, no video streaming): the Apple TV connects directly to your Music Assistant server over your local network and renders each screen live.

## What you can show

- **Now Playing** — fullscreen artwork, title/artist, progress, what's up next, and playback controls from the Siri Remote. Pick which player or speaker to follow.
- **Party** — a join QR code so guests can add songs from their phones, alongside what's currently playing.
- **Music Quiz** — the shared game screen for a Music Assistant quiz: questions, answers, the reveal, scores and the final podium.

The Apple TV is a *display* — starting a screen on it never interrupts your audio, and normal AirPlay to the same Apple TV keeps working.

## What you need

- An **Apple TV HD or Apple TV 4K** running **tvOS 17 or later**.
- A running **Music Assistant server** reachable on the same local network.
- Either a Music Assistant account, or a guest link — the app supports both (see below).
- To show a screen on the TV **from Music Assistant**, the Apple TV must be enabled in Music Assistant as an [AirPlay](https://www.music-assistant.io/player-support/airplay/) player and paired, including the optional **Remote control** step. Opening the app on the Apple TV yourself needs none of that.

## Getting the app

The app is in public beta, and it is coming to the App Store soon. To join the beta:

1. Install Apple's TestFlight app on your iPhone or iPad and on the Apple TV (TestFlight needs tvOS 18 or later), signed in to the same Apple Account.
2. Open the [beta invitation](https://testflight.apple.com/join/s9Mev2Vu) on the iPhone or iPad and tap **Accept**.
3. Open TestFlight on the Apple TV and install the app.

You can also build the app from source (see [Development](#development)).

## Using it

1. Open **Music Assistant** (mobile app or web) and start playing music, a party, or a quiz.
2. Use the **cast / display** action and choose your Apple TV. The app opens on the TV and shows the screen you picked.
3. The Apple TV connects to your server:
   - if it already has a saved account for that server, it reuses it;
   - otherwise it joins with the short-lived guest access from the cast, scoped to just that screen.
4. Switch or hide the screen from Music Assistant at any time — the Apple TV returns to its home screen on its own.

**On the Apple TV**, the first time you open the app you can pick your server (it's discovered automatically on the network, or enter its address) and sign in: scan the QR code on the TV with your phone, or enter the code next to it under **Sign in a device** in your profile, in a Music Assistant where you are already signed in. You can also sign in with your username and password; on an older server that is the only way. After that the app opens on its home screen:

- **Search** — the search bar at the top finds songs, artists, albums, playlists and radio stations. Type, or hold the Siri Remote's microphone button and say it; pick a result to play it and show its Now Playing screen. The search screen shows which player the music plays on, by default the Apple TV itself when it is one of your players, and lets you choose another.
- **Players** — every player with what it's playing (a speaker that plays along with a group or another speaker isn't listed separately), with the Apple TV's own AirPlay player first as "This device"; pick one to show its Now Playing screen.
- **Party** and **Music Quiz** — shown when your server has them; pick one to put it on the TV.
- **Settings** — your server, who you're signed in as, the app version and the privacy policy. Sign out there to use another server.

**Siri Remote:** swipe up or click to reveal playback controls (play/pause, skip, seek where supported); swipe down to switch which player Now Playing follows; the Play/Pause button pauses and resumes the music on Now Playing and Party (music that cannot pause, such as live radio, stops instead); Menu first closes the controls, then goes back to the home screen, or to the search results the music was started from (on the home screen it leaves the app as usual). The app never hijacks normal tvOS navigation. Searching and controlling playback need a signed-in account; with guest access the TV only shows the screen.

**If casting doesn't launch the app automatically**, just open Music Assistant on the Apple TV and trigger the cast again — that's the manual fallback.

## Privacy

The app connects to your own Music Assistant server on your local network and collects nothing about you. Guest access is temporary and limited to the screen being shown. The full text is in the [privacy policy](docs/PRIVACY-POLICY.md).

## Development

Requirements: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and a tvOS simulator runtime (`xcodebuild -downloadPlatform tvOS`).

```sh
xcodegen generate                 # generate MusicAssistant.xcodeproj from project.yml
open MusicAssistant.xcodeproj
```

Run the tests:

```sh
swift test --package-path Packages/MusicAssistantKit          # reusable client library
xcodebuild test -project MusicAssistant.xcodeproj -scheme MusicAssistant \
  -destination 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)'
```

- Deployment target tvOS 17.0, Swift 6, no third-party runtime dependencies.
- The project file is generated — edit `project.yml`, not the `.xcodeproj`.
- The app's text is in the String Catalog `MusicAssistant/Localizable.xcstrings`. Building in Xcode keeps it in step with the code; from the command line, run `scripts/sync-strings.sh`. English is the only language edited in this repository (see [Translation management](#translation-management)).
- The reusable client (websocket transport, tolerant wire models, auth, discovery) lives in the local Swift package [`Packages/MusicAssistantKit`](Packages/MusicAssistantKit); the app layers the launch-URI handling, dashboard routing, Keychain storage and the SwiftUI screens on top.
- The server↔app launch contract is documented in [`docs/launch-contract.md`](docs/launch-contract.md).
- The layered app icon and Top Shelf images are generated from the vector sources in [`Design/`](Design/README.md) — edit the SVGs there and run `Design/generate-assets.sh`, never the PNGs in the asset catalog.
- Cutting TestFlight/App Store builds: see [`docs/RELEASING.md`](docs/RELEASING.md).

### Screen gallery

Debug builds can start straight into any screen with canned data and generated artwork, without a server, party or quiz, so UI work can be checked and reviewed in the simulator. Release builds contain none of it.

```sh
# one scene in the installed Debug app (--gallery-list prints the scene names)
xcrun simctl launch --terminate-running-process booted io.music-assistant.tvos --gallery now-playing

# a PNG per scene (default: all) on a booted or the first tvOS simulator, in US English;
# --locale nl_NL shoots the Dutch translation
scripts/gallery-screenshots.sh [--device <udid-or-name>] [--out <dir>] [--wait <seconds>] [--locale <id>] [scene ...]
```

Progress bars and countdowns are anchored to the launch moment, so screenshots of a scene look the same on every run, give or take a second on a clock.

## Translation management

We use Lokalise to manage the translations of the Music Assistant app for Apple TV.

[<img src="https://github.com/lokalise/i18n-ally/raw/screenshots/lokalise-logo.png?raw=true" alt="Lokalise logo" width="275px">](https://lokalise.com)

To help translate the app into your language, see https://contributors.music-assistant.io/without-code/translate/.

The app's text is in `MusicAssistant/Localizable.xcstrings`. English is the source language: it is changed through the code and `scripts/sync-strings.sh`. All other languages are managed in Lokalise and arrive through a pull request, so never edit them by hand. A translation whose variables (such as `%@` or `%lld`) differ from the English text is left out and listed in that pull request; correct it in Lokalise. The English text is also the key in Lokalise: when a text changes or leaves the app, the next upload from `main` removes the old one from Lokalise, together with its translations.

Translators do not see the screen a text is on. Give a new text a `comment:` in the code that says where it shows and what it means, or a comment in the catalog where the call takes none. A text with two meanings gets a key of its own: `quiz.players` is the "Players" of the quiz, apart from the speakers. Such a key stays when its English text changes, and so do its translations.

## License

Apache 2.0 — see [LICENSE](LICENSE).
