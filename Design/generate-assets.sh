#!/usr/bin/env bash
#
# Rasterises the Design/*.svg sources into the app's asset catalog.
#
# The asset catalog only ever contains generated PNGs; the SVGs next to this
# script are the editable originals. Run this after changing any of them.
#
#   brew install librsvg     # provides rsvg-convert
#   Design/generate-assets.sh
#
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if ! command -v rsvg-convert >/dev/null 2>&1; then
  echo "rsvg-convert not found. Install it with: brew install librsvg" >&2
  exit 1
fi

BRAND="MusicAssistant/Assets.xcassets/App Icon & Top Shelf Image.brandassets"

render() { # render <svg> <width> <height> <destination>
  rsvg-convert --width "$2" --height "$3" --keep-aspect-ratio \
    --output "$4" "$1"
  echo "  $2x$3  ${4#*.brandassets/}"
}

echo "App Icon.imagestack (400x240 @1x, 800x480 @2x)"
for layer in back middle front; do
  stack_layer="$(tr '[:lower:]' '[:upper:]' <<<"${layer:0:1}")${layer:1}.imagestacklayer"
  dest="$BRAND/App Icon.imagestack/$stack_layer/Content.imageset"
  render "Design/app-icon-$layer.svg" 400 240 "$dest/$layer.png"
  render "Design/app-icon-$layer.svg" 800 480 "$dest/$layer@2x.png"
done

echo "App Icon - App Store.imagestack (1280x768 @1x)"
for layer in back middle front; do
  stack_layer="$(tr '[:lower:]' '[:upper:]' <<<"${layer:0:1}")${layer:1}.imagestacklayer"
  dest="$BRAND/App Icon - App Store.imagestack/$stack_layer/Content.imageset"
  render "Design/app-icon-$layer.svg" 1280 768 "$dest/$layer.png"
done

echo "Top Shelf Image.imageset (1920x720 @1x, 3840x1440 @2x)"
render Design/top-shelf.svg 1920 720 "$BRAND/Top Shelf Image.imageset/top-shelf.png"
render Design/top-shelf.svg 3840 1440 "$BRAND/Top Shelf Image.imageset/top-shelf@2x.png"

echo "Top Shelf Image Wide.imageset (2320x720 @1x, 4640x1440 @2x)"
render Design/top-shelf-wide.svg 2320 720 "$BRAND/Top Shelf Image Wide.imageset/top-shelf-wide.png"
render Design/top-shelf-wide.svg 4640 1440 "$BRAND/Top Shelf Image Wide.imageset/top-shelf-wide@2x.png"

# tvOS refuses a transparent back layer, and actool refuses a transparent top
# shelf image. rsvg-convert writes a truecolour (alpha-free) PNG whenever the
# rendered artwork is fully opaque, so an alpha channel here means the SVG
# picked up transparency somewhere and would fail App Store validation.
echo "Checking opaque assets have no alpha channel"
opaque_failures=0
while IFS= read -r png; do
  if [[ "$(sips -g hasAlpha "$png" | tail -1 | awk '{print $2}')" != "no" ]]; then
    echo "  ERROR: $png must be fully opaque but has an alpha channel" >&2
    opaque_failures=1
  fi
done < <(find "$BRAND" -name 'back*.png' -o -name 'top-shelf*.png')
[[ $opaque_failures -eq 0 ]] || exit 1

echo "Done."
