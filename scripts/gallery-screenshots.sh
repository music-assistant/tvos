#!/usr/bin/env bash
# Screenshot every screen-gallery scene (or the given ones) in a tvOS simulator.
#
# Usage: scripts/gallery-screenshots.sh [--device <udid-or-name>] [--out <dir>]
#                                       [--wait <seconds>] [--locale <id>] [scene ...]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
bundle_id="io.music-assistant.tvos"
derived_data="$root/build/gallery"
device=""
out="$root/build/gallery-screenshots"
# Time from launch to screenshot: covers app start, artwork load and fade-in.
wait_seconds=4
# Language and region of the screenshots, whatever the simulator is set to.
locale="en_US"
scenes=()

usage() {
    sed -n '4,5s/^# \{0,1\}//p' "$0"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --device) device="${2:?--device needs a value}"; shift 2 ;;
        --out) out="${2:?--out needs a value}"; shift 2 ;;
        --wait) wait_seconds="${2:?--wait needs a value}"; shift 2 ;;
        --locale) locale="${2:?--locale needs a value}"; shift 2 ;;
        -h | --help) usage; exit 0 ;;
        -*) echo "error: unknown option $1" >&2; usage >&2; exit 64 ;;
        *) scenes+=("$1"); shift ;;
    esac
done

# Available tvOS simulators as "<udid><TAB><name>", one per line.
tvos_devices() {
    xcrun simctl list devices available | awk '
        /^-- / { tvos = ($0 ~ /^-- tvOS /); next }
        tvos && match($0, /\([0-9A-F]+-[0-9A-F-]+\)/) {
            name = substr($0, 1, RSTART - 2)
            sub(/^ +/, "", name)
            print substr($0, RSTART + 1, RLENGTH - 2) "\t" name
        }'
}

devices="$(tvos_devices)"
if [[ -z "$devices" ]]; then
    echo "error: no tvOS simulator available; install the runtime with" \
        "'xcodebuild -downloadPlatform tvOS' and create an Apple TV simulator" >&2
    exit 1
fi
if [[ -n "$device" ]]; then
    udid="$(awk -F '\t' -v d="$device" '$1 == d || $2 == d { print $1; exit }' <<<"$devices")"
    if [[ -z "$udid" ]]; then
        echo "error: no available tvOS simulator matches '$device'" >&2
        exit 1
    fi
else
    booted="$(xcrun simctl list devices booted | grep -oE '[0-9A-F]+-[0-9A-F-]+' || true)"
    udid="$(awk -F '\t' -v b="$booted" 'index(b, $1) { print $1; exit }' <<<"$devices")"
    udid="${udid:-$(head -n 1 <<<"$devices" | cut -f 1)}"
fi

echo "==> Building for simulator $udid"
cd "$root"
xcodegen generate --quiet
xcodebuild build -quiet \
    -project MusicAssistant.xcodeproj -scheme MusicAssistant -configuration Debug \
    -destination "id=$udid" -derivedDataPath "$derived_data" CODE_SIGNING_ALLOWED=NO

echo "==> Booting and installing"
# Leave the simulator as it was found.
booted="$(xcrun simctl list devices booted)"
if [[ "$booted" != *"$udid"* ]]; then
    trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true' EXIT
fi
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl install "$udid" "$derived_data/Build/Products/Debug-appletvsimulator/MusicAssistant.app"

# Scene names as printed by the app; `simctl launch` adds a "<bundle>: <pid>" line.
known_scenes="$(xcrun simctl launch --console --terminate-running-process "$udid" "$bundle_id" \
    --gallery-list | grep -v "^$bundle_id:")"
if [[ ${#scenes[@]} -eq 0 ]]; then
    scenes=()
    while IFS= read -r scene; do scenes+=("$scene"); done <<<"$known_scenes"
fi
for scene in "${scenes[@]}"; do
    if ! grep -qx -- "$scene" <<<"$known_scenes"; then
        echo "error: unknown scene '$scene'; known scenes:" >&2
        echo "$known_scenes" >&2
        exit 64
    fi
done

# Stop the running instance and wait for its process to go: a launch that races
# the teardown can leave the home screen in front.
stop_app() {
    xcrun simctl terminate "$udid" "$bundle_id" >/dev/null 2>&1 || true
    if [[ -n "$pid" ]]; then
        while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
    fi
}

mkdir -p "$out"
failed=()
pid=""
for scene in "${scenes[@]}"; do
    stop_app
    if ! launched="$(xcrun simctl launch --terminate-running-process "$udid" "$bundle_id" \
        --gallery "$scene" -AppleLanguages "(${locale//_/-})" -AppleLocale "$locale" 2>&1)"; then
        echo "error: $scene failed to launch: $launched" >&2
        failed+=("$scene")
        continue
    fi
    pid="${launched##*: }"
    sleep "$wait_seconds"
    # A scene that fails to build exits the app; simulator apps are host processes.
    if ! kill -0 "$pid" 2>/dev/null; then
        echo "error: $scene exited before its screenshot" >&2
        failed+=("$scene")
        continue
    fi
    if ! shot="$(xcrun simctl io "$udid" screenshot --type=png "$out/$scene.png" 2>&1)"; then
        echo "error: $scene screenshot failed: $shot" >&2
        failed+=("$scene")
        continue
    fi
    echo "    $scene"
done
stop_app

echo "==> ${#scenes[@]} scene(s), screenshots in $out"
if [[ ${#failed[@]} -gt 0 ]]; then
    echo "error: failed scenes: ${failed[*]}" >&2
    exit 1
fi
