"""The rest of Super Monkey Ball that Monkey Ball draws and plays, from your own disc, into a private folder:

  * the ball, as the game draws it (draw_ball_hemispheres: its clear and coloured halves, inside and out,
    and the coloured ring where they meet; sizes, colours and see-through from init/common.gma), as
    pictures of every way it can turn toward you, and its shine (the spheremap in common.tpl) on its own;
  * the banana and the banana bunch (OBJ_BANANA_01/02 from common.gma, textured from common.tpl), at
    the game's size (item_coin_draw: radius / bound sphere x 1.5), turning as they spin;
  * the sounds Monkey Ball plays (READY, GO, FALL OUT, TIME OVER, the ball's knocks, the bananas, AiAi's
    voice), decoded from the MusyX banks in snd/mkb (allse).

    python -m smb.assets <SMB folder> <plugin folder>

Writes <plugin folder>/smb_assets/ (pictures and sounds) and <plugin folder>/plugin/smb_assets.lua (how the
pictures are laid out, nothing of the game's). Keep smb_assets/ to yourself: it is all Sega's.
"""
import math
import os
import struct
import sys

import numpy as np
from math import gcd
from PIL import Image

from . import gx, musyx

# ---- the ball -----------------------------------------------------------------------------------------
# The pictures: the ball's coloured half points along an axis; how it looks depends on that axis as seen
# from the camera, theta (0: the coloured half toward you) and phi (its direction on screen). Flipping a
# picture across or up and down covers phi in the other quadrants, so phi runs 0 to 90 degrees.
THETA_STEP, PHI_STEP = 15, 15
THETAS = list(range(0, 181, THETA_STEP))   # 13
PHIS = list(range(0, 91, PHI_STEP))        # 7
CELL, PER_ROW = 170, 3                     # 3 x 3 pictures of 170 pixels in each 512 sheet (ReSkate's limit)
PER_SHEET = PER_ROW * PER_ROW
SS = 3                                      # samples a pixel, each way
FAR = 0.3                                  # the far half shows through AiAi in the game; over him here, so fainter


def model_colour(models, name):
    s = models[name].shapes[0]
    return np.array(s.material[:3], np.float32) / 255, s.alpha / 255


def model_radius(models, name):
    import itertools
    m = models[name]
    return max(math.sqrt(sum(c * c for c in v["pos"])) for s in m.shapes for g in s.groups for v in g[1])


def ball_picture(axis, look):
    """One picture of the ball, its coloured half along `axis` (view space: x right, y up, z toward you)."""
    clear, clear_a, red, red_a, edge, edge_a, r_out, r_in = look
    n = CELL * SS
    # Pixel centres, the ball's outside radius filling the picture.
    u = (np.arange(n) + 0.5) / n * 2 - 1
    X, Y = np.meshgrid(u * r_out, -u * r_out)
    rgb = np.zeros((n, n, 3), np.float32)
    alpha = np.zeros((n, n), np.float32)

    def over(colour, a, mask, shade=None):
        nonlocal rgb, alpha
        aa = np.where(mask, a, 0.0)
        c = colour[None, None, :] * (shade[..., None] if shade is not None else 1.0)
        rgb = c * aa[..., None] + rgb * (1 - aa[..., None])
        alpha = aa + alpha * (1 - aa)

    rr = X * X + Y * Y
    # Far side first (the inside shell's far half: the game draws the inside before the outside).
    inside = rr < r_in * r_in
    zf = -np.sqrt(np.clip(r_in * r_in - rr, 0, None))
    side_f = X * axis[0] + Y * axis[1] + zf * axis[2]
    shade_f = 0.55 + 0.45 * np.clip(-zf / r_in, 0, 1)
    over(clear, clear_a * FAR, inside & (side_f < 0), shade_f)
    over(red, red_a * FAR, inside & (side_f >= 0), shade_f)
    # The ring where the halves meet: a flat band from the inside radius to the outside, through the
    # centre square to the axis. Where the view ray crosses that plane inside the band.
    az = axis[2]
    if abs(az) > 1e-4:
        zc = -(X * axis[0] + Y * axis[1]) / az
        d2 = rr + zc * zc
        band = (d2 >= r_in * r_in * 0.995) & (d2 <= r_out * r_out)
        # ray from the viewer: crosses z = zc; the near part is drawn later over it, the far part fainter
        ring_a = edge_a * np.where(zc < 0, FAR, 1.0)
        edge_on = np.clip(1 - abs(az), 0.25, 1)
        over(edge, ring_a, band, np.full_like(X, 0.8 + 0.2 * edge_on))
    else:
        # Edge on: the band is a line across, its thickness the shell's.
        dist = np.abs(X * axis[0] + Y * axis[1])
        over(edge, edge_a, (dist < (r_out - r_in) * 0.5 + r_out / CELL) & (rr <= r_out * r_out), None)
    # Near side: the outside shell.
    outside = rr < r_out * r_out
    zn = np.sqrt(np.clip(r_out * r_out - rr, 0, None))
    side_n = X * axis[0] + Y * axis[1] + zn * axis[2]
    shade_n = 0.62 + 0.38 * (zn / r_out)
    # The rim catches more colour (the shell seen edge on is thicker)
    rim = 1 + 1.2 * (1 - zn / r_out) ** 4
    over(clear, np.clip(clear_a * rim, 0, 1), outside & (side_n < 0), shade_n)
    over(red, np.clip(red_a * rim, 0, 1), outside & (side_n >= 0), shade_n)
    out = np.dstack([rgb * 255, alpha * 255]).reshape(CELL, SS, CELL, SS, 4).mean(axis=(1, 3))
    # Premultiplied while averaging; back to straight colour.
    a = out[..., 3:4]
    out[..., :3] = np.where(a > 0, out[..., :3] * 255 / np.maximum(a, 1e-3), 0) / 255 * 255
    return out


def ball_pictures(models, out):
    clear, clear_a = model_colour(models, "CLEAR_HEMI_OUTSIDE")
    red, red_a = model_colour(models, "GRE_HEMI_OUTSIDE")  # one player's ball is green (colorId 3)
    edge, edge_a = model_colour(models, "SPHERE_EDGE_05_GRE")
    r_out = model_radius(models, "CLEAR_HEMI_OUTSIDE")
    r_in = model_radius(models, "CLEAR_HEMI_INSIDE")
    look = (clear, clear_a, red, red_a, edge, edge_a, r_out, r_in)
    frames = []
    for t in THETAS:
        for p in PHIS:
            th, ph = math.radians(t), math.radians(p)
            axis = (math.sin(th) * math.cos(ph), math.sin(th) * math.sin(ph), math.cos(th))
            frames.append(ball_picture(axis, look))
    sheets = write_sheets(frames, out, "ball")
    return sheets, r_out


def write_sheets(frames, out, stem):
    count = (len(frames) + PER_SHEET - 1) // PER_SHEET
    for s in range(count):
        sheet = np.zeros((512, 512, 4), np.float32)
        for k, f in enumerate(frames[s * PER_SHEET:(s + 1) * PER_SHEET]):
            r, c = divmod(k, PER_ROW)
            sheet[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = f
        Image.fromarray(sheet.clip(0, 255).astype(np.uint8), "RGBA").save(os.path.join(out, f"{stem}_{s}.png"), optimize=True)
    return count


def shine_picture(tpl, out, size=256):
    """The ball's shine: the game adds a spheremap (common.tpl 26, a soft white spot) by each point's
    normal as seen from the camera, so it stays put on screen while the ball turns. As white over it."""
    env = tpl[26].astype(np.float32)[..., 0] / 255
    eh, ew = env.shape
    n = size * SS
    u = (np.arange(n) + 0.5) / n * 2 - 1
    X, Y = np.meshgrid(u, -u)
    rr = X * X + Y * Y
    inside = rr < 1
    # spheremap lookup: the normal's x, y (the shell's front) into the picture
    # (the game's light comes from above and to the left of the camera: the spot sits up and left)
    tx = (((X + 0.42) * 0.5 + 0.5) * (ew - 1)).astype(int).clip(0, ew - 1)
    ty = ((-(Y - 0.42) * 0.5 + 0.5) * (eh - 1)).astype(int).clip(0, eh - 1)
    a = np.where(inside, env[ty, tx], 0) * 0.7
    # and the light from above the game's stages give it: a soft brightening of the top
    top = np.where(inside, np.clip(Y, 0, 1) ** 2 * 0.18 * np.sqrt(np.clip(1 - rr, 0, 1)), 0)
    a = np.clip(a + top, 0, 1)
    img = np.dstack([np.full_like(a, 255), np.full_like(a, 255), np.full_like(a, 255), a * 255])
    img = img.reshape(size, SS, size, SS, 4).mean(axis=(1, 3))
    Image.fromarray(img.clip(0, 255).astype(np.uint8), "RGBA").save(os.path.join(out, "shine.png"), optimize=True)


# ---- bananas ------------------------------------------------------------------------------------------
SPIN_FRAMES = 32
BANANA_CELL, BANANA_ROW = 256, 2   # 2 x 2 pictures of 256 pixels a sheet (ReSkate's 512 a side): eight sheets a banana
BANANA_SHEET = BANANA_ROW * BANANA_ROW


def bound_radius(d, model):
    # The model header's bound sphere radius (GCMF +0x14), as item_coin_draw divides by.
    n, base = struct.unpack_from(">II", d, 0)
    mo, _ = struct.unpack_from(">II", d, 8 + model.index * 8)
    return struct.unpack_from(">f", d, base + mo + 0x14)[0]


def raster(tris, tex_of, size, extent, light):
    """Triangles (each: 3 positions in view space, 3 normals, 3 uvs, a texture index, a colour) into
    an RGBA picture, `extent` units from the centre to each edge, nearest wins."""
    n = size * SS
    rgb = np.zeros((n, n, 3), np.float32)
    alpha = np.zeros((n, n), np.float32)
    zbuf = np.full((n, n), -1e9, np.float32)
    scale = n / (2 * extent)
    for P, N, UV, ti, colour in tris:
        xs = P[:, 0] * scale + n / 2
        ys = n / 2 - P[:, 1] * scale
        x0, x1 = int(max(0, math.floor(xs.min()))), int(min(n - 1, math.ceil(xs.max())))
        y0, y1 = int(max(0, math.floor(ys.min()))), int(min(n - 1, math.ceil(ys.max())))
        if x0 > x1 or y0 > y1:
            continue
        den = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(den) < 1e-12:
            continue
        gx_, gy_ = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        w0 = ((ys[1] - ys[2]) * (gx_ - xs[2]) + (xs[2] - xs[1]) * (gy_ - ys[2])) / den
        w1 = ((ys[2] - ys[0]) * (gx_ - xs[2]) + (xs[0] - xs[2]) * (gy_ - ys[2])) / den
        w2 = 1 - w0 - w1
        inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
        if not inside.any():
            continue
        z = w0 * P[0, 2] + w1 * P[1, 2] + w2 * P[2, 2]
        zb = zbuf[y0:y1 + 1, x0:x1 + 1]
        closer = inside & (z > zb)
        if not closer.any():
            continue
        tex = tex_of(ti)
        if tex is not None:
            th, tw = tex.shape[:2]
            uv = w0[..., None] * UV[0] + w1[..., None] * UV[1] + w2[..., None] * UV[2]
            tx = (np.mod(uv[..., 0], 1) * tw).astype(int).clip(0, tw - 1)
            ty = (np.mod(uv[..., 1], 1) * th).astype(int).clip(0, th - 1)
            col = tex[ty, tx].astype(np.float32)
        else:
            col = np.full(gx_.shape + (4,), 255, np.float32)
        keep = closer & (col[..., 3] > 127)
        nrm = w0[..., None] * N[0] + w1[..., None] * N[1] + w2[..., None] * N[2]
        nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True) + 1e-9
        # two-sided: a normal facing away is turned to the viewer
        nrm = np.where(nrm[..., 2:3] < 0, -nrm, nrm)
        shade = 0.5 + 0.62 * np.clip(nrm @ light, 0, 1)
        c = col[..., :3] * (colour[None, None, :] / 255) * shade[..., None]
        region = rgb[y0:y1 + 1, x0:x1 + 1]
        region[keep] = c[keep]
        alpha[y0:y1 + 1, x0:x1 + 1][keep] = 255
        zb[keep] = z[keep]
    img = np.dstack([rgb * alpha[..., None] / 255, alpha]).reshape(size, SS, size, SS, 4).mean(axis=(1, 3))
    a = img[..., 3:4]
    img[..., :3] = np.where(a > 0, img[..., :3] * 255 / np.maximum(a, 1e-3), 0)
    return img.clip(0, 255)


def model_triangles(model):
    out = []
    for s in model.shapes:
        ti = model.tex[s.tevs[0]][1] if s.tevs and s.tevs[0] < len(model.tex) else None
        colour = np.array(s.material[:3], np.float32)
        for _, verts, tris in s.groups:
            for a, b, c in tris:
                vs = (verts[a], verts[b], verts[c])
                P = np.array([v["pos"] for v in vs], np.float32)
                N = np.array([v["nrm"] for v in vs], np.float32)
                UV = np.array([v["uv"][0] if v["uv"] else (0, 0) for v in vs], np.float32)
                out.append((P, N, UV, ti, colour))
    return out


def banana_pictures(d, models, tpl, out):
    light = np.array([-0.35, 0.6, 0.72], np.float32)
    light /= np.linalg.norm(light)
    sizes = {}
    for stem, name, radius in (("banana", "OBJ_BANANA_01_LOD0", 0.5), ("bunch", "OBJ_BANANA_02_LOD0", 0.75)):
        m = models[name]
        scale = radius / bound_radius(d, m) * 1.5
        base = model_triangles(m)
        reach = max(float(np.linalg.norm(t[0], axis=1).max()) for t in base) * scale * 1.04
        frames = []
        for k in range(SPIN_FRAMES):
            a = 2 * math.pi * k / SPIN_FRAMES
            c, s = math.cos(a), math.sin(a)
            Ry = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]], np.float32)  # mathutil_mtxA_rotate_y
            tris = [(t[0] @ Ry.T * scale, t[1] @ Ry.T, t[2], t[3], t[4]) for t in base]
            frames.append(raster(tris, lambda i: tpl[i] if i is not None and i < len(tpl) else None, BANANA_CELL, reach, light))
        for sheet_i in range(SPIN_FRAMES // BANANA_SHEET):
            sheet = np.zeros((512, 512, 4), np.float32)
            for k, f in enumerate(frames[sheet_i * BANANA_SHEET:(sheet_i + 1) * BANANA_SHEET]):
                r, cc = divmod(k, BANANA_ROW)
                sheet[r * BANANA_CELL:(r + 1) * BANANA_CELL, cc * BANANA_CELL:(cc + 1) * BANANA_CELL] = f
            Image.fromarray(sheet.astype(np.uint8), "RGBA").save(os.path.join(out, f"{stem}_{sheet_i}.png"), optimize=True)
        if stem == "banana":
            Image.fromarray(frames[3].astype(np.uint8), "RGBA").save(os.path.join(out, "banana_icon.png"), optimize=True)
        sizes[stem] = reach * 2
    return sizes


# ---- impacts ------------------------------------------------------------------------------------------
STAR_CELL, STAR_ROW, STAR_TILTS, STAR_SPINS = 64, 8, 4, 16  # 4 turns in the picture's plane x 16 about its up


def effect_pictures(d, models, tpl, out):
    """What a hard knock throws out (ball.c func_8003C550): the crash stars (CRASH_STAR, drawn at 0.015
    of its size, spinning about its up and turned at random in its plane), as pictures, and the flash
    where the ball hit (circle_white2's glow)."""
    m = models["CRASH_STAR"]
    base = model_triangles(m)
    scale = 0.015
    reach = max(float(np.linalg.norm(t[0], axis=1).max()) for t in base) * scale * 1.05
    light = np.array([-0.3, 0.55, 0.78], np.float32)
    light /= np.linalg.norm(light)
    sheet = np.zeros((512, 512, 4), np.float32)
    for tilt in range(STAR_TILTS):
        z = math.radians(72 / STAR_TILTS * tilt)  # five points: a fifth of a turn covers every tilt
        Rz = np.array([[math.cos(z), -math.sin(z), 0], [math.sin(z), math.cos(z), 0], [0, 0, 1]], np.float32)
        for k in range(STAR_SPINS):
            a = 2 * math.pi * k / STAR_SPINS
            Ry = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]], np.float32)
            R = Ry @ Rz
            tris = [(t[0] @ R.T * scale, t[1] @ R.T, t[2], t[3], t[4]) for t in base]
            f = raster(tris, lambda i: tpl[i] if i is not None and i < len(tpl) else None, STAR_CELL, reach, light)
            index = tilt * STAR_SPINS + k
            r, c = divmod(index, STAR_ROW)
            sheet[r * STAR_CELL:(r + 1) * STAR_CELL, c * STAR_CELL:(c + 1) * STAR_CELL] = f
    Image.fromarray(sheet.astype(np.uint8), "RGBA").save(os.path.join(out, "stars.png"), optimize=True)
    # The flash: its glow picture as white, see-through by its brightness.
    ti = models["circle_white2"].tex[0][1]
    g = tpl[ti].astype(np.float32)
    lum = g[..., :3].mean(-1) * (g[..., 3] / 255)
    glow = np.dstack([np.full_like(lum, 255)] * 3 + [lum])
    Image.fromarray(glow.clip(0, 255).astype(np.uint8), "RGBA").resize((128, 128), Image.LANCZOS).save(os.path.join(out, "flash.png"))
    return reach * 2


# ---- the goal -----------------------------------------------------------------------------------------
GOAL_SPINS, GOAL_CELL = 16, 256  # turned in 16 steps, 2 x 2 to a 512 sheet: four sheets


def goal_pictures(src, out):
    """The goal (stage/stage.gma: GOAL_01_3_2, its tape GOAL_TAPE_2 and its party ball SCENT_BAG_WHOLE_2),
    seen from a little above, turned in 16 steps, so the plugin shows the side of it you're looking at."""
    d = find(src, "stage/stage.gma")
    tpl = gx.read_tpl(find(src, "stage/stage.tpl"))
    models = gx.read_gma(d)
    tris = []
    for name in ("GOAL_01_3_2", "GOAL_TAPE_2", "SCENT_BAG_WHOLE_2"):
        m = models[name]
        # (the see-through glass in the top of the ring is left out: these pictures are solid)
        solid = [sh for sh in m.shapes if not sh.translucent]
        kept, m.shapes = m.shapes, solid
        tris += model_triangles(m)
        m.shapes = kept
    # its middle: the gate stands at x 6.5 in the stage's file, on the ground at y 0, its opening along z
    centre = np.array([6.5, 2.8, -0.2], np.float32)
    base = [(t[0] - centre, t[1], t[2], t[3], t[4]) for t in tris]
    reach = max(float(np.linalg.norm(t[0], axis=1).max()) for t in base) * 1.02
    light = np.array([-0.35, 0.6, 0.72], np.float32)
    light /= np.linalg.norm(light)
    tilt = math.radians(-14)  # seen from a little above, as the game's camera sees it
    Rx = np.array([[1, 0, 0], [0, math.cos(tilt), -math.sin(tilt)], [0, math.sin(tilt), math.cos(tilt)]], np.float32)
    frames = []
    for k in range(GOAL_SPINS):
        a = 2 * math.pi * k / GOAL_SPINS
        Ry = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]], np.float32)
        R = Rx @ Ry
        frames.append(raster([(t[0] @ R.T, t[1] @ R.T, t[2], t[3], t[4]) for t in base],
                             lambda i: tpl[i] if i is not None and i < len(tpl) else None, GOAL_CELL, reach, light))
    per = (512 // GOAL_CELL) ** 2
    for sheet_i in range(GOAL_SPINS // per):
        sheet = np.zeros((512, 512, 4), np.float32)
        for k, f in enumerate(frames[sheet_i * per:(sheet_i + 1) * per]):
            r, c = divmod(k, 512 // GOAL_CELL)
            sheet[r * GOAL_CELL:(r + 1) * GOAL_CELL, c * GOAL_CELL:(c + 1) * GOAL_CELL] = f
        Image.fromarray(sheet.astype(np.uint8), "RGBA").save(os.path.join(out, f"goal_{sheet_i}.png"), optimize=True)
    return (f"goal = {{spins = {GOAL_SPINS}, cell = {GOAL_CELL}, per_row = {512 // GOAL_CELL}, per_sheet = {per}, size = {reach * 2:.4f}, "
            f"height = {float(centre[1]):.3f}, opening = 1.0}},")


# ---- the HUD ----------------------------------------------------------------------------------------
# The game's HUD pictures (bmp/bmp_com.tpl and bmp_nml.tpl, by bmp_list_com.c and bmp_list_nml.c), and
# its fonts (sprite.c fontInfo: the picture, each glyph's size, the characters, the grid, where the
# grid starts and steps), laid out as the plugin draws them.
FONTS = {  # name: (group, picture, glyph w, h, first char, last char, columns, u start, v start, u step, v step, advance)
    "big": ("com", 80, 72, 64, 48, 96, 7, 0.001953125, 0.0022321429, 0.140625, 0.1428571492, 72),       # FONT_ASC_72x64
    "text": ("nml", 9, 20, 20, 32, 91, 12, 0.00390625, 0.00390625, 0.078125, 0.078125, 20),             # FONT_ASC_20x20
    "num22": ("nml", 5, 22, 22, 39, 63, 5, 0.0078125, 0.0078125, 0.171875, 0.171875, 22),              # FONT_NUM_22x22
    "num24": ("nml", 12, 26, 38, 48, 57, 5, 0.0073529412, 0.0125, 0.1911764741, 0.475, 26),            # FONT_NUM_24x37
    "num12": ("nml", 13, 16, 22, 48, 59, 6, 0.0104166666, 0.0208333333, 0.166666666, 0.4583333333, 16), # FONT_NUM_12x19
}
PICTURES = {  # name: (group, picture)
    "bomb": ("nml", 0), "bomb_crack": ("nml", 16), "goal": ("nml", 4), "banana": ("com", 12), "mph": ("com", 88),
    "head_aiai": ("com", 15), "head_meemee": ("com", 32), "head_baby": ("com", 51), "head_gongon": ("com", 3),
}


def hud_pictures(src, out):
    groups = {g: gx.read_tpl(find(src, f"bmp/bmp_{g}.tpl")) for g in ("com", "nml")}
    # The big font is a sheet of its own; the rest are packed into one picture (ReSkate draws at most 32
    # different pictures, each at most 512 a side).
    big = groups["com"][80]
    Image.fromarray(big, "RGBA").save(os.path.join(out, "hud_big.png"), optimize=True)
    def half(img):  # the heads and the banana are drawn small: half size is plenty
        return np.array(Image.fromarray(img, "RGBA").resize((img.shape[1] // 2, img.shape[0] // 2), Image.LANCZOS))
    pieces = [(k, half(groups[g][i]) if k.startswith("head_") or k == "banana" else groups[g][i]) for k, (g, i) in PICTURES.items()]
    pieces += [(f"font_{k}", groups[f[0]][f[1]]) for k, f in FONTS.items() if k != "big"]
    pieces.sort(key=lambda kv: -kv[1].shape[0])
    sheet = np.zeros((512, 512, 4), np.uint8)
    at = {}
    x = y = row = 0
    for name, img in pieces:
        h, w = img.shape[:2]
        if x + w > 512:
            x, y, row = 0, y + row + 2, 0
        if y + h > 512:
            raise ValueError(f"the HUD doesn't fit in one picture ({name})")
        sheet[y:y + h, x:x + w] = img
        at[name] = (x, y, w, h)
        x += w + 2
        row = max(row, h)
    Image.fromarray(sheet, "RGBA").save(os.path.join(out, "hud.png"), optimize=True)
    lua = ["hud = {"]
    lua.append("        pictures = {" + ", ".join(f"{k} = {{{x}, {y}, {w}, {h}}}" for k, (x, y, w, h) in at.items() if not k.startswith("font_")) + "},")
    fonts = []
    for k, (g, i, w, h, first, last, cols, u0, v0, du, dv, adv) in FONTS.items():
        img = groups[g][i]
        th, tw = img.shape[:2]
        # (a font whose picture is shorter than its UVs say, as asc_ball20x20's: the game's UVs are
        # of the height they say)
        if dv * th < h - 0.5:
            th = h / dv
        if du * tw < w - 0.5:
            tw = w / du
        if k == "big":
            ox, oy, file, sw, sh = 0, 0, "hud_big", big.shape[1], big.shape[0]
        else:
            ox, oy, _, _ = at[f"font_{k}"]
            file, sw, sh = "hud", 512, 512
        fonts.append(f"{k} = {{file = \"{file}\", x = {ox + u0 * tw:.2f}, y = {oy + v0 * th:.2f}, step_x = {du * tw:.3f}, step_y = {dv * th:.3f}, "
                     f"w = {w}, h = {h}, first = {first}, last = {last}, columns = {cols}, advance = {adv}, sheet_w = {sw}, sheet_h = {sh}}}")
    lua.append("        fonts = {" + ", ".join(fonts) + "},")
    lua.append("    },")
    return "\n    ".join(lua)


# ---- sounds -------------------------------------------------------------------------------------------
# name -> sfx id in allse (sound.c lbl_8011057C, by the request the game makes: see main.lua for when)
SOUNDS = {
    "ready": 170, "go": 158, "fallout": 108, "fall_nar": 105, "timeover": 255, "goal": 160, "hurry": 163,
    # the ball hitting things, softest to hardest (BALL_FLAG_31 .. 28: requests 0x12, 0x13, 0x14, 0x2F)
    "hit1": 184, "hit2": 178, "hit3": 185, "hit4": 176, "land": 175,
    # bananas: one (request 3), a bunch (0x39)
    "banana": 206, "bunch": 207,
    # AiAi: about to fall (requests 0x3A 0x3B 0x3F 0x53-0x56), knocked (0x17 0x18 0x1A), falling (0x1D)
    "ochisou1": 59, "ochisou2": 60, "ochisou3": 61, "ochisou5": 62, "ochisou7": 63, "ochisou8": 64, "ochisou9": 65,
    "coli5": 76, "coli3": 74, "coli7": 78, "fall": 54, "start": 66, "goal_voice": 57,
    "goal_voice1": 55, "goal_voice2": 56, "gameover": 109, "perfect": 166,
    # the clock's tick each second (request 6: submode_game_play_main_func)
    "tick": 164,
}
# The narrator counting the last ten seconds down (requests 0x23..0x2C: countdownSounds), 0 to 9,
# as one sheet (count.wav), each in a slot of COUNT_SLOT seconds: one of a plugin's 32 sounds.
COUNT = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
COUNT_SLOT = 1.0


def count_sheet(snd, out):
    proj = open(os.path.join(snd, "allse.proj"), "rb").read()
    pool = open(os.path.join(snd, "allse.pool"), "rb").read()
    sd = musyx.sdir(open(os.path.join(snd, "allse.sdir"), "rb").read())
    samp = open(os.path.join(snd, "allse.samp"), "rb").read()
    table, macs = musyx.sfx_table(proj), musyx.macros(pool)
    clips, rate = [], None
    for sfx in COUNT:
        found = [x for x in musyx.samples_of(macs.get(table.get(sfx), []), macs) if x in sd]
        if not found:
            raise RuntimeError(f"no sample for the count's {sfx}")
        smp = sd[found[0]]
        pcm = musyx.decode(samp, smp)
        if rate is None:
            rate = smp["rate"]
        elif smp["rate"] != rate:  # (they share a rate; if not, the nearest sample each)
            pcm = pcm[(np.arange(int(len(pcm) * rate / smp["rate"])) * smp["rate"] / rate).astype(int)]
        clips.append(pcm)
    slot = int(COUNT_SLOT * rate)
    sheet = np.zeros(slot * len(clips), np.float32)
    lengths = []
    for i, c in enumerate(clips):
        c = c[:slot]
        peak = float(np.abs(c).max()) or 1.0
        sheet[i * slot:i * slot + len(c)] = c * min(1.0, 0.89 / peak)
        lengths.append(round(len(c) / rate, 3))
    with open(os.path.join(out, "count.wav"), "wb") as f:
        f.write(musyx.wav_bytes(sheet, rate))
    return "count = {slot = %s, lengths = {%s}}," % (COUNT_SLOT, ", ".join(str(x) for x in lengths))


def sounds(snd, out):
    proj = open(os.path.join(snd, "allse.proj"), "rb").read()
    pool = open(os.path.join(snd, "allse.pool"), "rb").read()
    sd = musyx.sdir(open(os.path.join(snd, "allse.sdir"), "rb").read())
    samp = open(os.path.join(snd, "allse.samp"), "rb").read()
    table, macs = musyx.sfx_table(proj), musyx.macros(pool)
    done = {}
    for name, sfx in SOUNDS.items():
        found = [s for s in musyx.samples_of(macs.get(table.get(sfx), []), macs) if s in sd]
        if not found:
            print(f"  no sample for {name} ({sfx})")
            continue
        s = sd[found[0]]
        pcm = musyx.decode(samp, s)
        # At the game's own rate: ReSkate plays them as they are (a clear sound), so nothing is lost.
        rate = s["rate"]
        peak = float(np.abs(pcm).max()) or 1.0
        pcm *= min(1.0, 0.89 / peak)  # a little under full scale
        with open(os.path.join(out, name + ".wav"), "wb") as f:
            f.write(musyx.wav_bytes(pcm, rate))
        done[name] = round(len(pcm) / rate, 2)
    return done


def find(src, *names):
    for n in names:
        p = os.path.join(src, n)
        if os.path.exists(p):
            return open(p, "rb").read()
    lz = [os.path.join(src, n + ".lz") for n in names]
    for p in lz:
        if os.path.exists(p):
            return gx.lzs_decompress(open(p, "rb").read())
    raise FileNotFoundError(names[0])


def build(src, plugin):
    out = os.path.join(plugin, "smb_assets")
    os.makedirs(out, exist_ok=True)
    gma = find(src, "init/common.gma")
    tpl = gx.read_tpl(find(src, "init/common.tpl"))
    models = gx.read_gma(gma)
    sheets, r_out = ball_pictures(models, out)
    shine_picture(tpl, out)
    sizes = banana_pictures(gma, models, tpl, out)
    star = effect_pictures(gma, models, tpl, out)
    hud = hud_pictures(src, out)
    goal = goal_pictures(src, out)
    played = sounds(os.path.join(src, "snd", "mkb"), out)
    count = count_sheet(os.path.join(src, "snd", "mkb"), out)
    lua = [
        "-- Written by tools/smb/assets.py: how smb_assets/ (made from your own disc) is laid out.",
        "return {",
        f"    ball = {{sheets = {sheets}, cell = {CELL}, per_row = {PER_ROW}, theta_step = {THETA_STEP}, phi_step = {PHI_STEP},",
        f"        thetas = {len(THETAS)}, phis = {len(PHIS)}, radius = {r_out:.4f}}},",
        f"    banana = {{frames = {SPIN_FRAMES}, cell = {BANANA_CELL}, per_row = {BANANA_ROW}, per_sheet = {BANANA_SHEET}, size = {sizes['banana']:.4f}, bunch_size = {sizes['bunch']:.4f}}},",
        f"    star = {{cell = {STAR_CELL}, per_row = {STAR_ROW}, tilts = {STAR_TILTS}, spins = {STAR_SPINS}, size = {star:.4f}}},",
        "    " + hud,
        "    " + goal,
        "    " + count,
        "    sounds = {" + ", ".join(f'{k} = {v}' for k, v in played.items()) + "},",
        "}",
    ]
    with open(os.path.join(plugin, "plugin", "smb_assets.lua"), "w") as f:
        f.write("\n".join(lua) + "\n")
    print(f"ball: {sheets} sheets; bananas {sizes}; sounds: {len(played)}")


if __name__ == "__main__":
    build(sys.argv[1], sys.argv[2])
