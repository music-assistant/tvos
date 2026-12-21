# Music Assistant tvOS Dashboard Launch Contract — v1

This document is the **normative contract** between the Music Assistant server (the dashboard
controller and the AirPlay provider's dashboard adapter) and the Music Assistant tvOS app.
Both sides are implemented and tested against this document. Changes require a version bump
(see [Versioning](#versioning)).

Related server pieces: dashboard controller (`dashboard/*` API commands, server PR #4887),
AirPlay Companion support (server PR #4882). The app bundle identifier is
`io.music-assistant.tvos`; the custom URL scheme is `musicassistant`.

## Roles

- **Dashboard controller** (server core): owns dashboard registrations, sessions, guest viewer
  codes, and URL resolution.
- **AirPlay dashboard adapter** (server, AirPlay provider): registers eligible Apple TVs as
  dashboard endpoints, and on show resolves a dashboard URL, wraps it in the launch URI below,
  and launches the app via the Companion protocol (`launch_app` with a URL payload).
- **tvOS app**: renders dashboards natively. It **never registers itself** as a dashboard
  endpoint for an Apple TV that the AirPlay adapter manages — the adapter owns the
  registration; the app is launch-target only.

## Launch URI

```text
musicassistant://dashboard/show?v=1&type=<type>&target=<encoded-url>&dashboard_id=<id>
```

Delivered via Companion `_launchApp` with the URI in the `_urlS` field. Identical for cold
launches (app not running) and warm launches (app running; delivered through `onOpenURL`).

| Param | Required | Meaning |
|---|---|---|
| `v` | yes | Contract version. This document specifies `1`. |
| `type` | yes | Dashboard type: `now_playing`, `party`, or `music_quiz` (shared `DashboardType` values). |
| `target` | yes | The resolved dashboard URL, URL-encoded as one opaque query value. See [Target URL](#target-url). |
| `dashboard_id` | yes | The adapter's registered dashboard endpoint id for this Apple TV (`airplay_<protocol id>`). Used by the app to track *its own* session in `DASHBOARD_SESSIONS_UPDATED`. |

Rules:

- Unknown extra query parameters MUST be ignored (forward compatibility).
- The app MUST validate: scheme `musicassistant`, host `dashboard`, path `/show`, `v` == `1`,
  `target` decodes to a syntactically valid `http`/`https` URL. Structural violations are
  rejected without state changes and logged **with sensitive values redacted**.
- A structurally valid URI whose `type` value is unrecognized, or a `type` the app knows but
  cannot render yet → the *unsupported dashboard* state (not an error crash, not the home screen).
- Repeated delivery of an equivalent intent is **idempotent**. The idempotency key is
  **(server origin, `type`, player)** — the active session is kept and the new `target`'s
  guest code is ignored. A different `dashboard_id` on an otherwise-equivalent intent is
  **adopted** for session tracking without restarting the dashboard.
- A show intent with a different `type`/player/server **replaces** the current dashboard: the
  app cancels subscriptions and transient work, tears down a guest-only session, and starts the
  new dashboard. Stale events from the replaced session MUST be discarded.
- A replacement may also be observed through the session list first (the app's `dashboard_id`
  reappearing with a different `type`/player). The app then **adopts the new `type`/player in
  place** on its existing authenticated connection; the racing launch URI (whichever order it
  arrives in) must land idempotently with the same outcome.

Example:

```text
musicassistant://dashboard/show?v=1&type=now_playing&target=http%3A%2F%2F192.168.1.10%3A8095%2F%3Fdashboard%3DABC123%26path%3D%252Fnow-playing%253Fplayer%253Dap1234567890ab%2526dashboard_id%253Dairplay_ap1234567890ab%2526viewer_key%253DK3y-x_Y&dashboard_id=airplay_ap1234567890ab
```

## Target URL

The `target` value is the same dashboard URL a web-based viewer would load. For native apps the
adapter resolves the **local** form:

```text
http(s)://<host>:<port>/?dashboard=<viewer-code>&path=<route>
```

- Origin: the MA server's base URL, reachable on the LAN (plain `http` is valid — native apps
  are not bound by the Cast receiver's https requirement).
- `dashboard`: a **one-time, short-lived viewer join code** (minted per show intent for the
  `dashboard_viewer` guest user). It is the only sign-in credential in the URL; it contains
  no long-lived secret.
- `path`: the dashboard route, URL-encoded: `/party`, `/music-quiz/dashboard`, or
  `/now-playing?player=<player_id>`. A current server also adds the `dashboard_id` and
  `viewer_key` query values (e.g. `/party?dashboard_id=<id>&viewer_key=<key>`); `viewer_key`
  is a per-cast secret. The app derives `player_id` for `now_playing` from this route's
  `player` query value; if `type=now_playing` and no player can be derived, the URI is
  invalid.
- A `target` whose host is `app.music-assistant.io` (remote-access form, carries `remote_id`)
  is **unsupported in v1**: the app shows the unsupported/error state explaining that the
  server must be reachable locally. (Companion launches only happen on the LAN, so the adapter
  always resolves the local form; this rule is defense in depth.)

## Server identity and authentication selection

On every show intent the app resolves the target server **before** choosing credentials:

1. `GET <origin>/info` (unauthenticated) → `ServerInfoMessage` JSON. The app uses `server_id`
   (stable server identity), `schema_version` / `min_supported_schema_version` (compatibility
   gate), and `name` (display).
2. If the Keychain holds a durable token for this `server_id` **and** it authenticates, use it.
   The guest code in `target` is then ignored (and stays unused — codes are one-time and
   expire on their own).
3. Otherwise redeem the viewer code: command `auth/join_code/exchange` with args
   `{"code": "<viewer-code>"}` (unauthenticated; also available as `POST <origin>/api`).
   Response: `{"success": true, "access_token": "<jwt>", "user": {"user_id", "username",
   "role"}}` or `{"success": false, "error": "..."}`. The exchange is rate-limited server-side;
   the app MUST NOT retry a failed exchange in a loop.
4. The resulting guest session is **scoped to the active dashboard session**: kept for
   foreground reconnects while the dashboard is showing, discarded at hide/return home/replacement.
   Guest tokens are held in memory (or Keychain marked session-scoped) and never logged.
5. The guest role cannot send player commands (`players/cmd/*` requires the
   `players.control` scope). When the authenticated user's `role` is `guest`, the app offers
   no transport controls; choosing which player to follow stays available.

## WebSocket session

- Endpoint: `<origin>/ws`. On connect the server sends `ServerInfoMessage`.
- Authenticate with command `auth`, args `{"token": "<jwt>"}` before other commands.
- Command envelope: `{"message_id": <str|int>, "command": "<name>", "args": {...}}` →
  `SuccessResultMessage` (`message_id`, `result`) or `ErrorResultMessage` (`message_id`,
  `error_code`, `details`). Events arrive as `{"event": "<EventType>", "object_id": ...,
  "data": ...}`.
- After **every** (re)connect the app fetches a fresh snapshot for the active dashboard before
  applying incremental events (players/queues for `now_playing`; plugin state for
  party/quiz). Events received before the snapshot completes are dropped or replayed against
  it — never applied to stale state.
- The app MUST NOT depend on the socket surviving backgrounding; tvOS will kill it. Foreground
  → reconnect with bounded exponential backoff, re-auth, re-snapshot.

## Session lifecycle and hide

- The dashboard controller tracks one `DashboardSession` per endpoint and broadcasts
  `DASHBOARD_SESSIONS_UPDATED` (full session list) on every change. A session is
  `{"dashboard_id", "name", "dashboard", "player_id"}`; `dashboard` holds its type.
- While showing, the app subscribes to that event (and fetches `dashboard/sessions` after every
  connect) and matches sessions by its launch URI's `dashboard_id`:
  - session present with same `type`/player → keep showing;
  - session present with different `type`/player → treat as replacement (the adapter also
    delivers a new launch URI, whichever arrives first wins; the outcome must be identical);
  - session **absent** → hide: return to the home screen, cancel subscriptions, close the socket if the
    session was guest-only, drop the guest token.
- **Hide never launches the app.** The adapter performs no Companion action on hide; an app
  that isn't running simply has nothing to do. (pyatv exposes no foreground-app query, so this
  is the only reliable semantics.)
- On MA restart registrations and sessions are empty until re-registration; the app treats
  "connected + my `dashboard_id` has no session" exactly like hide.

## Viewer session expiry

Viewer codes are one-time and short-lived (one hour). The exchanged guest token lives one day
and cannot be refreshed. Within that lifetime, reconnects reuse the token. If the token
expires or is revoked while a dashboard is showing, the app enters the error state; recovery
is a fresh show intent from the server side, which the app always handles as a new session.
The app never mints codes itself.

## Logging and redaction

Never log: viewer codes, `viewer_key` values, JWTs, `Authorization` headers, the full
`target` value. Log the `target` origin, `type`, `dashboard_id`, and a redacted marker for the
code (`dashboard=<redacted>`). This applies to console logs, error surfaces, and crash metadata.

## Versioning

- `v` is bumped only for breaking changes to this contract; additive query params are allowed
  within `v=1`.
- The app rejects URIs with `v` != supported version(s) into the unsupported state (message
  includes both versions).
- The adapter pins the `v` it emits; server and app releases coordinate through this document
  (kept in this repository, referenced by the server PR).
