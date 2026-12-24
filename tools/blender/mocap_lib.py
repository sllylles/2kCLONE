"""Motion-capture retargeting onto the Courtside player rig (MPFB2 game_engine skeleton).

Sources:
  cmu:<subject_trial>   CMU Graphics Lab mocap, BVH conversion (120 fps, frame 0 is a T-pose)
  ual1:<Action>         Quaternius Universal Animation Library (CC0)
  ual2:<Action>         Quaternius Universal Animation Library 2 (CC0)

Retargeting works on world-space rotation deltas: for every mapped bone,
  target_world(t) = D(t) * target_ref,   D(t) = source_world(t) * source_ref^-1
where *_ref is the reference pose (the source's T-pose; the target's rest pose with each
bone swung to point the way the source bone points in its T-pose). Deltas are conjugated
by the yaw that turns the source's facing into the target's (-Y in Blender).
Bone rolls and rest poses of the two skeletons never have to match.
"""
import math
import os
import pathlib

import bpy
from mathutils import Matrix, Quaternion, Vector

ROOT = pathlib.Path(__file__).resolve().parents[2]
MOCAP_DIR = pathlib.Path(os.environ.get("COURTSIDE_MOCAP", ROOT / "build" / "mocap"))
CMU_DIR = MOCAP_DIR / "cmu"
UAL_FILES = {
    "ual1": MOCAP_DIR / "ual1" / "AnimationLibrary_Godot_Standard.glb",
    "ual2": MOCAP_DIR / "ual2" / "UAL2_Standard.glb",
}
CMU_SCALE = 0.056444    # CMU units are 1/0.45 inch
FPS = 30.0

SIDES = (("l", "Left", "L"), ("r", "Right", "R"))


def _sided(table):
    out = {}
    for tgt, src in table.items():
        if "{s}" in tgt:
            for s, cmu, ual in SIDES:
                out[tgt.format(s=s)] = src.format(S=cmu, U=ual)
        else:
            out[tgt] = src
    return out


CMU_MAP = _sided({
    "pelvis": "Hips", "spine_01": "LowerBack", "spine_02": "Spine", "spine_03": "Spine1",
    "neck_01": "Neck", "head": "Head",
    "clavicle_{s}": "{S}Shoulder", "upperarm_{s}": "{S}Arm", "lowerarm_{s}": "{S}ForeArm",
    "hand_{s}": "{S}Hand",
    "thigh_{s}": "{S}UpLeg", "calf_{s}": "{S}Leg", "foot_{s}": "{S}Foot", "ball_{s}": "{S}ToeBase",
})
UAL_MAP = _sided({
    "pelvis": "DEF-hips", "spine_01": "DEF-spine.001", "spine_02": "DEF-spine.002",
    "spine_03": "DEF-spine.003", "neck_01": "DEF-neck", "head": "DEF-head",
    "clavicle_{s}": "DEF-shoulder.{U}", "upperarm_{s}": "DEF-upper_arm.{U}",
    "lowerarm_{s}": "DEF-forearm.{U}", "hand_{s}": "DEF-hand.{U}",
    "thigh_{s}": "DEF-thigh.{U}", "calf_{s}": "DEF-shin.{U}", "foot_{s}": "DEF-foot.{U}",
    "ball_{s}": "DEF-toe.{U}",
    **{f"{f}_0{i}_{{s}}": f"DEF-f_{f}.0{i}.{{U}}" for f in ("index", "middle", "ring", "pinky") for i in (1, 2, 3)},
    **{f"thumb_0{i}_{{s}}": f"DEF-thumb.0{i}.{{U}}" for i in (1, 2, 3)},
})
# Quaternius UAL2 ships a UE-style rig: same names as ours except the head.
UE_MAP = {n: n for n in UAL_MAP}
UE_MAP["head"] = "Head"
# Source bone whose head gives the reference direction of a bone that has no single child.
CMU_DIR_CHILD = _sided({"hand_{s}": "{S}HandIndex1", "spine_03": "Neck", "pelvis": "LowerBack",
                        "head": None, "foot_{s}": "{S}ToeBase"})
UAL_DIR_CHILD = _sided({"hand_{s}": "DEF-f_middle.01.{U}", "spine_03": "DEF-neck", "pelvis": "DEF-spine.001"})
UE_DIR_CHILD = {"hand_l": "middle_01_l", "hand_r": "middle_01_r", "spine_03": "neck_01", "pelvis": "spine_01"}

SWING_PREFIX = ("upperarm", "lowerarm", "hand", "thigh", "calf", "foot", "ball",
                "index", "middle", "ring", "pinky", "thumb")
FINGER_PREFIX = ("index", "middle", "ring", "pinky", "thumb")
BONE_GROUPS = {
    "legs": ["pelvis", "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"],
    "spine": ["spine_01", "spine_02", "spine_03", "neck_01", "head"],
    "arm_l": ["clavicle_l", "upperarm_l", "lowerarm_l", "hand_l"],
    "arm_r": ["clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"],
}
BONE_GROUPS["arms"] = BONE_GROUPS["arm_l"] + BONE_GROUPS["arm_r"]
BONE_GROUPS["upper"] = BONE_GROUPS["spine"] + BONE_GROUPS["arms"]


def mirror_name(n):
    if n.endswith("_l"):
        return n[:-2] + "_r"
    if n.endswith("_r"):
        return n[:-2] + "_l"
    return n


def yaw_of(fwd):
    return math.atan2(fwd.x, -fwd.y)     # 0 when facing -Y, + when turning toward +X


def yaw_matrix(a):
    return Matrix.Rotation(-a, 3, "Z")   # rotates a heading of yaw `a` back to -Y


class Source:
    """One loaded source armature with its animation; samples world-space bone matrices."""

    _loaded = {}

    def __init__(self, spec):
        kind, name = spec.split(":", 1)
        self.kind, self.name = kind, name
        if kind == "cmu":
            self.map, self.dir_child = CMU_MAP, CMU_DIR_CHILD
            subj = name.split("_")[0].zfill(3)
            path = CMU_DIR / "data" / subj / f"{name}.bvh"
            key = str(path)
            if key not in Source._loaded:
                bpy.ops.import_anim.bvh(filepath=str(path), global_scale=CMU_SCALE, frame_start=0,
                                        use_fps_scale=False, update_scene_fps=False,
                                        update_scene_duration=False, use_cyclic=False)
                Source._loaded[key] = bpy.context.object
            self.arm = Source._loaded[key]
            self.fps = 120.0
            act = self.arm.animation_data.action
            self.frames = (0, int(act.frame_range[1]))
            self.ref_frame = 0
        else:
            self.map, self.dir_child = (UE_MAP, UE_DIR_CHILD) if kind == "ual2" else (UAL_MAP, UAL_DIR_CHILD)
            path = UAL_FILES[kind]
            key = str(path)
            if key not in Source._loaded:
                before = set(bpy.data.objects)
                acts_before = set(bpy.data.actions)
                bpy.ops.import_scene.gltf(filepath=str(path))
                for a in set(bpy.data.actions) - acts_before:
                    a.name = kind + ":" + a.name.split(".")[0] if a.name[-4:-3] == "." else kind + ":" + a.name
                arm = next(o for o in set(bpy.data.objects) - before if o.type == "ARMATURE")
                for o in set(bpy.data.objects) - before:
                    if o.type == "MESH":
                        o.hide_viewport = True
                Source._loaded[key] = arm
            self.arm = Source._loaded[key]
            self.fps = float(bpy.context.scene.render.fps)
            self.action = bpy.data.actions[kind + ":" + name]
            self.ref_action = bpy.data.actions.get(kind + ":A_TPose")
            self.frames = (int(self.action.frame_range[0]), int(self.action.frame_range[1]))
            self.ref_frame = None
        self._ref = None

    def _use(self, action):
        if self.kind == "cmu":
            return
        ad = self.arm.animation_data or self.arm.animation_data_create()
        if ad.action != action:
            ad.action = action
            if hasattr(ad, "action_slot") and len(action.slots):
                ad.action_slot = action.slots[0]

    def _read(self, frame):
        scn = bpy.context.scene
        f = int(math.floor(frame))
        scn.frame_set(f, subframe=frame - f)
        mw = self.arm.matrix_world
        out = {}
        for tgt, src in self.map.items():
            pb = self.arm.pose.bones.get(src)
            if pb is None:
                continue
            out[tgt] = mw @ pb.matrix
        out["_heads"] = {pb.name: mw @ pb.head for pb in self.arm.pose.bones}
        out["_tails"] = {pb.name: mw @ pb.tail for pb in self.arm.pose.bones}
        return out

    def reference(self):
        if self._ref is None:
            if self.kind == "cmu":
                self._ref = self._read(self.ref_frame)
            else:
                self._use(self.ref_action)
                self._ref = self._read(self.ref_action.frame_range[0])
        return self._ref

    def sample(self, frame):
        if self.kind != "cmu":
            self._use(self.action)
        return self._read(frame)

    def bone_dir(self, pose, tgt):
        src = self.map[tgt]
        child = self.dir_child.get(tgt, "")
        head = pose["_heads"][src]
        if child and child in pose["_heads"]:
            d = pose["_heads"][child] - head
        else:
            d = pose["_tails"][src] - head
        if d.length < 1e-4:
            return None
        return d.normalized()

    def facing(self, pose):
        """Horizontal forward vector of the character in this pose."""
        l, r = self.map["thigh_l"], self.map["thigh_r"]
        left = pose["_heads"][l] - pose["_heads"][r]
        left.z = 0
        fwd = left.normalized().cross(Vector((0, 0, 1)))
        return fwd.normalized()

    def hips(self, pose):
        return pose["pelvis"].translation.copy()

    def time_to_frame(self, t):
        return self.frames[0] + t * self.fps

    def frame_to_time(self, f):
        return (f - self.frames[0]) / self.fps


class Target:
    """The Courtside rig: rest data and conversion from world rotations to pose channels."""

    def __init__(self, arm):
        self.arm = arm
        self.bones = [b.name for b in arm.data.bones]
        self.parent = {b.name: (b.parent.name if b.parent else None) for b in arm.data.bones}
        self.rest = {b.name: b.matrix_local.copy() for b in arm.data.bones}
        self.rest_rot = {n: m.to_3x3().normalized() for n, m in self.rest.items()}
        self.dir = {b.name: (b.tail_local - b.head_local).normalized() for b in arm.data.bones}
        self.pelvis_h = self.rest["pelvis"].translation.z
        # rest-relative local rotation (parent^-1 * bone)
        self.rel = {}
        for n in self.bones:
            p = self.parent[n]
            self.rel[n] = (self.rest_rot[p].inverted() @ self.rest_rot[n]) if p else self.rest_rot[n]

    def local_pose(self, world_rot, pelvis_pos):
        """world_rot: bone -> 3x3 armature-space rotation for mapped bones. Unmapped bones keep
        their rest relation to the parent. Returns (bone -> Quaternion, pelvis location)."""
        full = {}
        quats = {}
        for n in self.bones:
            p = self.parent[n]
            pw = full[p] if p else Matrix.Identity(3)
            w = world_rot.get(n)
            if w is None:
                w = pw @ self.rel[n]
            full[n] = w
            local = self.rel[n].inverted() @ (pw.inverted() @ w)
            quats[n] = local.to_quaternion().normalized()
        loc = Vector((0, 0, 0))
        if pelvis_pos is not None:
            loc = self.rest_rot["pelvis"].inverted() @ (pelvis_pos - self.rest["pelvis"].translation)
        return quats, loc


def swing(a, b):
    """Shortest rotation taking direction a onto direction b."""
    return a.rotation_difference(b).to_matrix()


class Retarget:
    def __init__(self, target, source):
        self.t, self.s = target, source
        ref = source.reference()
        self.ref_rot = {n: m.to_3x3().normalized() for n, m in ref.items() if not n.startswith("_")}
        yaw = yaw_of(source.facing(ref))
        self.face = yaw_matrix(yaw)
        self.face_inv = self.face.inverted()
        self.scale = target.pelvis_h / max(0.3, source.hips(ref).z)
        # target reference: rest swung to the source's T-pose bone directions
        self.t_ref = {}
        for n in self.ref_rot:
            if n not in target.rest_rot:
                continue
            d = source.bone_dir(ref, n) if n.startswith(SWING_PREFIX) else None
            if d is None:
                # torso/head: both skeletons stand upright in their reference poses
                self.t_ref[n] = target.rest_rot[n]
            else:
                self.t_ref[n] = swing(target.dir[n], self.face @ d) @ target.rest_rot[n]
        self.ref_hips = source.hips(ref)

    def world(self, pose):
        """Target world rotations + hips position (source space aligned to target facing)."""
        out = {}
        for n, r0 in self.ref_rot.items():
            if n not in self.t_ref:
                continue
            r = pose[n].to_3x3().normalized()
            d = self.face @ (r @ r0.inverted()) @ self.face_inv
            out[n] = d @ self.t_ref[n]
        hips = self.face @ self.s.hips(pose) * self.scale
        fwd = self.face @ self.s.facing(pose)
        return out, hips, fwd


def mirror_world(world, hips, target):
    """Reflect a pose across the character's sagittal plane (x -> -x)."""
    S = Matrix.Diagonal((-1, 1, 1))
    out = {}
    for n, w in world.items():
        m = mirror_name(n)
        if m not in target.rest_rot or n not in target.rest_rot:
            continue
        delta = w @ target.rest_rot[n].inverted()
        out[m] = (S @ delta @ S) @ target.rest_rot[m]
    return out, Vector((-hips.x, hips.y, hips.z))


def smooth(values, window):
    if window <= 1:
        return list(values)
    n = len(values)
    h = window // 2
    out = []
    for i in range(n):
        a, b = max(0, i - h), min(n, i + h + 1)
        acc = values[a] * 0
        for v in values[a:b]:
            acc = acc + v
        out.append(acc / (b - a))
    return out


def unwrap(angles):
    out = [angles[0]]
    for a in angles[1:]:
        prev = out[-1]
        while a - prev > math.pi:
            a -= 2 * math.pi
        while a - prev < -math.pi:
            a += 2 * math.pi
        out.append(a)
    return out
