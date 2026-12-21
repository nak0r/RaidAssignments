from PIL import Image, ImageDraw, ImageChops
import os, struct, shutil, hashlib

base = r"C:\Games\wow335hd\interface\addons\RaidAssignments\img"
src_dir = os.path.join(base, "crown-new")
dst_dir = os.path.join(base, "default")
guild_dir = os.path.join(base, "guild")

# Part 2 source: crown-eyes-fade.gif (360x640, 82 rendered steps at 20 FPS =
# 4.1 s; Pillow stores fewer frames by merging identical hold/black steps,
# so steps are recovered by expanding each stored frame by duration/50ms).
# The GIF holds the full image, fades everything except the two eyes to
# black, glows the eyes, then fades them to black. The 4x8 atlas holds only
# 32 cells, so the 82 steps are resampled uniformly to 32 frames and played
# at 20*32/82 = 7.8049 FPS in Notify.lua to keep the 4.1 s duration.
# Frame 0 of the GIF is pixel-identical to the part-1 frame_000.tga, so the
# static icons rebuild byte-identically (verified by hash) and the takeover
# hand-over from the static icon stays seamless.
GIF_PATH = os.path.join(src_dir, "crown-eyes-fade.gif")
ATLAS_FRAMES = 32
GIF_STEP_MS = 50

# --- inspect guild TGA header/footer so output matches exactly ---
ref = open(os.path.join(guild_dir, "MinimapIcon-dark.tga"), "rb").read()
print("guild header bytes:", ref[:18].hex())
print("guild footer bytes:", ref[18+128*128*4:].hex() if len(ref) >= 18+128*128*4 else ref[-26:].hex())
print("guild file len:", len(ref), "expected data end:", 18+128*128*4)
hdr = ref[:18]
idlen, cmaptype, imgtype = hdr[0], hdr[1], hdr[2]
cmapstart, cmaplen, cmapdepth = struct.unpack("<HHB", hdr[3:8])
xoff, yoff, w, h, bpp, desc = struct.unpack("<HHHHBB", hdr[8:18])
print(f"idlen={idlen} cmaptype={cmaptype} type={imgtype} x={xoff} y={yoff} w={w} h={h} bpp={bpp} desc={desc:#x}")
footer = ref[-26:]
print("footer tail:", footer)

def write_tga(path, im_rgba):
    """Write 32-bit uncompressed TGA matching guild files exactly: descriptor 0x08
    (8 alpha bits, bottom-left origin), BGRA rows bottom-to-top, 26-byte footer.
    im_rgba: PIL RGBA image."""
    assert im_rgba.mode == "RGBA"
    w, h = im_rgba.size
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x08)
    bgra = im_rgba.convert("RGBA").transpose(Image.FLIP_TOP_BOTTOM)  # bottom-up storage
    # swap R/B channels
    r, g, b, a = bgra.split()
    bgra = Image.merge("RGBA", (b, g, r, a))
    data = bgra.tobytes()
    with open(path, "wb") as f:
        f.write(header)
        f.write(data)
        f.write(footer)
    # verify reload round-trips
    back = Image.open(path).convert("RGBA")
    if back.size != im_rgba.size or list(back.getdata()) != list(im_rgba.getdata()):
        raise SystemExit(f"ROUNDTRIP MISMATCH {path} size={back.size}")

# --- knockout: screen alpha from RGB, unpremultiplied ---
def knockout(rgb_im):
    """rgb_im: PIL RGB small portrait. Returns RGBA with screen-alpha, black->transparent."""
    small = rgb_im.resize((72, 128), Image.LANCZOS)
    px = small.load()
    out = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    opx = out.load()
    for y in range(128):
        for x in range(72):
            r, g, b = px[x, y]
            sa = 1.0 - (1 - r/255.0) * (1 - g/255.0) * (1 - b/255.0)
            # floor: kill near-black dither (a<0.02 -> 0), rescale rest to full range
            a = 0.0 if sa <= 0.02 else min(1.0, (sa - 0.02) / 0.93)
            if a <= 0:
                continue
            denom = sa if sa > 0 else 1.0
            rr = min(255, round(r / denom)); gg = min(255, round(g / denom)); bb = min(255, round(b / denom))
            opx[28 + x, y] = (rr, gg, bb, round(a * 255))
    return out

def white_version(rgba_im):
    a = rgba_im.split()[3]
    return Image.merge("RGBA", (Image.new("L", rgba_im.size, 255),) * 3 + (a,))

# --- disc + ring compositing (matches the guild logo geometry) ---
# Guild base is a near-black disc filling the frame (midpoint edge alpha
# ~200 after AA, corners clear) with a ~3px ring at its edge, the ring
# living in the tint layer. The crown art spans the full cell height, so
# it is scaled to ART_SCALE to sit inside the ring with margin.
DISC_RGB = (5, 8, 12)  # sampled from guild Logo-dark-base
ART_SCALE = 0.78
_SS = 4  # supersampling for smooth disc/ring edges

def _disc_masks():
    """(disc_alpha, ring_alpha) 128x128 L-mode masks, drawn at _SS x."""
    S = 128 * _SS
    c = (S - 1) / 2  # 63.5 at 128 scale, disc tangent to all four edges
    r_out = 63.5 * _SS
    disc = Image.new("L", (S, S), 0)
    ImageDraw.Draw(disc).ellipse([c - r_out, c - r_out, c + r_out, c + r_out], fill=255)
    ring = Image.new("L", (S, S), 0)
    rd = ImageDraw.Draw(ring)
    r_in = 60.5 * _SS  # 3px ring at 128 scale (guild ring is ~2.5px)
    rd.ellipse([c - r_out, c - r_out, c + r_out, c + r_out], fill=255)
    rd.ellipse([c - r_in, c - r_in, c + r_in, c + r_in], fill=0)
    return (disc.resize((128, 128), Image.LANCZOS),
            ring.resize((128, 128), Image.LANCZOS))

DISC_ALPHA, RING_ALPHA = _disc_masks()

def _resize_premult(im, size):
    """Resize RGBA without dark fringes bleeding in from transparent pixels."""
    r, g, b, a = im.split()
    pm = Image.merge("RGBA", (ImageChops.multiply(r, a), ImageChops.multiply(g, a),
                              ImageChops.multiply(b, a), a))
    pm = pm.resize(size, Image.LANCZOS)
    r, g, b, a = pm.split()
    def unpre(ch):
        out = Image.new("L", ch.size)
        cp, ap, op = ch.load(), a.load(), out.load()
        for y in range(ch.size[1]):
            for x in range(ch.size[0]):
                av = ap[x, y]
                op[x, y] = min(255, cp[x, y] * 255 // av) if av else 0
        return out
    return Image.merge("RGBA", (unpre(r), unpre(g), unpre(b), a))

def composite_disc(cell, ring_rgb):
    """Black disc + scaled crown cell + ring, in guild-logo style."""
    out = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    disc = Image.new("RGBA", (128, 128), DISC_RGB + (255,))
    disc.putalpha(DISC_ALPHA)
    out.alpha_composite(disc)
    size = round(128 * ART_SCALE)
    art = _resize_premult(cell, (size, size))
    out.alpha_composite(art, ((128 - size) // 2, (128 - size) // 2))
    ring = Image.new("RGBA", (128, 128), tuple(ring_rgb) + (255,))
    ring.putalpha(RING_ALPHA)
    out.alpha_composite(ring)
    return out

def frost_ring_color(cell):
    """Ring colour sampled from the crown art: mean of strong pixels, brightened."""
    px = cell.convert("RGBA").load()
    vals = [px[x, y][:3] for y in range(128) for x in range(128) if px[x, y][3] > 160]
    if not vals:
        return (110, 180, 225)
    avg = [sum(c[i] for c in vals) / len(vals) for i in range(3)]
    return tuple(min(255, round(v * 1.3)) for v in avg)

# --- move superseded band atlases aside (preserve, do not delete) ---
superseded = os.path.join(src_dir, "band-superseded")
os.makedirs(superseded, exist_ok=True)
os.makedirs(dst_dir, exist_ok=True)
for name in ("Anim-Crown-color.tga", "Anim-Crown-light.tga", "Anim-Crown-white.tga"):
    p = os.path.join(dst_dir, name)
    if os.path.exists(p):
        shutil.move(p, os.path.join(superseded, name))
        print("moved superseded band atlas ->", os.path.join(superseded, name))

# --- preserve the part-1 atlases before overwriting (once only) ---
backup_dir = os.path.join(src_dir, "superseded-part1")
os.makedirs(backup_dir, exist_ok=True)
for name in ("Anim-Crown-full.tga", "Anim-Crown-full-white.tga"):
    src_p = os.path.join(dst_dir, name)
    bak_p = os.path.join(backup_dir, name)
    if os.path.exists(src_p) and not os.path.exists(bak_p):
        shutil.copyfile(src_p, bak_p)
        print("backed up part-1 atlas ->", bak_p)

# --- load GIF steps (expand merged frames by duration), resample to 32 ---
gif = Image.open(GIF_PATH)
steps = []
for i in range(gif.n_frames):
    gif.seek(i)
    reps = round(gif.info.get("duration", GIF_STEP_MS) / GIF_STEP_MS)
    steps.extend([gif.convert("RGB")] * reps)
print("gif:", GIF_PATH, gif.size, "expanded steps:", len(steps))
assert len(steps) == 82, len(steps)
indices = [round(i * (len(steps) - 1) / (ATLAS_FRAMES - 1)) for i in range(ATLAS_FRAMES)]
print("resampled step indices:", indices)

f0 = steps[0]
print("frame0 corners:", f0.getpixel((0,0)), f0.getpixel((359,0)), f0.getpixel((0,639)), f0.getpixel((359,639)))
# frame 0 must stay the part-1 source image (static hand-over depends on it)
part1_f0 = Image.open(os.path.join(src_dir, "frame_000.tga")).convert("RGB")
assert list(f0.getdata()) == list(part1_f0.getdata()), "GIF frame 0 differs from part-1 frame_000.tga"

# --- build cells ---
frames = ATLAS_FRAMES
raw_orig, raw_white = [], []
for i, step_i in enumerate(indices):
    cell = knockout(steps[step_i])
    raw_orig.append(cell)
    raw_white.append(white_version(cell))
    print("frame", i, "(gif step", step_i, ") done")

# Composite every frame onto the black disc with its ring (frost ring on
# the original, white ring on the white variant, tinted in code).
ring_rgb = frost_ring_color(raw_orig[0])
print("ring colour sampled from art:", ring_rgb)
cells_orig = [composite_disc(c, ring_rgb) for c in raw_orig]
cells_white = [composite_disc(c, (255, 255, 255)) for c in raw_white]
comp0 = cells_orig[0]
print("composite: corner alpha=%s disc rgb@x4=%s ring rgb@top=%s" % (
    comp0.getpixel((0, 0))[3], comp0.getpixel((4, 64)), comp0.getpixel((64, 1))))

def pack_atlas(cells, path):
    # 512x1024: 4 cols x 8 rows of 128x128 cells (guild grid math, square cells).
    # A 512x512 atlas only fits 16 square cells, so 32 frames need the taller atlas.
    atlas = Image.new("RGBA", (512, 1024), (0, 0, 0, 0))
    for k, cell in enumerate(cells):
        assert k < 32
        atlas.paste(cell, ((k % 4) * 128, (k // 4) * 128))
    write_tga(path, atlas)
    # verify every packed frame round-trips non-empty and identical
    back = Image.open(path).convert("RGBA")
    for k, cell in enumerate(cells):
        got = back.crop(((k % 4) * 128, (k // 4) * 128, (k % 4 + 1) * 128, (k // 4 + 1) * 128))
        assert list(got.getdata()) == list(cell.getdata()), f"frame {k} mismatch in {path}"
    print("wrote", path, os.path.getsize(path), "all", len(cells), "frames verified")

pack_atlas(cells_orig, os.path.join(dst_dir, "Anim-Crown-full.tga"))
pack_atlas(cells_white, os.path.join(dst_dir, "Anim-Crown-full-white.tga"))

# --- statics: frame 0 cell (identical geometry/pixels to atlas frame 0) ---
write_tga(os.path.join(dst_dir, "MinimapIcon-crown.tga"), cells_orig[0])
write_tga(os.path.join(dst_dir, "Logo-crown-white.tga"), cells_white[0])
print("wrote statics")

# --- hover textures: byte-identical copies from guild ---
for name in ("HoverGlow.tga", "HoverDisk.tga"):
    shutil.copyfile(os.path.join(guild_dir, name), os.path.join(dst_dir, name))
    h1 = hashlib.md5(open(os.path.join(guild_dir, name),'rb').read()).hexdigest()
    h2 = hashlib.md5(open(os.path.join(dst_dir, name),'rb').read()).hexdigest()
    print(name, "copied, hash match:", h1 == h2)

# --- verify static == atlas frame 0 ---
atlas = Image.open(os.path.join(dst_dir, "Anim-Crown-full.tga")).convert("RGBA")
frame0 = atlas.crop((0, 0, 128, 128))
static = Image.open(os.path.join(dst_dir, "MinimapIcon-crown.tga")).convert("RGBA")
print("static == atlas frame0:", list(frame0.getdata()) == list(static.getdata()))
awhite = Image.open(os.path.join(dst_dir, "Anim-Crown-full-white.tga")).convert("RGBA")
print("atlas sizes:", atlas.size, awhite.size)
print("white atlas extreme RGB where A>0:", awhite.crop((0,0,128,128)).getextrema())
print("default dir:", sorted(os.listdir(dst_dir)))
