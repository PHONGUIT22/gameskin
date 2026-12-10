"""
Generate authentic, 100% SEAMLESS PSX/PS1 low-resolution textures (128x128 RGB)
plus 64x64 RGBA particle & decal sprites for WINTER FOLD (The Black Bell).
Uses Python stdlib only (zlib, struct, math, shutil) for deterministic builds.
"""
import os
import math
import shutil
import struct
import zlib

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT_DIR, "assets", "textures")
GODOT_TEX_DIR = os.path.join(ROOT_DIR, "godot_project", "assets", "textures")
os.makedirs(OUT_DIR, exist_ok=True)
os.makedirs(GODOT_TEX_DIR, exist_ok=True)


def clamp(v, lo=0, hi=255):
    return max(lo, min(hi, int(v)))


def quantize_psx(r, g, b, levels=24):
    """Subtle PS1 15-bit color quantization."""
    step = 255.0 / (levels - 1)
    return (
        clamp(round(r / step) * step),
        clamp(round(g / step) * step),
        clamp(round(b / step) * step),
    )


def hash2d(x, y, seed=0):
    n = (x * 374761393 + y * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


def value_noise_periodic(fx, fy, px, py, seed=0):
    """100% seamless periodic 2D value noise wrapping at (px, py)."""
    ix = int(math.floor(fx))
    iy = int(math.floor(fy))
    tx = fx - ix
    ty = fy - iy
    tx = tx * tx * (3.0 - 2.0 * tx)
    ty = ty * ty * (3.0 - 2.0 * ty)

    ix0 = ix % px
    iy0 = iy % py
    ix1 = (ix0 + 1) % px
    iy1 = (iy0 + 1) % py

    v00 = hash2d(ix0, iy0, seed)
    v10 = hash2d(ix1, iy0, seed)
    v01 = hash2d(ix0, iy1, seed)
    v11 = hash2d(ix1, iy1, seed)
    a = v00 + (v10 - v00) * tx
    b = v01 + (v11 - v01) * tx
    return a + (b - a) * ty


def fbm_tile(x, y, size=128, seed=0, octaves=4, freq_x=6, freq_y=6):
    """Guaranteed seamless FBM across [0..size) using exact integer periods per octave."""
    total = 0.0
    amp = 0.5
    norm = 0.0
    px = max(1, int(freq_x))
    py = max(1, int(freq_y))
    for o in range(octaves):
        fx = (x / float(size)) * px
        fy = (y / float(size)) * py
        total += value_noise_periodic(fx, fy, px, py, seed + o * 31) * amp
        norm += amp
        amp *= 0.5
        px *= 2
        py *= 2
    return total / norm


def worley_tile(x, y, size=128, cells=8, seed=0):
    """Seamless 2D cellular / Worley noise returning normalized closest-feature distance [0..1]."""
    gx = (x / float(size)) * cells
    gy = (y / float(size)) * cells
    cx = int(math.floor(gx))
    cy = int(math.floor(gy))
    min_d = 9.0
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            nx = (cx + dx) % cells
            ny = (cy + dy) % cells
            px = cx + dx + 0.15 + 0.70 * hash2d(nx, ny, seed + 17)
            py = cy + dy + 0.15 + 0.70 * hash2d(nx, ny, seed + 53)
            d = math.hypot(gx - px, gy - py)
            if d < min_d:
                min_d = d
    return min(1.0, min_d / 0.95)


def write_png_rgb(filepath, width, height, pixels):
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        row_start = y * width
        for x in range(width):
            r, g, b = pixels[row_start + x]
            raw.extend((clamp(r), clamp(g), clamp(b)))

    def chunk(tag, data):
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(filepath, "wb") as f:
        f.write(png)


def write_png_rgba(filepath, width, height, pixels):
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        row_start = y * width
        for x in range(width):
            r, g, b, a = pixels[row_start + x]
            raw.extend((clamp(r), clamp(g), clamp(b), clamp(a)))

    def chunk(tag, data):
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(filepath, "wb") as f:
        f.write(png)


def make_tex(name, func, size=128, quantize=True):
    name_seed = zlib.crc32(name.encode("utf-8")) & 0xFFFF
    pixels = []
    for y in range(size):
        for x in range(size):
            r, g, b = func(x, y, size)
            grain = (hash2d(x, y, name_seed) - 0.5) * 12.0
            r, g, b = r + grain, g + grain, b + grain
            if quantize:
                r, g, b = quantize_psx(r, g, b, levels=24)
            pixels.append((clamp(r), clamp(g), clamp(b)))
    path = os.path.join(OUT_DIR, name)
    write_png_rgb(path, size, size, pixels)
    print(f"Generated {name}")


def make_rgba_tex(name, func, size=64, sync_godot=True):
    pixels = []
    for y in range(size):
        for x in range(size):
            r, g, b, a = func(x, y, size)
            pixels.append((clamp(r), clamp(g), clamp(b), clamp(a)))
    path = os.path.join(OUT_DIR, name)
    write_png_rgba(path, size, size, pixels)
    if sync_godot:
        shutil.copy2(path, os.path.join(GODOT_TEX_DIR, name))
    print(f"Generated RGBA {name}")


def main():
    # 1. Snow ground (100% seamless patchy winter snow + trodden frost)
    def snow_ground(x, y, s):
        n = fbm_tile(x, y, s, seed=1, freq_x=5, freq_y=5)
        d = fbm_tile(x, y, s, seed=2, freq_x=14, freq_y=14)
        mud = max(0.0, (0.37 - n) * 2.1)
        base_r = 166 + d * 36 - mud * 92
        base_g = 174 + d * 34 - mud * 88
        base_b = 188 + d * 32 - mud * 84
        return (base_r, base_g, base_b)

    # 2. Barn wood red (per-plank tone/hue shift, bevels, wood knots, rusty nails, seamless!)
    barn_knots = [(24, 38, 5.0), (72, 92, 6.0), (104, 24, 4.5)]
    def barn_wood_red(x, y, s):
        plank_w = 16
        px = x % plank_w
        plank_id = x // plank_w
        seam = 1.0 if px == 0 else (0.55 if px == plank_w - 1 else 0.0)
        bevel = 0.14 if px == 1 else (-0.10 if px == plank_w - 2 else 0.0)
        tone = 0.86 + 0.28 * hash2d(plank_id, 7, 13)
        warm = (hash2d(plank_id, 11, 19) - 0.5) * 14.0

        grain = fbm_tile(x, y, s, seed=10 + plank_id * 5, freq_x=28, freq_y=3)
        grunge = fbm_tile(x, y, s, seed=19, freq_x=6, freq_y=6)
        knot_dark = 0.0
        for kx, ky, kr in barn_knots:
            d_k = math.hypot((x - kx) * 1.4, (y - ky) * 0.65)
            if d_k < kr:
                knot_dark = max(knot_dark, (1.0 - d_k / kr) * 0.42)

        # Rusty nail heads near plank edges at y=14, 78
        nail = 0.0
        for ny in (14, 78):
            for nx_off in (3, plank_w - 4):
                if math.hypot(px - nx_off, y - ny) < 1.35:
                    nail = 1.0

        shade = (0.66 + 0.34 * grain - 0.42 * seam + bevel - (1.0 - grunge) * 0.24 - knot_dark) * tone
        r = (106 + warm) * shade
        g = (31 + warm * 0.3) * shade
        b = 26 * shade
        if nail > 0.0:
            r, g, b = 52, 26, 20
        return (r, g, b)

    # 3. Cabin dark weathered timber (horizontal planks, bevels, knots, nails, seamless!)
    cabin_knots = [(42, 24, 5.0), (96, 72, 5.5), (18, 104, 4.5)]
    def cabin_wood_dark(x, y, s):
        plank_h = 16
        py = y % plank_h
        plank_id = y // plank_h
        seam = 1.0 if py == 0 else (0.50 if py == plank_h - 1 else 0.0)
        bevel = 0.14 if py == 1 else (-0.10 if py == plank_h - 2 else 0.0)
        tone = 0.85 + 0.30 * hash2d(plank_id, 3, 29)
        hue = (hash2d(plank_id, 9, 37) - 0.5) * 10.0

        grain = fbm_tile(x, y, s, seed=30 + plank_id * 5, freq_x=3, freq_y=28)
        grunge = fbm_tile(x, y, s, seed=35, freq_x=5, freq_y=5)
        knot_dark = 0.0
        for kx, ky, kr in cabin_knots:
            d_k = math.hypot((x - kx) * 0.65, (y - ky) * 1.4)
            if d_k < kr:
                knot_dark = max(knot_dark, (1.0 - d_k / kr) * 0.45)

        nail = 0.0
        for nx in (18, 82):
            for ny_off in (3, plank_h - 4):
                if math.hypot(x - nx, py - ny_off) < 1.3:
                    nail = 1.0

        shade = (0.58 + 0.42 * grain - 0.44 * seam + bevel - (1.0 - grunge) * 0.22 - knot_dark) * tone
        r = (86 + hue) * shade
        g = (63 + hue * 0.6) * shade
        b = 46 * shade
        if nail > 0.0:
            r, g, b = 36, 28, 26
        return (r, g, b)

    # 4. Roof dark shingles with crusty snow (seamless)
    def roof_snow_shingles(x, y, s):
        row = y // 16
        offset = (row % 2) * 8
        seam = 1.0 if (y % 16 == 0 or ((x + offset) % 16 == 0)) else 0.0
        n = fbm_tile(x, y, s, seed=41, freq_x=7, freq_y=7)
        snow = max(0.0, min(1.0, (n - 0.43) * 3.1))
        wood_r, wood_g, wood_b = 46 * (1 - 0.45 * seam), 40 * (1 - 0.45 * seam), 36 * (1 - 0.45 * seam)
        return (
            wood_r * (1 - snow) + 178 * snow,
            wood_g * (1 - snow) + 184 * snow,
            wood_b * (1 - snow) + 194 * snow,
        )

    # 5. Coarse hay / straw (criss-cross straw strands + dry highlights, 100% seamless)
    straw_strokes = []
    for i in range(95):
        sx0 = hash2d(i, 1, 501) * 128.0
        sy0 = hash2d(i, 2, 502) * 128.0
        ang = (hash2d(i, 3, 503) - 0.5) * 1.9 + (0.25 if i % 2 == 0 else -0.25)
        slen = 12.0 + hash2d(i, 4, 504) * 18.0
        bright = (hash2d(i, 5, 505) - 0.45) * 70.0
        straw_strokes.append((sx0, sy0, math.cos(ang), math.sin(ang), slen, bright))

    def hay_straw(x, y, s):
        n1 = fbm_tile(x, y, s, seed=51, freq_x=14, freq_y=5)
        n2 = fbm_tile(x, y, s, seed=52, freq_x=5, freq_y=14)
        n = (n1 + n2) * 0.5
        r = 148 * n + 38
        g = 114 * n + 26
        b = 46 * n + 10
        # Add criss-crossing straw blade highlights/shadows (wrapping across tile edges!)
        for sx0, sy0, dx, dy, slen, br in straw_strokes:
            # Wrap relative delta to [-s/2, s/2]
            rx = ((x - sx0 + s * 0.5) % s) - s * 0.5
            ry = ((y - sy0 + s * 0.5) % s) - s * 0.5
            proj = rx * dx + ry * dy
            if 0.0 <= proj <= slen:
                perp = abs(rx * (-dy) + ry * dx)
                if perp < 0.85:
                    w = (1.0 - perp / 0.85)
                    r += br * w
                    g += br * 0.82 * w
                    b += br * 0.35 * w
        return (r, g, b)

    # 6. Sheep wool (Worley cellular curls + FBM grime, seamless!)
    def sheep_wool(x, y, s):
        cell_lo = worley_tile(x, y, s, cells=8, seed=61)
        cell_hi = worley_tile(x, y, s, cells=16, seed=63)
        curl = (1.0 - cell_lo) * 0.65 + (1.0 - cell_hi) * 0.35
        grime = fbm_tile(x, y, s, seed=62, freq_x=8, freq_y=8)
        v = 0.54 + 0.36 * curl + 0.16 * grime
        return (206 * v, 198 * v, 180 * v)

    # 7. Sheep wool with dark blood seepage (for Night 4 hollow fleece & true form cape)
    def sheep_wool_bloody(x, y, s):
        r, g, b = sheep_wool(x, y, s)
        b_noise = fbm_tile(x, y, s, seed=67, freq_x=7, freq_y=7)
        drip = fbm_tile(x, y, s, seed=68, freq_x=16, freq_y=4)
        blood = max(0.0, min(1.0, (b_noise * 0.6 + drip * 0.5 - 0.52) * 4.5))
        return (
            r * (1 - blood) + 68 * blood,
            g * (1 - blood) + 10 * blood,
            b * (1 - blood) + 12 * blood,
        )

    # 8. Sheep face / leg skin
    def sheep_skin_face(x, y, s):
        n = fbm_tile(x, y, s, seed=71, freq_x=10, freq_y=10)
        v = 0.65 + 0.35 * n
        return (92 * v, 82 * v, 78 * v)

    # 9. Normal sheep eye: pale amber iris + HORIZONTAL RECTANGULAR PUPIL
    def sheep_eye_normal(x, y, s):
        cx, cy = s / 2.0, s / 2.0
        dx = (x - cx) / (s / 2.0)
        dy = (y - cy) / (s / 2.0)
        dist = math.hypot(dx, dy)
        if abs(dx) < 0.44 and abs(dy) < 0.16:
            return (10, 10, 12)
        if dist < 0.72:
            n = fbm_tile(x, y, s, seed=81, freq_x=12, freq_y=12)
            return (185 + n * 35, 165 + n * 25, 92 + n * 20)
        return (195, 188, 175)

    # 10. Changeling sheep eye: bloodshot sclera + small round human pupil
    def sheep_eye_human(x, y, s):
        cx, cy = s / 2.0, s / 2.0
        dx = (x - cx) / (s / 2.0)
        dy = (y - cy) / (s / 2.0)
        dist = math.hypot(dx, dy)
        if dist > 0.86:
            return (16, 10, 12)
        if dist < 0.16:
            return (4, 2, 4)
        if dist < 0.36:
            n = fbm_tile(x, y, s, seed=85, freq_x=14, freq_y=14)
            return (92 + n * 25, 104 + n * 20, 106 + n * 20)
        vein = max(0.0, (fbm_tile(x, y, s, seed=86, freq_x=16, freq_y=16) - 0.54) * 3.6)
        edge_dark = max(0.0, (dist - 0.55) * 1.4)
        return (
            195 - edge_dark * 85,
            175 - vein * 135 - edge_dark * 95,
            165 - vein * 140 - edge_dark * 95,
        )

    # 10b. True Changeling horror eye
    def changeling_eye_scary(x, y, s):
        cx, cy = s / 2.0, s / 2.0
        dx = (x - cx) / (s / 2.0)
        dy = (y - cy) / (s / 2.0)
        dist = math.hypot(dx, dy)
        if dist > 0.82 or abs(dy) > 0.62:
            return (10, 6, 8)
        if dist < 0.13:
            return (2, 0, 2)
        if dist < 0.28:
            n = fbm_tile(x, y, s, seed=185, freq_x=14, freq_y=14)
            return (175 + n * 40, 130 + n * 20, 48)
        vein = max(0.0, (fbm_tile(x, y, s, seed=186, freq_x=16, freq_y=16) - 0.46) * 4.0)
        edge = max(0.0, (dist - 0.42) * 1.9)
        return (
            188 - edge * 90 + vein * 20,
            162 - vein * 135 - edge * 105,
            128 - vein * 120 - edge * 100,
        )

    def fang_bone(x, y, s):
        n = fbm_tile(x, y, s, seed=191, freq_x=10, freq_y=10)
        blood = max(0.0, (0.35 - y / float(s)) * 2.4)
        r = (212 + n * 22) * (1 - blood) + 82 * blood
        g = (196 + n * 20) * (1 - blood) + 12 * blood
        b = (158 + n * 18) * (1 - blood) + 14 * blood
        return (r, g, b)

    # 11. Cast iron (seamless)
    def cast_iron(x, y, s):
        n = fbm_tile(x, y, s, seed=91, freq_x=10, freq_y=10)
        rust = max(0.0, (fbm_tile(x, y, s, seed=92, freq_x=7, freq_y=7) - 0.62) * 2.8)
        base = 34 + n * 26
        return (base + rust * 55, base + rust * 18, base + 4)

    # 12. Frozen water trough ice (seamless)
    def frozen_water(x, y, s):
        n = fbm_tile(x, y, s, seed=101, freq_x=8, freq_y=8)
        crack = 1.0 if abs(fbm_tile(x, y, s, seed=102, freq_x=6, freq_y=6) - 0.5) < 0.018 else 0.0
        return (120 + n * 48 + crack * 65, 146 + n * 48 + crack * 55, 168 + n * 45 + crack * 45)

    # 13. Pine bark (seamless vertical ridges)
    def pine_bark(x, y, s):
        n = fbm_tile(x, y, s, seed=111, freq_x=22, freq_y=4)
        return (56 * n + 18, 42 * n + 14, 34 * n + 12)

    # 14. Pine needles with frost (seamless)
    def pine_needles(x, y, s):
        n = fbm_tile(x, y, s, seed=121, freq_x=14, freq_y=14)
        frost = max(0.0, (fbm_tile(x, y, s, seed=122, freq_x=8, freq_y=8) - 0.6) * 2.5)
        r = (20 + n * 22) * (1 - frost) + 170 * frost
        g = (44 + n * 34) * (1 - frost) + 180 * frost
        b = (32 + n * 22) * (1 - frost) + 190 * frost
        return (r, g, b)

    # 15. Rifle walnut wood (seamless wood grain)
    def rifle_wood(x, y, s):
        n = fbm_tile(x, y, s, seed=131, freq_x=4, freq_y=20)
        return (88 * n + 26, 48 * n + 14, 28 * n + 8)

    # 16. Yellowed journal paper
    def paper_journal(x, y, s):
        n = fbm_tile(x, y, s, seed=141, freq_x=5, freq_y=5)
        line = 1.0 if (y % 12 in (4, 5) and 14 < x < s - 14 and hash2d(x // 4, y // 12, 142) > 0.25) else 0.0
        r = 188 + n * 28 - line * 110
        g = 172 + n * 24 - line * 105
        b = 132 + n * 20 - line * 85
        return (r, g, b)

    # 17. True Changeling charred bone/flesh (seamless)
    def changeling_bone(x, y, s):
        n = fbm_tile(x, y, s, seed=151, freq_x=12, freq_y=12)
        return (26 + n * 32, 22 + n * 26, 24 + n * 26)

    # 18. Glowing stove embers (seamless)
    def ember_glow(x, y, s):
        n = fbm_tile(x, y, s, seed=161, freq_x=10, freq_y=10)
        hot = max(0.0, (n - 0.32) * 1.7)
        return (40 + hot * 215, 14 + hot * 115, 8 + hot * 24)

    make_tex("snow_ground.png", snow_ground)
    make_tex("barn_wood_red.png", barn_wood_red)
    make_tex("cabin_wood_dark.png", cabin_wood_dark)
    make_tex("roof_snow_shingles.png", roof_snow_shingles)
    make_tex("hay_straw.png", hay_straw)
    make_tex("sheep_wool.png", sheep_wool)
    make_tex("sheep_wool_bloody.png", sheep_wool_bloody)
    make_tex("sheep_skin_face.png", sheep_skin_face)
    make_tex("sheep_eye_normal.png", sheep_eye_normal, quantize=False)
    make_tex("sheep_eye_human.png", sheep_eye_human, quantize=False)
    make_tex("changeling_eye_scary.png", changeling_eye_scary, quantize=False)
    make_tex("fang_bone.png", fang_bone)
    make_tex("cast_iron.png", cast_iron)
    make_tex("frozen_water.png", frozen_water)
    make_tex("pine_bark.png", pine_bark)
    make_tex("pine_needles.png", pine_needles)
    make_tex("rifle_wood.png", rifle_wood)
    make_tex("paper_journal.png", paper_journal)
    make_tex("changeling_bone.png", changeling_bone)
    make_tex("ember_glow.png", ember_glow)

    # -----------------------------------------------------------------------
    # 3 New 64x64 RGBA Particle & Decal Sprites (also synced to Godot!)
    # -----------------------------------------------------------------------
    # A. Soft billowing frost breath cloud (replaces white square particles!)
    def breath_puff(x, y, s):
        dx = (x - s * 0.5) / (s * 0.45)
        dy = (y - s * 0.5) / (s * 0.45)
        dist = math.hypot(dx, dy)
        wisp = fbm_tile(x, y, s, seed=211, freq_x=4, freq_y=4)
        alpha = max(0.0, min(1.0, (1.0 - dist + (wisp - 0.5) * 0.55) * 1.45))
        alpha = alpha * alpha * 145.0
        return (222, 232, 244, alpha)

    # B. Organic winter snowflake / frost particle sprite
    def snow_flake(x, y, s):
        dx = (x - s * 0.5) / (s * 0.42)
        dy = (y - s * 0.5) / (s * 0.42)
        dist = math.hypot(dx, dy)
        # Soft core + subtle cross crystalline arms
        arm = max(0.0, 1.0 - min(abs(dx), abs(dy)) * 5.0) * max(0.0, 1.0 - dist) * 0.45
        core = max(0.0, 1.0 - dist * 1.25)
        alpha = min(1.0, core * core + arm) * 210.0
        return (230, 238, 248, alpha)

    # C. Bare human footprint decal (heel, arch, ball, 5 toes on transparent background)
    def footprint_bare(x, y, s):
        # Normalized coords: x in [-1, 1], y in [-1, 1] (top y=0 is toes!)
        nx = (x / float(s) - 0.5) * 2.0
        ny = (y / float(s) - 0.5) * 2.0
        # Heel at bottom (+0.48)
        d_heel = math.hypot((nx) / 0.30, (ny - 0.46) / 0.34)
        # Midfoot / outer arch
        d_mid = math.hypot((nx - 0.05) / 0.24, (ny - 0.08) / 0.36)
        # Ball of foot
        d_ball = math.hypot((nx) / 0.38, (ny + 0.22) / 0.28)
        foot_shape = min(d_heel, d_mid, d_ball)
        # 5 Bare Toes at top (big toe on left nx=-0.22 -> pinky on right nx=+0.28)
        toes = [
            (-0.20, -0.64, 0.13, 0.17),
            (-0.04, -0.66, 0.095, 0.14),
            (0.09, -0.63, 0.085, 0.13),
            (0.20, -0.57, 0.075, 0.11),
            (0.29, -0.49, 0.065, 0.095),
        ]
        for tx, ty, rx, ry in toes:
            dt = math.hypot((nx - tx) / rx, (ny - ty) / ry)
            foot_shape = min(foot_shape, dt)

        edge_noise = (fbm_tile(x, y, s, seed=241, freq_x=6, freq_y=6) - 0.5) * 0.25
        val = max(0.0, min(1.0, (1.05 - foot_shape + edge_noise) * 2.2))
        alpha = val * 215.0
        # Deep cold mud/shadow impression inside snow
        shade = 22 + (1.0 - val) * 18
        return (shade, shade + 4, shade + 10, alpha)

    make_rgba_tex("breath_puff.png", breath_puff, size=64, sync_godot=True)
    make_rgba_tex("snow_flake.png", snow_flake, size=64, sync_godot=True)
    make_rgba_tex("footprint_bare.png", footprint_bare, size=64, sync_godot=False)
    print("All 23 PSX textures & RGBA sprites generated successfully!")


if __name__ == "__main__":
    main()
