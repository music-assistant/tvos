# Releasing the Music Assistant tvOS app

This app ships to the Apple **App Store**, with pre-releases going to **TestFlight**.
Building, signing and uploading are automated by
[`.github/workflows/release.yml`](../.github/workflows/release.yml), driven by
[fastlane](../fastlane/Fastfile). CI (`ci.yml`) still runs the tests on `main`
and on every PR — the release workflow is separate and only runs on tags, releases, or a
manual trigger.

No certificates, keys, or passwords live in the repository. Everything Apple-side
is supplied through **GitHub Secrets**.

---

## How a build is routed

| Trigger | Goes to |
| --- | --- |
| Push a tag `vX.Y.Z-beta.N` (or `-rc`, `-alpha`) | TestFlight (`beta` lane) |
| Push a tag `vX.Y.Z` | App Store (`release` lane) |
| Publish a GitHub Release marked **pre-release** | TestFlight |
| Publish a GitHub Release (not pre-release) | App Store |
| Run the workflow manually → `testflight` | TestFlight |
| Run the workflow manually → `appstore` | App Store |

- **Marketing version** (`CFBundleShortVersionString`) is taken from the tag:
  `v0.1.0-beta.2` → `0.1.0`. It must be dotted-numeric, so the pre-release suffix
  is stripped; the build number keeps beta uploads distinct.
- **Build number** (`CFBundleVersion`) is the GitHub Actions **run number**, so it
  increases automatically on every run. App Store Connect requires each upload for
  a given version to have a higher build number than the last.

> Pick **one** flow. If you both push a `v*` tag and publish a GitHub Release for
> the same tag, the workflow runs twice. Using GitHub Releases is recommended
> because the release body becomes the TestFlight "What to Test" text.

---

## One-time Apple setup

You need membership in the **Apple Developer Program** and access to
**App Store Connect** with the *App Manager* (or *Admin*) role.

### 1. Check the App Store Connect app record

The record for **`io.music-assistant.tvos`** already exists; fastlane uploads to
it and does not create it. A team setting this up from scratch creates it under
App Store Connect → **Apps** → **+** → **New App**: platform **tvOS**, that bundle
ID (register it first under *Certificates, Identifiers & Profiles → Identifiers*),
a SKU such as `music-assistant-tvos`, primary language English.

### 2. Create an App Store Connect API key

Used for authentication, uploads, and (for the manual-certificate signing option)
automatic provisioning.

1. App Store Connect → **Users and Access** → **Integrations** → **App Store Connect API**.
2. Create a **Team Key** with the **App Manager** role.
3. Note the **Issuer ID** (UUID, top of the page) and the key's **Key ID**.
4. Download the **`AuthKey_<KEYID>.p8`** — Apple lets you download it **once**. Keep it safe.

### 3. Code signing

You need an **Apple Distribution** certificate and an **App Store** provisioning
profile for `io.music-assistant.tvos`. Choose **one** of the two options below and
set the matching secrets.

#### Option A — fastlane match (recommended for teams)

Certificates and profiles are stored, encrypted, in a private git repo and pulled
on CI. One-time bootstrap on a Mac that has the signing identity (or that is
allowed to create one):

```sh
# In a checkout of this repo, after `bundle install`:
bundle exec fastlane match init          # point it at a NEW private git repo
MATCH_PASSWORD='<choose-a-passphrase>' \
  bundle exec fastlane match appstore    # creates + stores the cert and profile
```

Then set `MATCH_GIT_URL`, `MATCH_PASSWORD`, and `MATCH_GIT_BASIC_AUTHORIZATION`
(see below). CI runs match in **readonly** mode and never modifies the repo.

#### Option B — import a distribution certificate (.p12)

Simplest if you already have a distribution certificate. The App Store
provisioning profile is created/updated automatically at build time (via
`-allowProvisioningUpdates` + the API key), so you only provide the certificate.

1. In **Keychain Access**, select your *Apple Distribution* certificate **and** its
   private key → right-click → **Export 2 items…** → save as `distribution.p12`
   with a password.
2. Base64-encode it (see below) → `BUILD_CERTIFICATE_P12_BASE64`, and set
   `P12_PASSWORD` to the export password.

---

## GitHub Secrets

Create these under **Settings → Secrets and variables → Actions → New repository secret**.

### Always required

| Secret | Contents |
| --- | --- |
| `ASC_KEY_ID` | The API key's **Key ID** (e.g. `2X9R4HXF34`). |
| `ASC_ISSUER_ID` | The API key **Issuer ID** (UUID). |
| `ASC_KEY_P8_BASE64` | Base64 of the `AuthKey_<KEYID>.p8` file. |
| `APPLE_TEAM_ID` | Your 10-character Apple Developer **Team ID** (e.g. `ABCDE12345`). |

### Optional

| Secret | Contents |
| --- | --- |
| `ASC_TEAM_ID` | App Store Connect team id — only needed if your Apple account belongs to more than one App Store Connect team. |

### Signing — set the group matching your chosen option

**Option A (match):**

| Secret | Contents |
| --- | --- |
| `MATCH_GIT_URL` | HTTPS URL of the private match certificates repo. |
| `MATCH_PASSWORD` | The passphrase used to encrypt the match repo. |
| `MATCH_GIT_BASIC_AUTHORIZATION` | Base64 of `username:personal_access_token` granting read access to the match repo. |

**Option B (imported .p12):**

| Secret | Contents |
| --- | --- |
| `BUILD_CERTIFICATE_P12_BASE64` | Base64 of the distribution `.p12`. |
| `P12_PASSWORD` | Password protecting the `.p12`. |

The pipeline picks the signing path automatically: if `MATCH_GIT_URL` is set it
uses match, otherwise it uses the imported `.p12`. If neither is configured the
build fails with a clear message.

### Base64-encoding the files

On macOS:

```sh
base64 -i AuthKey_2X9R4HXF34.p8 | pbcopy      # -> ASC_KEY_P8_BASE64
base64 -i distribution.p12       | pbcopy      # -> BUILD_CERTIFICATE_P12_BASE64

# For MATCH_GIT_BASIC_AUTHORIZATION:
printf '%s' 'git-username:ghp_yourPAT' | base64 | pbcopy
```

(On Linux add `-w0` to avoid line wrapping. Wrapped base64 is fine here — the
pipeline decodes tolerantly — but unwrapped is tidier.) Paste the clipboard
contents as the secret value. Never commit the raw `.p8`, `.p12`, or profile;
`.gitignore` already blocks them.

---

## Cutting a build

### TestFlight beta

Any of:

- **Tag:** `git tag v0.1.0-beta.1 && git push origin v0.1.0-beta.1`
- **GitHub Release:** publish a release for the tag with **"Set as a pre-release"** ticked.
- **Manually:** Actions → **Release** → **Run workflow** → target **testflight**
  (optionally set a version).

The build appears in App Store Connect → TestFlight after Apple finishes
processing (a few minutes).

### App Store release

Any of:

- **Tag:** `git tag v0.1.0 && git push origin v0.1.0`
- **GitHub Release:** publish a normal (non-pre-release) release.
- **Manually:** Actions → **Release** → **Run workflow** → target **appstore**.

By default this **only uploads the binary** — it does not submit for review. To
submit automatically (only once metadata and screenshots already exist), run the
workflow manually with **submit_for_review** checked.

---

## App icon and Top Shelf images

Apple rejects a tvOS build that has no app icon or Top Shelf image, so these ship
in the repository and need no manual step at release time. They live in
`MusicAssistant/Assets.xcassets/App Icon & Top Shelf Image.brandassets` and cover
everything App Store Connect asks for: the layered home-screen icon (400×240 @1x
and @2x), the layered 1280×768 App Store icon, and both Top Shelf images (1920×720
and 2320×720, each @1x and @2x).

The PNGs are generated — the editable vector sources and the rules the artwork has
to follow are in [`Design/README.md`](../Design/README.md). After changing any of
them run `Design/generate-assets.sh` and commit the regenerated PNGs.

This is separate from the **App Store screenshots**, which are still manual (see
below).

---

## Toolchain

`ci.yml` and `release.yml` select the same Xcode with `maxim-lobanov/setup-xcode`
(the `xcode-version` input) on the `macos-15` runner. To change it, set the same
version in both files; it has to be one the
[runner image](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md)
ships. Apple only accepts uploads built with the Xcode and SDK generation it
currently requires, so move the pin when that requirement changes.

---

## Privacy manifest and export compliance

- **Privacy manifest:** `MusicAssistant/PrivacyInfo.xcprivacy` is part of the app
  target's sources, so XcodeGen copies it into the app bundle. It declares no
  tracking, no tracking domains, no collected data, and one required-reason API:
  `UserDefaults` (reason `CA92.1`, app settings). When the app starts using another
  [required-reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)
  (file timestamps, system boot time, disk space, active keyboards, or
  `UserDefaults` for another purpose), add its category and reason there. If the
  app starts collecting data or tracking, also update the manifest's data and
  tracking entries and the App Privacy answers in App Store Connect.
- **Export compliance:** `ITSAppUsesNonExemptEncryption` is `false` in
  `project.yml`, so App Store Connect does not ask about encryption for each build.
  Change it if the app ever ships its own (non-standard) encryption.

---

## What still has to be done by hand

1. **TestFlight test info** — for **external** testers, fill in the test
   information and beta app description, and pass Apple's one-time Beta App Review.
   Internal testers (your team) get builds immediately with no review.
2. **App Store Connect, before the first submission:**
   - Age rating questionnaire.
   - App Privacy answers: **Data Not Collected**.
   - Privacy policy URL and support URL.
   - Category.
   - Description, keywords and the other store text.
   - Apple TV screenshots (1920×1080 or 3840×2160).
   - App Review notes.
3. **Submit for review** — the first App Store submission is best done by hand in
   App Store Connect once everything above is in place. After that you can use the
   manual `submit_for_review` option.

### Optional: manage metadata with fastlane

Metadata and screenshots can later be version-controlled and pushed with
[`deliver`](https://docs.fastlane.tools/actions/deliver/):

```sh
bundle exec fastlane deliver init      # pull current metadata into fastlane/metadata
# edit fastlane/metadata + fastlane/screenshots, then:
bundle exec fastlane deliver --platform appletvos
```

If you adopt this, drop `skip_metadata`/`skip_screenshots` from the `release`
lane. It's intentionally left out of the automated pipeline for now so the first
release stays under manual control.

---

## Local dry runs (no upload)

You can validate the fastlane setup locally without touching Apple:

```sh
bundle install
bundle exec fastlane lanes        # list lanes
```

A full `fastlane beta`/`release` run needs the secrets above exported in your
shell and a real signing identity, so it's normally only run on CI.
