"""AiAi in his ball, as one viewmodel: the AiAi model smb.build made (aiai.rsvm), with Super Monkey Ball's
own ball added round him (init/common.gma: its clear and green halves, inside and out, and the red ring
between them, as draw_ball_hemispheres draws them), see-through, on a bone of its own ("Ball") that the
plugin turns as the ball rolls. Needs ReSkate's viewmodels of version 2 (see-through materials).

    python -m smb.ballmodel <SMB folder> <viewmodel_aiai folder>

Reads <folder>/aiai.rsvm and writes <folder>/aiai_ball.rsvm with its pictures beside it. Keep it to
yourself, as the rest: it's all Sega's.
"""
import os
import struct
import sys

import numpy as np
from PIL import Image

from . import gx

CENTRE = (0.0, 0.12, 0.0)  # the ball's centre in AiAi's space: he stands 0.12 below it (func_8003765C)
# draw_ball_hemispheres' order: the inside of the clear half, the inside of the coloured half, the ring,
# then the outsides. Faces 1: only where the surface faces the eye (the inside shells' normals point in,
# so their far side shows; the outside shells' point out, so their near side).
# One player's ball is green (func_8003C4A0: colorId 3 when playing alone; coloredBallPartModelIDs[3]).
SHELLS = [("CLEAR_HEMI_INSIDE", "ball_clear_in", 1), ("GRE_HEMI_INSIDE", "ball_green_in", 1),
          ("SPHERE_EDGE_05_GRE", "ball_ring", 0), ("CLEAR_HEMI_OUTSIDE", "ball_clear_out", 1),
          ("GRE_HEMI_OUTSIDE", "ball_green_out", 1)]


class Reader:
    def __init__(self, d):
        self.d, self.at = d, 0

    def take(self, fmt):
        v = struct.unpack_from(fmt, self.d, self.at)
        self.at += struct.calcsize(fmt)
        return v

    def short(self):
        n = self.d[self.at]
        s = self.d[self.at + 1:self.at + 1 + n].decode()
        self.at += 1 + n
        return s


VERTEX = struct.Struct("<3f3f4f2f4B4B")


def read_rsvm(path):
    r = Reader(open(path, "rb").read())
    assert r.d[:4] == b"RSVM"
    r.at = 4
    version, = r.take("<I")
    nb, nm, npart, nv, ni, nc = r.take("<6I")
    bones = [(r.short(), r.take("<h")[0], r.take("<12f")) for _ in range(nb)]
    mats = []
    for _ in range(nm):
        m = [r.short(), r.short(), r.short(), r.short(), *r.take("<2f")]
        m += list(r.take("<fB")) if version >= 2 else [1.0, 0]
        mats.append(m)
    parts = [r.take("<3I") for _ in range(npart)]
    verts = [VERTEX.unpack_from(r.d, r.at + i * VERTEX.size) for i in range(nv)]
    r.at += VERTEX.size * nv
    indices = list(r.take(f"<{ni}I"))
    clips = []
    for _ in range(nc):
        name = r.short()
        fps, n = r.take("<fI")
        data = np.frombuffer(r.d, "<f4", n * nb * 12, r.at).reshape(n, nb, 12).copy()
        r.at += 4 * n * nb * 12
        clips.append((name, fps, data))
    return bones, mats, parts, verts, indices, clips


def write_rsvm(path, bones, mats, parts, verts, indices, clips):
    def short(s):
        b = s.encode()
        return struct.pack("<B", len(b)) + b

    with open(path, "wb") as f:
        f.write(b"RSVM" + struct.pack("<I", 2))
        f.write(struct.pack("<6I", len(bones), len(mats), len(parts), len(verts), len(indices), len(clips)))
        for name, parent, bind in bones:
            f.write(short(name) + struct.pack("<h", parent) + struct.pack("<12f", *bind))
        for name, albedo, normal, surface, rough, spec, opacity, faces in mats:
            f.write(short(name) + short(albedo) + short(normal) + short(surface) + struct.pack("<2ffB", rough, spec, opacity, faces))
        for p in parts:
            f.write(struct.pack("<3I", *p))
        for v in verts:
            f.write(VERTEX.pack(*v))
        f.write(struct.pack(f"<{len(indices)}I", *indices))
        for name, fps, data in clips:
            f.write(short(name) + struct.pack("<fI", fps, len(data)) + data.astype("<f4").tobytes())


def build(src, folder):
    gma = gx.read_gma(open(os.path.join(src, "init", "common.gma"), "rb").read())
    bones, mats, parts, verts, indices, clips = read_rsvm(os.path.join(folder, "aiai.rsvm"))
    ball = len(bones)
    bones.append(("Ball", -1, (1, 0, 0, CENTRE[0], 0, 1, 0, CENTRE[1], 0, 0, 1, CENTRE[2])))
    identity = np.array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0], np.float32)
    clips = [(name, fps, np.concatenate([data, np.tile(identity, (len(data), 1, 1))], axis=1)) for name, fps, data in clips]
    for model_name, mat_name, faces in SHELLS:
        shape = gma[model_name].shapes[0]
        colour = shape.material[:3]
        # Its colour as a picture (a viewmodel's colour comes from its picture), its see-through as the game's.
        picture = mat_name + ".png"
        Image.new("RGBA", (4, 4), tuple(colour) + (255,)).save(os.path.join(folder, picture))
        mats.append([mat_name, picture, "", "", 0.12, 1.0, shape.alpha / 255, faces])
        first = len(indices)
        for s in gma[model_name].shapes:
            for _, vs, tris in s.groups:
                base = len(verts)
                for v in vs:
                    p = np.array(v["pos"], float) + CENTRE
                    n = np.array(v["nrm"], float)
                    n /= np.linalg.norm(n) or 1
                    t = np.cross(n, [0, 1, 0]) if abs(n[1]) < 0.9 else np.cross(n, [1, 0, 0])
                    t /= np.linalg.norm(t) or 1
                    uv = v["uv"][0] if v["uv"] else (0.5, 0.5)
                    verts.append((*p, *n, *t, 1.0, *uv, ball, 0, 0, 0, 255, 0, 0, 0))
                for a, b, c in tris:
                    indices += [base + a, base + b, base + c]
        parts.append((len(mats) - 1, first, len(indices) - first))
    out = os.path.join(folder, "aiai_ball.rsvm")
    write_rsvm(out, bones, mats, parts, verts, indices, clips)
    print(f"aiai_ball.rsvm: {len(bones)} bones, {len(mats)} materials, {len(verts)} vertices, {len(indices) // 3} triangles")


if __name__ == "__main__":
    build(sys.argv[1], sys.argv[2])
