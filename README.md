# Music Assistant for Apple TV

Native tvOS app that turns an Apple TV into a fullscreen **Music Assistant dashboard
endpoint**: Now Playing first, with Party and Music Quiz dashboards following in the same app.

The [Music Assistant server](https://github.com/music-assistant/server) discovers eligible
Apple TVs through its AirPlay provider (Companion protocol), registers them as dashboard
endpoints, and launches this app on demand with a custom URI. The app renders dashboards
natively in SwiftUI — no embedded browser, no streamed video — talking to the server over its
public WebSocket API with either a stored account or a short-lived guest viewer session.

## Status

Early development. Current scope (phase 1 + 2):

- server discovery (Bonjour) + manual entry, authentication, Keychain credential storage;
- cold/warm launch handling of the `musicassistant://` custom URI;
- guest dashboard sessions (one-time viewer code exchange);
- fullscreen native Now Playing with live updates and reconnect handling.

Out of scope for the first release: browsing/search/queue-editing UI, Siri Remote transport
forwarding, AirPlay mirroring, iPhone/iPad/macOS targets.

## How it fits together

1. The AirPlay provider registers an Apple TV as a dashboard device when it is Companion-paired,
   available, and reports this app as installed.
2. A cast action in Music Assistant resolves a dashboard URL and launches this app through
   Companion with `musicassistant://dashboard/show?...`.
3. The app authenticates (stored account, else the URL's guest code), connects to `/ws`,
   fetches a snapshot, subscribes to events, and renders the dashboard.
4. Hiding the dashboard removes the server-side session; the app sees its session disappear and
   returns to idle on its own.

The normative server↔app contract lives in [`docs/launch-contract.md`](docs/launch-contract.md).

## Development

Requirements: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen), a tvOS simulator
runtime (`xcodebuild -downloadPlatform tvOS`).

```sh
xcodegen generate                 # produces MusicAssistant.xcodeproj from project.yml
open MusicAssistant.xcodeproj
```

Run unit tests from Xcode or:

```sh
xcodebuild test -project MusicAssistant.xcodeproj -scheme MusicAssistant \
  -destination 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)'
```

- Deployment target: tvOS 17.0. Swift 6 (strict concurrency).
- Bundle identifier: `io.music-assistant.tvos`; URL scheme: `musicassistant`.
- The project file is generated — edit `project.yml`, not the `.xcodeproj`.

The reusable Music Assistant client (websocket transport and envelopes, tolerant
wire models, reconnect/backoff, auth flows, Bonjour discovery) lives in a local
Swift package at [`Packages/MusicAssistantKit`](Packages/MusicAssistantKit)
(platforms: tvOS 17, iOS 17, macOS 14). It builds and tests standalone:

```sh
swift test --package-path Packages/MusicAssistantKit
```

App-specific policy stays in the app target: the launch-URI contract, dashboard
session lifecycle, Keychain token storage, views and idle-timer handling.

## License

Apache 2.0 — see [LICENSE](LICENSE).
