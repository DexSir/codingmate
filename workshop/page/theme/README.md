# The Workshop page theme

One look for every addon's Steam Workshop page: the sky from the Steam profile picture, with
the addon's own things on it as stickers.

## What stays the same on every addon

- **The sky.** `background.png` is the profile picture's background with the logo taken out.
  Use it as it is, stretched to the picture's shape (`class="pic sky"`). Its soft aqua top,
  the darker teal stripe left of the middle and the pale bottom are what people recognise.
  Don't add rays, clouds, sparkles or a second background colour.
- **Stickers.** Everything on the sky is flat: a thick navy outline (`#171545`), a white
  die-cut edge and a hard shadow in the sky's own deep teal (`T.die(...)`). No gradients, no
  soft shadows.
- **The lettering.** Titles and headers in Carter One: white letters, red edge, dark red block,
  navy outline (`T.letters`). Speech and small print in Nunito ExtraBold, code in Consolas.
- **The sizes.** Banner 1260x420, section headers 1260x140, thumbnail 512x512, GIF frame
  1260x760. Steam shows the pictures at half size, so nothing that must be read is under 28 px.
- **Still parts stay still.** In a moving picture the sky, the title and the tagline never move.

## What changes per addon

- The mascot (here the robot, `T.robot`) and what it is doing.
- The title, the tagline and the header words.
- The small label stickers (here E2, SF and `</>`) and their accent colours.
- The piece of the addon it shows off (here an editor card with code, `T.card`).

## Files

- `background.png`: the sky, 1280x1280.
  The same smooth picture is used in stills and in everything that becomes a GIF; the GIF
  encoder dithers it.
- `theme.css`: the sky, and the magenta cover that stays until the fonts are loaded.
- `theme.js`: the drawing helpers (`T.*`), each with a comment.

## Starting a page for another addon

1. Copy this folder next to the new addon's pages. Keep `background.png` and `theme.css`.
2. In `theme.js`, replace `T.robot` with the new mascot and drop helpers the addon doesn't
   need (`T.card`, `T.player`). Keep `T.start`, `T.die`, `T.letters`, `T.tag`, `T.chip`.
3. Copy `banner.html` and one `header-*.html` as templates. A page is one
   `<div class="pic sky">` with an `<svg class="scene">`, and one call:

   ```js
   T.start(0.8, function (t, moving) { T.draw(T.defs + ...); });
   ```

   `t` is the moment of the loop, 0 to 1, taken from `?t=` in the address; without it the
   page draws its still at the given moment (0.8 above). Everything must follow from `t`
   alone: no CSS animations, timers or random numbers, and `t=1` must look like `t=0`.
   `<meta name="loop" content="3000ms 30">` says how long the loop is and how many pictures.
4. Give the picture one clear focal point, let stickers overlap each other, and use few of them.
