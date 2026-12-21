Default (crown) logo assets - spec for the code phase
======================================================

Source (part 2): img\crown-new\crown-eyes-fade.gif (360x640, 82 rendered
steps at 20 FPS = 4.1 s, made by img\crown-new\build_crown_eyes_gif.py
from the part-1 frame_000.tga artwork). The GIF holds the full image,
fades everything except the two eyes (the near-white slashes on the
V-arms below-left and below-right of the swordsman) to black, glows the
eyes (bright core + cyan halo), then fades them to black.
The part-1 atlases (sword-raise animation) are preserved in
img\crown-new\superseded-part1\; the pre-crown band atlases are in
img\crown-new\band-superseded\.

Build: build_default_crown.py in this folder (PIL). Re-run to regenerate.
The 82 GIF steps (recovered by expanding stored frames by duration) are
resampled uniformly to 32 frames - the most the 4x8 atlas holds.

Geometry (same grid math as Notify.lua, square cells):
  - Cell 128x128. Portrait art scaled 360x640 -> 72x128, centred (x offset 28),
    then scaled to 78% and composited on a guild-style disc (see below).
  - Atlases 512x1024 = 4 cols x 8 rows of 128x128 cells. Frames 0-31 used
    (all cells; the part-1 build used 0-29).
  - Suggested playback: 7.8049 FPS (20*32/82, per-style fps in Notify.lua)
    = 4.1 s, matching the GIF. Hold the last frame (a black disc) and fade
    out, handing back to the static icon underneath, which crossfades in
    over the black disc. Frame 31 -> 0 is NOT a seamless loop (black ->
    full image), do not loop raw.
  - Statics are 128x128 and pixel-identical to atlas frame 0, so the
    takeover hand-over is seamless. GIF frame 0 is pixel-identical to the
    part-1 source, so the statics rebuild byte-identically.

Black knockout: alpha = screen blend of RGB, 1-(1-R)(1-G)(1-B), with a 0.02
floor rescaled to full range; RGB unpremultiplied.

Disc + ring (added later, matching the guild logo): every frame/static is
composited onto a near-black disc (RGB 5,8,12, sampled from the guild base;
filled circle, corners transparent) with a 3px ring at the disc edge - frost
blue sampled from the art (brightened mean of strong pixels) on the original,
white on the white variants. In Class/Custom modes the white version is
vertex-tinted in code: the black disc is unaffected, crown + ring take the
tint, like the guild logo's lettering + ring.

Files:
  MinimapIcon-crown.tga        resting icon (frame 0): frost-blue crown on
                               the black disc with frost ring. Use for widget
                               + minimap in "default" colour mode.
  Logo-crown-white.tga         resting icon (frame 0): black disc, white
                               crown + ring. Tint with vertex colour to replace
                               the original in Class/Custom logo-colour modes.
  Anim-Crown-full.tga          takeover animation (disc + ring in every
                               frame), original frost blue, BLEND full-frame.
                               Hide the static icon while it plays (like Neon
                               write-on), restore after.
  Anim-Crown-full-white.tga    takeover animation, white crown + ring on the
                               black disc. Tint with vertex colour in
                               Class/Custom modes.
  HoverGlow.tga, HoverDisk.tga byte-identical copies of the guild hover
                               textures (white, tinted by the glow colour in
                               code). Default-mode glow colour follows the
                               logo set: the crown ring's frost blue
                               (70,182,240) for "default", SoulShatter red
                               for "guild" (see Hover.lua UI.GlowColor).

Format: 32-bit uncompressed TGA, descriptor 0x08, TRUEVISION footer -
identical to the guild files (65580 bytes statics, 2097196 bytes atlases).

Code phase (done): Hover.lua/Notify.lua pick img\default\ or img\guild\ by
the saved logoSet ("default" crown / "guild" SoulShatter, Widget window >
Logo; shared with the minimap button; existing users start on "default").
ApplyLogoTo draws MinimapIcon-crown untinted, or Logo-crown-white tinted
in Class/Custom modes, ignoring dark/light. PlayNotify plays this crown
atlas as a full-frame takeover (static icon hidden, restored under the
fade-out) at the style's own fps (7.8049); the guild band animations are
unchanged (10 FPS).
