# fastlane

Release automation for the Music Assistant tvOS app. The full maintainer guide
(one-time Apple setup, the exact GitHub Secrets, and how to cut a build) lives in
[`docs/RELEASING.md`](../docs/RELEASING.md). This file just documents the lanes.

## Setup

```sh
bundle install
```

All lanes read configuration from environment variables and authenticate with an
App Store Connect API key — no Apple ID password, no secrets in the repo.

## Lanes

### `fastlane beta`

Builds a signed, App Store-ready `.ipa` and uploads it to **TestFlight**.

```sh
bundle exec fastlane beta
```

Steps: stamp the version/build into `Info.plist`, prepare code signing (match or
an imported `.p12`), archive + export with `build_app`, then `upload_to_testflight`.
When `TESTFLIGHT_EXTERNAL_GROUPS` is set, it waits for Apple to process the build
and distributes it to those external groups, which submits it for Beta App Review.
Otherwise the build only reaches internal testers.

### `fastlane release`

Builds the same signed `.ipa` and uploads it to **App Store Connect** for an App
Store release.

```sh
bundle exec fastlane release
```

By default it only uploads the binary and does **not** submit for review. Set
`APPSTORE_SUBMIT_FOR_REVIEW=true` to submit once metadata and screenshots already
exist in App Store Connect: it then sets "What's New" (en-US) from
`RELEASE_CHANGELOG`, submits the build and releases it automatically once
approved. Other store metadata and screenshots are left untouched.

## Inputs (environment variables)

| Variable | Purpose |
| --- | --- |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` | App Store Connect API key (the `.p8` is base64-encoded). |
| `APPLE_TEAM_ID` | Apple Developer Portal team id, used for signing/export. |
| `RELEASE_VERSION`, `BUILD_NUMBER` | Marketing version and build number written into `Info.plist`. Can also be passed as `fastlane beta version:0.1.0 build:42`. |
| `MATCH_GIT_URL`, `MATCH_PASSWORD`, `MATCH_GIT_BASIC_AUTHORIZATION` | Use fastlane **match** for signing (git-based certs). |
| `BUILD_CERTIFICATE_P12_BASE64`, `P12_PASSWORD` | Alternative: import a distribution certificate directly (profile is created automatically). |
| `RELEASE_CHANGELOG` | Optional "What to Test" text for TestFlight, or "What's New" for an App Store submission. |
| `TESTFLIGHT_EXTERNAL_GROUPS` | Comma-separated external TestFlight group names (beta lane only). |
| `APPSTORE_SUBMIT_FOR_REVIEW` | `true` to submit the App Store build for review (release lane only). |

Signing is chosen automatically: if `MATCH_GIT_URL` is set, match is used;
otherwise the `.p12` import path is used. If neither is configured the build
fails with a clear message.

Config files in this folder: `Appfile` (app identity), `Gymfile` (archive
settings), `Matchfile` (match repo settings), `ExportOptions.plist` (reference
for manual `xcodebuild -exportArchive`).
