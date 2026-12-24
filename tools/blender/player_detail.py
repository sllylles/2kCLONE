"""Skin detail map for the player body, baked in the body's UV space.

  R  lips         (MPFB2 region mask, CC0)
  G  nails        (MPFB2 finger + toe nail masks, CC0)
  B  eyebrows     (procedural: a brow curve above each eye, rasterized from 3D)
  A  beard zone   (procedural: jaw, chin and upper lip; the shader turns it into
                   anything from light stubble to a full beard per player)

The skin shader (shaders/skin.gdshader) tints these with the player's skin and
hair colors, so one texture serves every player.
"""
import math
import pathlib
import sys

import numpy as np
from PIL import Image, ImageFilter

SIZE = 1024


def _mpfb_tex(name):
    import bpy  # noqa: F401
    base = pathlib.Path(sys.modules["bl_ext.user_default.mpfb"].__file__).parent / "data" / "textures"
    im = Image.open(base / name).convert("L").resize((SIZE, SIZE), Image.LANCZOS)
    return np.asarray(im, dtype=np.float32) / 255.0


def _raster(tris, values, size=SIZE):
    """tris: (N,3,2) UVs in 0..1; values: (N,3) per-corner intensity. Max-blends."""
    out = np.zeros((size, size), np.float32)
    for (a, b, c), (va, vb, vc) in zip(tris, values):
        if max(va, vb, vc) <= 0.001:
            continue
        pts = np.array([a, b, c]) * (size - 1)
        pts[:, 1] = (size - 1) - pts[:, 1]          # UV v up -> image row down
        x0, y0 = np.floor(pts.min(0)).astype(int)
        x1, y1 = np.ceil(pts.max(0)).astype(int)
        x0, y0 = max(x0, 0), max(y0, 0)
        x1, y1 = min(x1, size - 1), min(y1, size - 1)
        if x1 < x0 or y1 < y0:
            continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        (ax, ay), (bx, by), (cx, cy) = pts
        det = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(det) < 1e-9:
            continue
        l1 = ((by - cy) * (xs - cx) + (cx - bx) * (ys - cy)) / det
        l2 = ((cy - ay) * (xs - cx) + (ax - cx) * (ys - cy)) / det
        l3 = 1 - l1 - l2
        inside = (l1 >= -0.02) & (l2 >= -0.02) & (l3 >= -0.02)
        v = l1 * va + l2 * vb + l3 * vc
        region = out[y0:y1 + 1, x0:x1 + 1]
        np.maximum(region, np.where(inside, v, 0), out=region)
    return out


def _smooth(x, lo, hi):
    t = min(1.0, max(0.0, (x - lo) / (hi - lo)))
    return t * t * (3 - 2 * t)


def build(body, landmarks, out_path):
    """body: the MPFB body object (with its UV map); landmarks: dict of world
    points {eye_l, eye_r, mouth, chin, head} captured before helpers were removed."""
    me = body.data
    uv = me.uv_layers.active
    mw = body.matrix_world
    pos = [mw @ v.co for v in me.vertices]
    eye_l, eye_r = landmarks["eye_l"], landmarks["eye_r"]
    mouth, chin = landmarks["mouth"], landmarks["chin"]
    eye_z = (eye_l.z + eye_r.z) / 2
    front_y = min(eye_l.y, eye_r.y)          # Blender -Y is the face

    def brow(p):
        # one curve per eye, arching above the eye socket, thicker toward the nose
        best = 0.0
        for e, side in ((eye_l, 1.0), (eye_r, -1.0)):
            dx = (p.x - e.x) * side                 # + toward the temple
            if not -0.026 < dx < 0.030:
                continue
            u = (dx + 0.026) / 0.056                 # 0 at the nose end, 1 at the tail
            center = e.z + 0.026 + 0.006 * math.sin(math.pi * min(1.0, u * 1.25))
            half = 0.0058 * (1.0 - 0.55 * u)
            d = abs(p.z - center)
            fade = _smooth(u, 0.0, 0.12) * (1.0 - _smooth(u, 0.85, 1.0))
            best = max(best, (1.0 - _smooth(d, half * 0.55, half)) * fade)
        if p.y > front_y + 0.045:                    # only the front of the head
            return 0.0
        return best

    def beard(p):
        if p.y > mouth.y + 0.075 or p.z > mouth.z + 0.022 or p.z < chin.z - 0.045:
            return 0.0
        side = abs(p.x - mouth.x)
        # upper lip band, jaw line, chin; fade out up the cheeks and down the neck
        top = mouth.z + 0.022 - 0.035 * _smooth(side, 0.025, 0.065)
        if p.z > top:
            return 0.0
        width = 1.0 - _smooth(side, 0.055, 0.075)
        neck = _smooth(p.z, chin.z - 0.045, chin.z - 0.015)
        lips = 1.0 - (1.0 - _smooth(abs(p.z - mouth.z), 0.006, 0.011)) * (1.0 - _smooth(side, 0.022, 0.03))
        return width * neck * lips

    tris, vb, vbeard = [], [], []
    head_z = eye_z - 0.16
    for poly in me.polygons:
        vs = list(poly.vertices)
        if min(pos[i].z for i in vs) < head_z:
            continue
        loops = list(poly.loop_indices)
        uvs = [tuple(uv.data[li].uv) for li in loops]
        for k in range(1, len(vs) - 1):
            idx = (0, k, k + 1)
            tris.append([uvs[j] for j in idx])
            vb.append([brow(pos[vs[j]]) for j in idx])
            vbeard.append([beard(pos[vs[j]]) for j in idx])
    tris = np.array(tris)
    b = _raster(tris, np.array(vb))
    bd = _raster(tris, np.array(vbeard))
    b = np.asarray(Image.fromarray((b * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2)), np.float32) / 255
    bd = np.asarray(Image.fromarray((bd * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.0)), np.float32) / 255
    lips = _mpfb_tex("mpfb_lips.jpg")
    nails = np.maximum(_mpfb_tex("mpfb_fingernails.jpg"), _mpfb_tex("mpfb_toenails.jpg"))
    rgba = np.stack([lips, nails, b, bd], -1)
    Image.fromarray((np.clip(rgba, 0, 1) * 255).astype(np.uint8), "RGBA").save(out_path)
    return out_path
