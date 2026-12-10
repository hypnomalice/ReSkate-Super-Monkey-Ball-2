"""Super Monkey Ball's sound banks (MusyX: .proj, .pool, .sdir, .samp) and their DSP ADPCM samples, read
into plain sound. Reads files from your own disc; nothing of the game's is in here."""
import struct

import numpy as np


def sdir(d):
    out, o = {}, 0
    while struct.unpack_from(">H", d, o)[0] != 0xFFFF:
        sid, _, off, _, note, _, rate, n, ls, ll, par = struct.unpack_from(">HHIIBBHIIII", d, o)
        out[sid] = dict(off=off, rate=rate, n=n & 0xFFFFFF, fmt=n >> 24, loop=(ls, ll), par=par, note=note)
        o += 0x20
    for s in out.values():
        # DSP ADPCM parameters: bytes per frame, ps, lps, two history samples, sixteen coefficients
        s["coefs"] = struct.unpack_from(">16h", d, s["par"] + 8)
    return out


def sfx_table(p):
    """sfx id -> sound macro id, from every SFX group of the project."""
    out, o = {}, 0
    while o + 40 <= len(p):
        end, gid, typ, mac, samp, tab, km, lay, sfx = struct.unpack_from(">IHHIIIIII", p, o)
        if end in (0, 0xFFFFFFFF) or end <= o:
            break
        if typ == 1:
            cnt = struct.unpack_from(">H", p, o + sfx)[0]
            for i in range(cnt):
                sfx_id, macro = struct.unpack_from(">HH", p, o + sfx + 4 + i * 10)
                out[sfx_id] = macro
        o = end
    return out


def macros(pool):
    out = {}
    o = struct.unpack_from(">I", pool, 0)[0]
    while o + 8 <= len(pool):
        size, mid = struct.unpack_from(">IH", pool, o)
        if size in (0, 0xFFFFFFFF):
            break
        out[mid] = [struct.unpack_from(">II", pool, o + 8 + i * 8) for i in range((size - 8) // 8)]
        o += size
    return out


def samples_of(macro_cmds, all_macros, seen=None):
    """The samples a macro starts (StartSample, 0x10), following macros it plays or calls."""
    seen = seen or set()
    out = []
    for w0, w1 in macro_cmds:
        op = w0 & 0xFF
        if op == 0x10:
            out.append((w0 >> 8) & 0xFFFF)
        elif op in (0x08, 0x25, 0x06):  # PlayMacro, GoSub, Goto: another macro
            target = (w0 >> 8) & 0xFFFF
            if target in all_macros and target not in seen:
                seen.add(target)
                out += samples_of(all_macros[target], all_macros, seen)
    return out


def decode(samp, s):
    """A DSP ADPCM sample into float32 PCM."""
    n = s["n"]
    coefs = s["coefs"]
    out = np.zeros(n, np.float32)
    h1 = h2 = 0
    at = s["off"]
    i = 0
    while i < n:
        ps = samp[at]
        scale = 1 << (ps & 0xF)
        ci = ps >> 4
        c1, c2 = coefs[ci * 2], coefs[ci * 2 + 1]
        for k in range(14):
            if i >= n:
                break
            byte = samp[at + 1 + k // 2]
            nib = (byte >> 4) if k % 2 == 0 else (byte & 0xF)
            if nib >= 8:
                nib -= 16
            v = ((nib * scale) << 11) + 1024 + c1 * h1 + c2 * h2
            v >>= 11
            v = max(-32768, min(32767, v))
            h2, h1 = h1, v
            out[i] = v / 32768.0
            i += 1
        at += 8
    return out


def wav_bytes(pcm, rate):
    data = (np.clip(pcm, -1, 1) * 32767).astype("<i2").tobytes()
    return (b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVEfmt " +
            struct.pack("<IHHIIHH", 16, 1, 1, rate, rate * 2, 2, 16) + b"data" + struct.pack("<I", len(data)) + data)
