"""Bake the Courtside animation set from motion capture onto the player rig.

Reads   data/mocap_recipes.json        (clip recipes: source, frame range, events, layers)
Needs   build/player_rig.blend       (written by build_player.py)
        build/mocap/                 (sources; see docs/ART_PIPELINE.md for downloads)
Writes  assets/players/player_anims.glb   (skeleton + one animation per clip)
        assets/players/player_anims.json  (length, loop and gameplay events per clip)

Run:  python tools/blender/build_animations.py [clip ...]     (bpy module)
  or  blender --background --python tools/blender/build_animations.py -- [clip ...]
"""
import json
import math
import pathlib
import sys

import bpy
from mathutils import Euler, Matrix, Quaternion, Vector

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import mocap_lib as ml  # noqa: E402

ROOT = ml.ROOT
RECIPES = ROOT / "data" / "mocap_recipes.json"
RIG_BLEND = ROOT / "build" / "player_rig.blend"
OUT = ROOT / "assets" / "players" / "player_anims.glb"
META = ROOT / "assets" / "players" / "player_anims.json"
FPS = ml.FPS
TIME_KEYS = {"hold"}            # event values that are [from, to] source frames


class Baker:
    def __init__(self, target, recipes):
        self.t = target
        self.recipes = recipes
        self.sources = {}
        self.retargets = {}
        self.finger_cache = {}

    def source(self, spec):
        if spec not in self.sources:
            self.sources[spec] = ml.Source(spec)
            self.retargets[spec] = ml.Retarget(self.t, self.sources[spec])
        return self.sources[spec], self.retargets[spec]

    # --- sampling --------------------------------------------------------------------------
    def track(self, layer, n_out, length):
        """Sample one source layer at n_out output frames spread over its frame range."""
        if "seq" in layer:
            return self.track_seq(layer, n_out)
        src, rt = self.source(layer["src"])
        start = layer.get("start", src.frames[0])
        end = layer.get("end", src.frames[1])
        warp = layer.get("warp")       # [[out_t, src_frame], ...] optional piecewise map
        frames = []
        for i in range(n_out):
            u = i / max(1, n_out - 1)
            if warp:
                t = u * length
                f = _piecewise(warp, t)
            else:
                f = start + u * (end - start)
            frames.append(f)
        poses = [rt.world(src.sample(f)) for f in frames]
        world = [p[0] for p in poses]
        hips = [p[1] for p in poses]
        yaw = ml.unwrap([ml.yaw_of(p[2]) for p in poses])
        return {"world": world, "hips": hips, "yaw": yaw, "frames": frames, "src": src}

    def track_seq(self, layer, n_out):
        """Concatenate segments [[src, start, end, speed?], ...] played back to back."""
        segs = []
        for seg in layer["seq"]:
            src, rt = self.source(seg[0])
            sp = float(seg[3]) if len(seg) > 3 else 1.0
            segs.append((src, rt, seg[1], seg[2], abs(seg[2] - seg[1]) / src.fps / sp))
        total = sum(sg[4] for sg in segs)
        world, hips, yaw = [], [], []
        for i in range(n_out):
            t = total * i / max(1, n_out - 1)
            for src, rt, a, b, d in segs:
                if t <= d + 1e-6 or (src, rt, a, b, d) == segs[-1]:
                    u = min(1.0, t / max(1e-6, d))
                    w, h, fwd = rt.world(src.sample(a + u * (b - a)))
                    world.append(w)
                    hips.append(h)
                    yaw.append(ml.yaw_of(fwd))
                    break
                t -= d
        return {"world": world, "hips": hips, "yaw": ml.unwrap(yaw), "frames": [], "src": segs[0][0]}

    def seq_length(self, seq):
        total = 0.0
        for seg in seq:
            src, _rt = self.source(seg[0])
            total += abs(seg[2] - seg[1]) / src.fps / (float(seg[3]) if len(seg) > 3 else 1.0)
        return total

    def fingers(self, spec):
        """Local finger rotations from one frame of a Quaternius clip ("ual1:Idle_Loop@0")."""
        if spec in self.finger_cache:
            return self.finger_cache[spec]
        name, _, frame = spec.partition("@")
        src, rt = self.source(name)
        world, hips, _fwd = rt.world(src.sample(src.frames[0] + float(frame or 0)))
        quats, _loc = self.t.local_pose(world, None)
        out = {b: q for b, q in quats.items() if b.startswith(ml.FINGER_PREFIX)}
        self.finger_cache[spec] = out
        return out

    # --- one clip ----------------------------------------------------------------------------
    def bake(self, name, r):
        speed = float(r.get("speed", 1.0))
        if "seq" in r:
            main = {"seq": r["seq"]}
            start, end = 0.0, 1.0
            length = r.get("length") or self.seq_length(r["seq"]) / speed
            r = dict(r, src=r["seq"][0][0])
        else:
            main = {"src": r["src"], "start": r.get("start"), "end": r.get("end"), "warp": r.get("warp")}
            main = {k: v for k, v in main.items() if v is not None}
            src, _rt = self.source(r["src"])
            start = r.get("start", src.frames[0])
            end = r.get("end", src.frames[1])
            length = r.get("length") or abs(end - start) / src.fps / speed
        n = max(2, int(round(length * FPS)) + 1)
        base = self.track(main, n, length)
        world = [dict(w) for w in base["world"]]
        hips = list(base["hips"])
        yaw = list(base["yaw"])
        # layers replace bone groups with another source / range
        for layer in r.get("layers", []):
            lt = self.track(layer, n, length)
            bones = _bones(layer["bones"])
            for i in range(n):
                # bring the layer into the main track's heading so arms stay attached
                dyaw = yaw[i] - lt["yaw"][i] if layer.get("align_yaw", True) else 0.0
                R = Matrix.Rotation(-dyaw, 3, "Z")
                for b in bones:
                    if b in lt["world"][i]:
                        world[i][b] = R @ lt["world"][i][b]
                if layer.get("hips"):
                    hips[i] = lt["hips"][i]
        loop = bool(r.get("loop", False))
        # heading
        mode = r.get("heading", "linear" if loop else "fixed")
        if mode == "smooth":
            ref_yaw = ml.smooth(yaw, int(r.get("heading_window", n)))
        elif mode == "linear":
            ref_yaw = [yaw[0] + (yaw[-1] - yaw[0]) * i / (n - 1) for i in range(n)]
        elif mode == "keep":
            ref_yaw = [yaw[0]] * n
        else:
            hf = r.get("heading_frame")
            k = int(round(_src_to_out(hf, start, end, length, r.get("warp")) * FPS)) if hf is not None else n // 2
            a = yaw[max(0, min(n - 1, k))]
            if r.get("heading_from") and hf is not None:
                # face along a limb at the heading frame (shots: shoulder -> shooting hand)
                src, rt = self.source(r["src"])
                pose = src.sample(hf)
                b0, b1 = r["heading_from"]
                v = rt.face @ (pose["_heads"][src.map[b1]] - pose["_heads"][src.map[b0]])
                v.z = 0
                a = ml.yaw_of(v.normalized())
            ref_yaw = [a] * n
        ref_yaw = [a + math.radians(r.get("yaw_offset", 0.0)) for a in ref_yaw]
        # root (horizontal hips)
        root = r.get("root", "smooth" if loop else "lock")
        xy = [Vector((h.x, h.y, 0)) for h in hips]
        if root == "smooth":
            center = ml.smooth(xy, int(r.get("root_window", n)))
        elif root == "keep":
            center = [xy[0]] * n
        else:
            center = xy
        rest_xy = Vector((self.t.rest["pelvis"].translation.x, self.t.rest["pelvis"].translation.y, 0))
        frames_q = []
        frames_loc = []
        mirror = bool(r.get("mirror", False))
        offsets = r.get("offsets", [])
        fingers = self.fingers(r["fingers"]) if r.get("fingers") else None
        for i in range(n):
            H = ml.yaw_matrix(ref_yaw[i])
            w = {b: H @ m for b, m in world[i].items()}
            p = H @ (hips[i] - center[i])
            p = Vector((p.x, p.y, 0)) * float(r.get("root_scale", 1.0))
            p += rest_xy
            p.z = hips[i].z + float(r.get("hips_dz", 0.0))
            if offsets:
                t = i / FPS
                for b, eul in _offsets_at(offsets, t).items():
                    if b == "hips":
                        p += Vector(eul)
                        continue
                    for bb in _bones(b):
                        if bb in w:
                            e = Euler([math.radians(x) for x in eul], "XYZ").to_matrix()
                            w[bb] = e @ w[bb]
            if mirror:
                w, p = ml.mirror_world(w, p, self.t)
            q, loc = self.t.local_pose(w, p)
            if fingers:
                fq = {(ml.mirror_name(b) if mirror else b): v for b, v in fingers.items()}
                q.update(fq)
            frames_q.append(q)
            frames_loc.append(loc)
        if loop:
            _close_loop(frames_q, frames_loc)
        events = {}
        for k, v in r.get("events", {}).items():
            if isinstance(v, (int, float)) and not isinstance(v, bool):
                events[k] = round(_src_to_out(v, start, end, length, r.get("warp")), 3)
            elif k in TIME_KEYS and isinstance(v, list):
                events[k] = [round(_src_to_out(x, start, end, length, r.get("warp")), 3) for x in v]
            else:
                events[k] = v
        for k, v in r.get("events_t", {}).items():
            events[k] = v
        dt = (n - 1) / FPS
        H0 = ml.yaw_matrix(ref_yaw[0])
        travel = H0 @ (hips[-1] - hips[0]) / max(1e-6, dt)
        meta = {"length": round(dt, 4), "loop": loop, "events": events,
                "source": r["src"], "travel": [round(-travel.x if mirror else travel.x, 2), round(-travel.y, 2)]}
        if r.get("arms"):
            meta["arms"] = r["arms"]
        if r.get("speed_mps"):
            meta["speed_mps"] = r["speed_mps"]
        return frames_q, frames_loc, meta

    # --- write keys ---------------------------------------------------------------------------
    def write_action(self, name, frames_q, frames_loc):
        arm = self.t.arm
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        ad = arm.animation_data or arm.animation_data_create()
        ad.action = act
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
        prev = {}
        for i, (q, loc) in enumerate(zip(frames_q, frames_loc)):
            f = i
            for b, quat in q.items():
                pb = arm.pose.bones[b]
                if b in prev and prev[b].dot(quat) < 0:
                    quat = -quat
                prev[b] = quat
                pb.rotation_quaternion = quat
                pb.keyframe_insert("rotation_quaternion", frame=f, group=b)
            pel = arm.pose.bones["pelvis"]
            pel.location = loc
            pel.keyframe_insert("location", frame=f, group="pelvis")
        ad.action = None
        return act


def _bones(spec):
    out = []
    for s in (spec if isinstance(spec, list) else [spec]):
        if s in ml.BONE_GROUPS:
            out += ml.BONE_GROUPS[s]
        elif s == "fingers":
            out += [b for b in TARGET_BONES if b.startswith(ml.FINGER_PREFIX)]
        else:
            out.append(s)
    return out


TARGET_BONES = []


def _piecewise(points, x):
    if x <= points[0][0]:
        return points[0][1]
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        if x <= x1:
            u = (x - x0) / max(1e-6, x1 - x0)
            return y0 + u * (y1 - y0)
    return points[-1][1]


def _src_to_out(f, start, end, length, warp):
    if warp:
        inv = [[p[1], p[0]] for p in warp]
        return _piecewise(inv, f)
    return (f - start) / max(1e-6, end - start) * length


def _offsets_at(keys, t):
    """keys: [[t, {bone_or_group: [x, y, z] degrees (or hips meters)}], ...] linear interp."""
    if not keys:
        return {}
    names = set()
    for _t, d in keys:
        names |= set(d)
    out = {}
    for nm in names:
        pts = [(k[0], k[1].get(nm, [0, 0, 0])) for k in keys]
        if t <= pts[0][0]:
            out[nm] = pts[0][1]
            continue
        val = pts[-1][1]
        for (t0, a), (t1, b) in zip(pts, pts[1:]):
            if t <= t1:
                u = (t - t0) / max(1e-6, t1 - t0)
                u = u * u * (3 - 2 * u)
                val = [a[j] + (b[j] - a[j]) * u for j in range(3)]
                break
        out[nm] = val
    return out


def _close_loop(qs, locs):
    """Spread the end-to-start mismatch over the clip so the last frame equals the first."""
    n = len(qs)
    for b in qs[0]:
        err = qs[-1][b].inverted() @ qs[0][b]
        if err.w < 0:
            err = -err
        for i in range(n):
            u = i / (n - 1)
            qs[i][b] = qs[i][b] @ Quaternion().slerp(err, u)
    d = locs[0] - locs[-1]
    for i in range(n):
        locs[i] = locs[i] + d * (i / (n - 1))


def mirror_events(ev):
    out = {}
    for k, v in ev.items():
        if k in ("hand", "to_hand") and isinstance(v, str):
            v = {"l": "r", "r": "l"}.get(v, v)
        if k == "bounce_at" and isinstance(v, list):
            v = [-v[0], v[1], v[2]]
        out[k] = v
    return out


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = set(argv)
    recipes = json.loads(RECIPES.read_text())["clips"]
    bpy.ops.wm.open_mainfile(filepath=str(RIG_BLEND))
    arm = bpy.data.objects["Armature"]
    keep = bpy.data.objects.get("Eyes")       # a tiny skinned mesh so glTF keeps the skeleton
    for o in list(bpy.data.objects):
        if o not in (arm, keep):
            bpy.data.objects.remove(o, do_unlink=True)
    target = ml.Target(arm)
    TARGET_BONES[:] = target.bones
    baker = Baker(target, recipes)
    meta = json.loads(META.read_text()) if (only and META.exists()) else {"clips": {}}
    actions = []
    for name, r in recipes.items():
        if name.startswith("_") or (only and name not in only and r.get("mirror_of") not in only):
            continue
        if "mirror_of" in r:
            base = dict(recipes[r["mirror_of"]])
            base.update({k: v for k, v in r.items() if k != "mirror_of"})
            base["mirror"] = not base.get("mirror", False)
            base["events"] = mirror_events(base.get("events", {}))
            r = base
        print("baking", name)
        q, loc, m = baker.bake(name, r)
        actions.append(baker.write_action(name, q, loc))
        meta["clips"][name] = m
    # drop source rigs and their meshes
    for o in list(bpy.data.objects):
        if o not in (arm, keep):
            bpy.data.objects.remove(o, do_unlink=True)
    for a in list(bpy.data.actions):
        if a not in actions and not (only and a.name in meta["clips"]):
            bpy.data.actions.remove(a)
    bpy.context.scene.render.fps = int(FPS)
    bpy.context.scene.render.fps_base = 1.0
    if only and OUT.exists():
        print("note: partial bake: only", sorted(only), "were re-baked; the glb holds just those")
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    if keep:
        keep.select_set(True)
    bpy.context.view_layer.objects.active = arm
    for pb in arm.pose.bones:
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
    bpy.ops.export_scene.gltf(
        filepath=str(OUT), export_format="GLB", use_selection=True,
        export_skins=True, export_morph=False, export_animations=True,
        export_animation_mode="ACTIONS", export_force_sampling=True, export_frame_step=1,
        export_reset_pose_bones=True, export_optimize_animation_size=True,
        export_materials="NONE", export_yup=True,
    )
    meta["fps"] = FPS
    META.write_text(json.dumps(meta, indent=1, sort_keys=True) + "\n")
    print("wrote", OUT, f"{OUT.stat().st_size / 1e6:.2f} MB,", len(actions), "clips")


if __name__ == "__main__":
    main()
