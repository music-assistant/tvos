#!/usr/bin/env bash
# Update MusicAssistant/Localizable.xcstrings with the app's current strings, as
# Xcode does when it builds the app: new strings are added and strings no longer
# in the code are marked stale.
#
# Usage: scripts/sync-strings.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
derived_data="$root/build/strings"

cd "$root"
xcodegen generate --quiet
xcodebuild build -quiet \
    -project MusicAssistant.xcodeproj -scheme MusicAssistant -configuration Debug \
    -destination "generic/platform=tvOS Simulator" -derivedDataPath "$derived_data" \
    CODE_SIGNING_ALLOWED=NO

# The strings the compiler found in the app target (not the tests or the package),
# passed in one call: a call sees only its own files and marks the rest stale.
stringsdata=()
while IFS= read -r -d '' file; do
    stringsdata+=("$file")
done < <(find "$derived_data/Build/Intermediates.noindex" \
    -path '*/MusicAssistant.build/Objects-normal/*' -name '*.stringsdata' -print0)
xcrun xcstringstool sync MusicAssistant/Localizable.xcstrings --stringsdata "${stringsdata[@]}"
echo "==> MusicAssistant/Localizable.xcstrings updated from ${#stringsdata[@]} file(s)"
