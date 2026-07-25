# App icon and Top Shelf artwork

The tvOS brand assets are vector-authored here and rasterised into
`MusicAssistant/Assets.xcassets/App Icon & Top Shelf Image.brandassets`. The
asset catalog holds only generated PNGs — always edit the SVGs in this folder
and re-run the generator, never the PNGs.

```sh
brew install librsvg     # provides rsvg-convert
Design/generate-assets.sh
```

## Sources

`sources/` holds verbatim copies of the shared Music Assistant brand artwork so
the tvOS app never reaches outside its own repository at build time:

| File | Origin |
| --- | --- |
| `sources/ma-mark.svg` | `frontend/src/assets/icon.svg` — the square app mark |
| `sources/ma-logo--light.svg` | `music-assistant.io/src/assets/ma-logo--light.svg` — mark + wordmark, for dark backgrounds |
| `sources/ma-logo--dark.svg` | `music-assistant.io/src/assets/ma-logo--dark.svg` — mark + wordmark, for light backgrounds |

Refresh these from the upstream repositories when the brand changes, then
re-derive the layer SVGs below from them.

## What gets generated

| Design source | Asset | Renditions |
| --- | --- | --- |
| `app-icon-back.svg` / `-middle.svg` / `-front.svg` | `App Icon.imagestack` | 400×240 @1x, 800×480 @2x per layer |
| same three | `App Icon - App Store.imagestack` | 1280×768 @1x per layer |
| `top-shelf.svg` | `Top Shelf Image.imageset` | 1920×720 @1x, 3840×1440 @2x |
| `top-shelf-wide.svg` | `Top Shelf Image Wide.imageset` | 2320×720 @1x, 4640×1440 @2x |

`app-icon-preview.svg` is not used by the build; it is the same composition
flattened into one image, for looking at the icon without Xcode.

## Rules the artwork has to keep

tvOS app icons are *layered* — the system slides the layers against each other
to produce the parallax effect when the icon gets focus. Breaking any of the
following is a common cause of App Store rejection:

- **Three layers, back to front.** The back layer is the opaque brand field,
  the middle layer is the Music Assistant mark, the front layer is the bars
  inside the mark. Keeping the finest detail on the front layer is what makes
  the parallax read as depth.
- **The back layer and both Top Shelf images must be fully opaque.** The
  generator fails if any of them ends up with an alpha channel.
- **Full-bleed rectangles, no rounded corners.** tvOS masks and scales the icon
  itself; baking in a corner radius double-rounds it.
- **Keep the mark inside the safe area.** The icon is authored at 400×240 with
  the mark 150pt tall and centred, leaving 45pt clear top and bottom, so the
  focus zoom and parallax offset never crop it.
- Every rendition is an exact multiple of the 400×240 canvas (2x for the home
  screen @2x, 3.2x for the 1280×768 App Store icon), so one design scales to all
  of them without reflowing.

The layered composition is deliberately simple — a brand gradient, the mark, the
bars. It is a solid starting point rather than a finished piece of art direction;
a designer may well want to rework the depth and lighting.
