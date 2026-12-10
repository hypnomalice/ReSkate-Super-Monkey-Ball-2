"""Super Monkey Ball's model (.gma) and texture (.tpl) files, and its LZ compression, as the SMB1
decompilation reads them (gma.h, avdisp.c, gxsync.c, lzs_decompress.c). No game data in here."""
import struct

import numpy as np


# ---- lzs ----------------------------------------------------------------------------------------------

def lzs_decompress(data):
    """SMB's .lz: a header of two little-endian sizes (compressed, uncompressed), then LZSS with a 4 KB
    ring started at 0xFEE (lzs_decompress.c)."""
    size = struct.unpack_from("<I", data, 4)[0]
    out = bytearray()
    ring = bytearray(b"\0" * 4096)
    r = 0xFEE
    i = 8
    flags = 0
    while len(out) < size and i < len(data):
        flags >>= 1
        if not flags & 0x100:
            flags = data[i] | 0xFF00
            i += 1
        if flags & 1:
            c = data[i]
            i += 1
            out.append(c)
            ring[r] = c
            r = (r + 1) & 0xFFF
        else:
            if i + 1 >= len(data):
                break
            lo, hi = data[i], data[i + 1]
            i += 2
            pos = lo | ((hi & 0xF0) << 4)
            n = (hi & 0x0F) + 3
            for k in range(n):
                c = ring[(pos + k) & 0xFFF]
                out.append(c)
                ring[r] = c
                r = (r + 1) & 0xFFF
    return bytes(out[:size])


# ---- tpl ----------------------------------------------------------------------------------------------

def _rgb565(c):
    return ((c >> 11) & 31) * 255 // 31, ((c >> 5) & 63) * 255 // 63, (c & 31) * 255 // 31


def decode_cmpr(d, at, w, h):
    img = np.zeros((h, w, 4), np.uint8)
    for by in range(0, h, 8):
        for bx in range(0, w, 8):
            for sub in range(4):
                sx, sy = bx + (sub & 1) * 4, by + (sub >> 1) * 4
                c0, c1 = struct.unpack_from(">HH", d, at)
                bits = struct.unpack_from(">I", d, at + 4)[0]
                at += 8
                p0, p1 = _rgb565(c0), _rgb565(c1)
                if c0 > c1:
                    pal = [p0 + (255,), p1 + (255,),
                           tuple((2 * a + b) // 3 for a, b in zip(p0, p1)) + (255,),
                           tuple((a + 2 * b) // 3 for a, b in zip(p0, p1)) + (255,)]
                else:
                    pal = [p0 + (255,), p1 + (255,), tuple((a + b) // 2 for a, b in zip(p0, p1)) + (255,), (0, 0, 0, 0)]
                for y in range(4):
                    for x in range(4):
                        k = (bits >> (30 - 2 * (y * 4 + x))) & 3
                        if sy + y < h and sx + x < w:
                            img[sy + y, sx + x] = pal[k]
    return img


def decode_rgb5a3(d, at, w, h):
    img = np.zeros((h, w, 4), np.uint8)
    for by in range(0, h, 4):
        for bx in range(0, w, 4):
            for y in range(4):
                for x in range(4):
                    v = struct.unpack_from(">H", d, at)[0]
                    at += 2
                    if v & 0x8000:
                        px = (((v >> 10) & 31) * 255 // 31, ((v >> 5) & 31) * 255 // 31, (v & 31) * 255 // 31, 255)
                    else:
                        px = (((v >> 8) & 15) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17, ((v >> 12) & 7) * 255 // 7)
                    if by + y < h and bx + x < w:
                        img[by + y, bx + x] = px
    return img


def decode_i8(d, at, w, h):
    img = np.zeros((h, w, 4), np.uint8)
    for by in range(0, h, 4):
        for bx in range(0, w, 8):
            for y in range(4):
                for x in range(8):
                    v = d[at]
                    at += 1
                    if by + y < h and bx + x < w:
                        img[by + y, bx + x] = (v, v, v, 255)
    return img


def decode_ia8(d, at, w, h):
    img = np.zeros((h, w, 4), np.uint8)
    for by in range(0, h, 4):
        for bx in range(0, w, 4):
            for y in range(4):
                for x in range(4):
                    a, v = d[at], d[at + 1]
                    at += 2
                    if by + y < h and bx + x < w:
                        img[by + y, bx + x] = (v, v, v, a)
    return img


def decode_ia4(d, at, w, h):
    img = np.zeros((h, w, 4), np.uint8)
    for by in range(0, h, 4):
        for bx in range(0, w, 8):
            for y in range(4):
                for x in range(8):
                    v = d[at]
                    at += 1
                    if by + y < h and bx + x < w:
                        a, i = (v >> 4) * 17, (v & 15) * 17
                        img[by + y, bx + x] = (i, i, i, a)
    return img


def decode_i4(d, at, w, h):
    img = np.zeros((h, w, 4), np.uint8)
    for by in range(0, h, 8):
        for bx in range(0, w, 8):
            for y in range(8):
                for x in range(0, 8, 2):
                    v = d[at]
                    at += 1
                    for k, i in enumerate(((v >> 4) * 17, (v & 15) * 17)):
                        if by + y < h and bx + x + k < w:
                            img[by + y, bx + x + k] = (i, i, i, 255)
    return img


DECODERS = {14: decode_cmpr, 5: decode_rgb5a3, 1: decode_i8, 3: decode_ia8, 2: decode_ia4, 0: decode_i4}


def read_tpl(d):
    """Each texture's top mip as an RGBA array (None for a format not read here)."""
    n = struct.unpack_from(">I", d, 0)[0]
    out = []
    for i in range(n):
        fmt, off, w, h, _, _ = struct.unpack_from(">IIHHHH", d, 4 + i * 16)
        dec = DECODERS.get(fmt)
        out.append(dec(d, off, w, h) if dec and off else None)
    return out


# ---- gma ----------------------------------------------------------------------------------------------

GCMF_16BIT, GCMF_STITCHING, GCMF_SKIN, GCMF_EFFECTIVE = 1, 4, 8, 0x10


class Shape:
    pass


class Model:
    pass


def read_gma(d):
    """name -> Model, with each shape's triangles: (vertices, tris) per shape, a vertex being
    dict(pos, nrm, clr, uv, mtx) and mtx the GX matrix slot (PNMTXIDX / 3: 0 the model's own, 1-8 the
    shape's mtxIndices)."""
    n, base = struct.unpack_from(">II", d, 0)
    names_at = 8 + n * 8
    models = {}
    for i in range(n):
        mo, no = struct.unpack_from(">II", d, 8 + i * 8)
        if mo == 0xFFFFFFFF:
            continue
        name = d[names_at + no:d.index(b"\0", names_at + no)].decode("ascii")
        m = read_model(d, base + mo)
        m.name, m.index = name, i
        models[name] = m
        models[i] = m
    return models


def read_model(d, at):
    m = Model()
    m.flags = struct.unpack_from(">I", d, at + 4)[0]
    m.center = struct.unpack_from(">3f", d, at + 8)
    tev_count, opaque, translucent, m.mtx_count = struct.unpack_from(">HHHB", d, at + 0x18)
    header = struct.unpack_from(">I", d, at + 0x20)[0]
    m.mtx_indexes = list(d[at + 0x28:at + 0x30])
    m.tex = [struct.unpack_from(">IH", d, at + 0x40 + k * 0x20) for k in range(tev_count)]  # (flags, texIndex)
    if m.flags & (GCMF_SKIN | GCMF_EFFECTIVE):
        raise NotImplementedError("indexed (skin/effective) models are not read here")
    shape_at = at + header
    m.shapes = []
    for k in range(opaque + translucent):
        s, shape_at = read_shape(d, shape_at, m.flags)
        s.translucent = k >= opaque
        m.shapes.append(s)
    return m


def read_shape(d, at, model_flags):
    s = Shape()
    s.flags = struct.unpack_from(">I", d, at)[0]
    s.material = tuple(d[at + 4:at + 8])
    s.ambient = tuple(d[at + 8:at + 12])
    s.alpha = d[at + 0x11]
    s.tev_count = d[at + 0x12]
    dl_flags = d[at + 0x13]
    s.tevs = [t for t in struct.unpack_from(">3H", d, at + 0x16) if t != 0xFFFF][:max(1, s.tev_count)]
    s.attrs = struct.unpack_from(">I", d, at + 0x1C)[0]
    s.mtx_indices = list(d[at + 0x20:at + 0x28])
    sizes = struct.unpack_from(">II", d, at + 0x28)
    s.double_sided = bool(s.flags & 2)
    s.unlit = bool(s.flags & 1)
    s.groups = []  # (mtx_indices, vertices, triangles)
    p = at + 0x60
    verts, tris = [], []
    for i in range(2):
        if dl_flags & (1 << i):
            read_dlist(d, p, sizes[i], s.attrs, verts, tris)
            p += sizes[i]
    s.groups.append((s.mtx_indices, verts, tris))
    if dl_flags & 0xC:
        extra_mtx = list(d[p:p + 8])
        es = struct.unpack_from(">II", d, p + 8)
        p += 0x20
        v2, t2 = [], []
        for i in range(2):
            read_dlist(d, p, es[i], s.attrs, v2, t2)
            p += es[i]
        s.groups.append((extra_mtx, v2, t2))
    return s, p


def read_dlist(d, at, size, attrs, verts, tris):
    end = at + size
    while at < end:
        cmd = d[at]
        at += 1
        if cmd == 0:
            continue
        prim, fmt = cmd & 0xF8, cmd & 7
        count = struct.unpack_from(">H", d, at)[0]
        at += 2
        first = len(verts)
        for _ in range(count):
            v, at = read_vertex(d, at, attrs, fmt)
            verts.append(v)
        idx = list(range(first, first + count))
        if prim == 0x90:  # triangles
            for k in range(0, count - 2, 3):
                tris.append((idx[k], idx[k + 1], idx[k + 2]))
        elif prim == 0x98:  # strip
            for k in range(count - 2):
                a, b, c = idx[k], idx[k + 1], idx[k + 2]
                tris.append((a, b, c) if k % 2 == 0 else (b, a, c))
        elif prim == 0xA0:  # fan
            for k in range(1, count - 1):
                tris.append((idx[0], idx[k], idx[k + 1]))
        elif prim == 0x80:  # quads
            for k in range(0, count - 3, 4):
                tris.append((idx[k], idx[k + 1], idx[k + 2]))
                tris.append((idx[k], idx[k + 2], idx[k + 3]))
        else:
            raise ValueError(f"display list command {cmd:#x}")


def read_vertex(d, at, attrs, fmt):
    v = {"mtx": 0, "clr": (255, 255, 255, 255), "uv": [], "nrm": (0.0, 1.0, 0.0)}
    if attrs & 1:
        v["mtx"] = d[at] // 3
        at += 1
    for k in range(1, 9):
        if attrs & (1 << k):
            at += 1
    small = fmt == 1
    if attrs & (1 << 9):
        if small:
            v["pos"] = tuple(c / 8192.0 for c in struct.unpack_from(">3h", d, at))
            at += 6
        else:
            v["pos"] = struct.unpack_from(">3f", d, at)
            at += 12
    if attrs & (1 << 10):
        if small:
            v["nrm"] = tuple(c / 16384.0 for c in struct.unpack_from(">3h", d, at))
            at += 6
        else:
            v["nrm"] = struct.unpack_from(">3f", d, at)
            at += 12
    if attrs & (1 << 11):
        v["clr"] = tuple(d[at:at + 4])
        at += 4
    if attrs & (1 << 12):
        at += 4
    for k in range(8):
        if attrs & (1 << (13 + k)):
            if small and k < 3:
                v["uv"].append(tuple(c / 8192.0 for c in struct.unpack_from(">2h", d, at)))
                at += 4
            else:
                v["uv"].append(struct.unpack_from(">2f", d, at))
                at += 8
    return v, at
