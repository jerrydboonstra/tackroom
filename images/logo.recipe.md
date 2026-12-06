# Recipe: the tackroom logo

Made 2026-11-29: three image runs with the imagegen tool of codex-cli 0.169.0, then hand edits with ImageMagick.

Steps 4 and 5 run on macOS only: step 4 uses its Copperplate font.

- logo.png sha256 67ed3bc424b542c0d358107f4ee692843ac8960c680e572e69dec3169e7fe2bd
- logo-square.png sha256 833297dbcf84d7e54e59d1cab5dd33fd868290a932449c0d234886fc4fbeb0fb
- favicon.png sha256 b83fda88a526b05d05b35d3bdeee4bbfd6f3755c41e5d600d6ac239d98d544c2
- social.png sha256 ba54da2d77df4e9cee07ebf925fee48074fc7277c6f0041b05cae0a069c4f170
- social-plain.png sha256 d079b7fd5e3588ec48796e56d14df6509110543ba4695fc2ec830086678f5678

- logo.png: the door cut out, no background. The README's logo.
- logo-square.png: the door on its cream square.
- favicon.png: the cut-out, centred in a square, 128 px.
- social-plain.png: the 1280x640 card with no tagline: the cut-out and the name set in Copperplate on #FDE5A5.
- social.png: the social preview: social-plain.png with the tagline "One way for scripts and agents to ask for a secret, from any password manager." set in Georgia, 30 pt, #4a2a18, in two centred lines under the name, then the line "github.com/jerrydboonstra/tackroom" in Georgia, 22 pt, #4a2a18, centred below it.

## 1. The base door (generate)

From imagegen kit pack fine-stipple, palette 3.

Use the $imagegen image generation tool to make this image. A square 1:1 logo: a plank door with an iron hasp and a closed padlock, one bold shape filling about three quarters of the frame, centred, on a plain off-white ground #F7F6F1. Fine stipple style: all light and shade made of small dots, lit from the upper left, dense in shadow and sparse in light. Colours only from #6F1D1B, #BB9457, #99582A, #432818 and #FFE6A7, the subject mostly in a dark one. A strong, simple silhouette. No gradients, no outlines, no text. Save it as ./kit-stipple.png. Save the generated image as it is: no resizing, cropping or recolouring. Reply with the file path only.

## 2. The combined door (edit of 1, with a red-lock render and a one-red-rivet render as references)

Use the $imagegen image generation tool (the image_gen tool) to edit the first attached image into a new square 1:1 image, borrowing from the second and third only as said.
Keep exactly:
- The arched door's silhouette, proportions and position in the frame from image 1, with its thick rounded frame and vertical planks separated by dark grooves.
- The fine stipple dot-grain rendering everywhere, as in image 1.
- The WOOD GRAIN of image 1 on every plank: flowing, wavy grain lines and oval knots drawn in stipple, in warm browns. This grain is the most important thing to preserve; do not flatten the planks into plain texture as in images 2 and 3.
- A dark iron-brown hasp strap running horizontally across the door, lying wholly on the door (both ends inside the frame, nothing hanging past the edge), with a small staple loop near its right end.
Change only:
1. Background: a flat, even, warm cream-apricot ground #FFE6A7 behind the door, with no gradient, vignette or texture. Add a solid, crisp dark #432818 outline all round the door's outer edge.
2. Padlock: replace image 1's tan padlock with the wine-red #6F1D1B squared padlock from image 2. Its body is a squared rectangle with slightly rounded corners and a flat bottom, never a heart or shield. Its shackle is a complete tan #BB9457 metal arc. Both shackle legs go down into the top of the body, and the shackle passes through the hasp's staple loop, so the lock is plainly closed. The body carries one plain dark keyhole (round top, tapered slot) and nothing else: no curl, no ornament, no engraving, no highlight swirl. Draw it bold and simple so it reads at small size.
3. Rivets: on the hasp strap, make exactly ONE rivet a large, bold, wine-red #6F1D1B dome, the biggest rivet on the strap, big enough to still read as a red dot when the whole image is 32 px wide. Put it on the left part of the strap, well away from the red lock. Ring it with a clear band of strap metal that is visibly lighter (#99582A) or darker (#432818) than the red, so the rivet and the lock never touch or merge into one red shape. Any other rivets (at most two) are small, dull, unpainted iron-brown domes.
4. One curl, made of the wood itself: in the grain of ONE plank, in an open area that the hasp and lock do not cover (for example the upper-left plank, above the hasp), let the flowing grain lines bend inward into a single clean spiral curl. It should look like an oversized knot that has wound itself into a slightly too-perfect spiral, a touch unnatural and machine-made. Draw it with the same stipple dots and the same wood colours as the surrounding grain (#99582A, #BB9457, #432818 tones). It is flat grain in the wood surface, not raised, not metal, not gold, not an inlay or ornament, and it does not sit on the lock or the hasp. Make it large and clear, about a third of the plank's width across, with 2 to 3 turns and plainly visible line spacing, so the spiral still reads at 64 px. The grain lines above and below the spiral must flow continuously into and out of it, so it is clearly part of the grain. There is only one spiral in the whole image; all other knots stay ordinary ovals.
5. Palette: limit every colour to #6F1D1B (wine red: lock body and the one rivet only), #BB9457 (tan: shackle, grain highlights), #99582A (mid brown: wood, hasp), #432818 (dark brown: outline, grooves, shadows, keyhole) and #FFE6A7 (ground).
Do not add any text, letters, numbers, logos, signatures, people, hands or animals. Output a square 1:1 image.
Save it as ./r3-combined.png. Save the generated image as it is: no resizing, cropping or recolouring. Reply with the file path only.

## 3. A second edit of 2

Use the $imagegen image generation tool (the image_gen tool) to edit the attached image into a new square 1:1 image.
Keep exactly: the arched door, its dark outline and thick rounded frame, every plank and groove, all the stippled wood grain and knots, the single spiral curl in the grain of the upper-left plank in the same place and size, the hasp strap, the staple loop, the closed wine-red squared padlock with its tan shackle and plain keyhole, the small dull rivets, the colours, the flat cream-apricot ground #FFE6A7, the same framing.
Change only: the one wine-red rivet on the left of the hasp strap. Make it a much bigger bold dome, about 1.8 times its present diameter, taller than the strap, brighter and more saturated wine red with a small light highlight, with a crisp dark #432818 ring round it, in the same place. It must read as a clear red dot when the whole image is 32 px wide. It must not touch the padlock.
Do not add any text, letters, numbers, logos, people, hands or animals.
Save it as ./r3-combined-2.png. Save the generated image as it is: no resizing, cropping or recolouring. Reply with the file path only.

## 4. Hand edit of 3

The script below, run from the repository root on the image from step 3, kept unchanged as images/source/door-render.png.
It covers the curl with plain grain, makes
the rivets one colour, smooths the metal's stipple and traces the initials in the grain.

```sh
#!/usr/bin/env bash
# Reads $src, the image from step 3; writes door.png.
set -eu
src=images/source/door-render.png
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# 1. the spiral: that stretch of the plank is replaced by the same plank's grain 390 px lower, inside an outline that
# follows the frame's curve and the groove, softened at its edges
magick "$src" -crop 1254x864+0+390 +repage -background black -extent 1254x1254 "$T/shift.png"
magick -size 1254x1254 xc:black -fill white -draw 'polygon 389,292 389,590 271,596 273,468 280,420 290,385 306,350 326,327 350,308' -blur 0x2.5 "$T/outline.png"
# soft at top and bottom, where the patch meets the plank's own grain
magick -size 1254x1254 xc:black -fill white -draw 'rectangle 0,345 1253,545' -blur 0x16 "$T/band.png"
magick "$T/outline.png" "$T/band.png" -compose Multiply -composite "$T/m.png"
# the plank is lit from above: lift the patch's top to match
magick -size 1254x1254 xc:black \( -size 1254x200 gradient:'#503418-#000000' \) -geometry +0+330 -compose Over -composite "$T/light.png"
magick "$T/shift.png" "$T/light.png" -compose Screen -composite "$T/shift.png"
magick "$T/shift.png" "$T/m.png" -alpha off -compose CopyOpacity -composite "$T/s.png"
magick "$src" "$T/s.png" -compose Over -composite "$T/b.png"
# patch <in> <out> <from centre x y> <to centre x y> <half width> <half height> <softening>: a round patch moved
patch() {
  local w=$((2 * $7 + 40)) h=$((2 * $8 + 40))
  magick "$1" -crop ${w}x${h}+$(($3 - w / 2))+$(($4 - h / 2)) +repage "$T/p.png"
  magick -size ${w}x${h} xc:black -fill white -draw "ellipse $((w / 2)),$((h / 2)) $7,$8 0,360" -blur 0x$9 "$T/m.png"
  magick "$T/p.png" "$T/m.png" -alpha off -compose CopyOpacity -composite "$T/p.png"
  magick "$1" "$T/p.png" -geometry +$(($5 - w / 2))+$(($6 - h / 2)) -compose Over -composite "$2"
}
# 2. the red rivet: strap texture over it, then the plain rivet next to it
patch "$T/b.png" "$T/c.png" 678 637   472 636   55 55 3
patch "$T/c.png" "$T/d.png" 603 638   474 637   31 31 2
# 2b. the render's metal stipple holds tiny curl-shaped strokes: smooth the strap, the hasp plate and their rivets, then
# give the metal plain dot grain back
magick "$T/d.png" -statistic Median 7x7 -blur 0x0.7 "$T/smooth.png"
magick "$T/d.png" -statistic Median 13x13 -blur 0x1 "$T/heads-src.png"
magick -size 1254x1254 xc:black -fill white -draw 'roundrectangle 418,590 868,684 40,40' -draw 'roundrectangle 912,550 982,716 14,14' -blur 0x2 "$T/metal.png"
magick -size 1254x1254 xc:black -fill white -draw 'circle 474,636 474,666' -draw 'circle 603,637 603,667' -draw 'circle 951,637 951,667' -blur 0x2 "$T/heads.png"
# dots <seed> <share kept 0-100> <out>: round specks about 4 px across on black
dots() { magick -seed "$1" -size 418x418 xc:gray +noise Random -colorspace sRGB -channel G -separate +channel -threshold "$2%" -resize 1254x1254 -blur 0x0.8 -level 25%,75% "$3"; }
dots 7 89 "$T/dark.png"; dots 23 93 "$T/light.png"
magick -size 1254x1254 xc:'#3a1806' \( "$T/dark.png" -evaluate Multiply 0.75 \) -alpha off -compose CopyOpacity -composite "$T/dk.png"
magick -size 1254x1254 xc:'#f0a850' \( "$T/light.png" -evaluate Multiply 0.8 \) -alpha off -compose CopyOpacity -composite "$T/lt.png"
magick "$T/smooth.png" "$T/heads-src.png" "$T/heads.png" -compose Over -composite "$T/base.png"
magick "$T/base.png" "$T/dk.png" -compose Over -composite "$T/lt.png" -compose Over -composite "$T/grain.png"
magick "$T/metal.png" "$T/heads.png" -compose Lighten -composite -fill black -draw 'roundrectangle 773,606 833,692 16,16' -draw 'circle 804,732 804,640' "$T/area.png"
magick "$T/grain.png" "$T/area.png" -alpha off -compose CopyOpacity -composite "$T/g.png"
magick "$T/d.png" "$T/g.png" -compose Over -composite "$T/d.png"
# 3. the maker's mark, low in the right plank's corner: only the letters' outline, drawn like a grain line. It wavers a
# little, as grain does, is broken into dots, and has a faint light edge below it as the other grain does.
font=/System/Library/Fonts/Supplemental/Copperplate.ttc
magick -size 1254x1254 xc:black -font "$font" -pointsize 50 -kerning 4 -fill white -stroke white -strokewidth 1 -gravity NorthWest -annotate +750+1108 JDB "$T/text.png"
magick "$T/text.png" -morphology EdgeOut Disk:2.6 -blur 0x0.5 -background black -virtual-pixel black -wave 0.8x29 -gravity center -crop 1254x1254+0+0 +repage "$T/line.png"
magick -seed 41 -size 418x418 xc:gray +noise Random -colorspace sRGB -channel G -separate +channel -threshold 10% -resize 1254x1254 -blur 0x0.9 -level 10%,80% "$T/broken.png"
magick "$T/line.png" "$T/broken.png" -compose Multiply -composite -level 0,85% "$T/mask.png"
magick -size 1254x1254 xc:'#3f1802' \( "$T/mask.png" -evaluate Multiply 0.95 \) -alpha off -compose CopyOpacity -composite "$T/ink.png"
magick -size 1254x1254 xc:'#f6b866' \( "$T/mask.png" -evaluate Multiply 0.6 \) -alpha off -compose CopyOpacity -composite "$T/lit.png"
magick "$T/d.png" "$T/lit.png" -geometry +2+2 -compose Over -composite "$T/ink.png" -geometry +0+0 -compose Over -composite -alpha off -strip door.png
```

## 5. The cut-out

Flood fill to transparent from all four corners at 22% fuzz; take the alpha channel, threshold it at 50%, erode it by a
2 px disk, blur 0.7 px, level 10% to 100%, and use it as the alpha. Then trim and resize for each file above.
