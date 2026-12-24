"""Builds the arena props as glb files in assets/props/ (all original geometry):

  ball.glb         size-7 basketball: seam channels + pebble normal map (generated here)
  hoop.glb         rim, net hooks, breakaway flange, backboard frame, padding,
                   shot-clock housing and stanchion. Local frame: origin = rim center,
                   +X toward the backboard (Godot turns it around for the other end).
  fan_hi.glb       seated spectator (~200 tris) for the lower bowl and floor seats
  fan_lo.glb       cheaper spectator (~70 tris) for the upper tier
  chair.glb        courtside / bench chair
  scorer_table.glb scorer's table shell (the LED front is drawn by the game)

Crowd meshes carry part ids in UV: u = arm weight (0 body, 0.5 upper arm, 1 forearm/hand),
v = part (0 shirt, 0.33 pants, 0.66 skin, 1 hair). shaders/crowd.gdshader colors them.
Glass, net, clocks and LED faces stay procedural in the game.

Run:  python tools/blender/build_props.py      (bpy module)  or  blender -b -P ...
"""
import math
import pathlib
import sys

import bpy  # noqa: I001  (bpy before bmesh)
import bmesh
import numpy as np
from mathutils import Matrix, Vector

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "props"
FT = 0.3048
IN = FT / 12.0
RIM_R = 9.0 * IN                       # inner radius
RIM_TUBE = 0.008
BOARD_DX = 15.0 * IN                   # rim center -> backboard face
BOARD_W, BOARD_H = 6.0 * FT, 3.5 * FT
BOARD_BOTTOM = 9.5 * FT - 10.0 * FT    # relative to rim height
FLOOR = -10.0 * FT
BALL_R = 4.7 * IN


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, color, rough=0.5, metal=0.0, image=None, normal=None):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if image:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if normal:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = normal
        normal.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(tex.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def new_obj(name, bm, mat=None):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    if mat:
        me.materials.append(mat)
    return ob


def box(name, size, loc, mat, bevel=0.0, segs=2, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if rot is not None:
        bmesh.ops.rotate(bm, cent=Vector(), matrix=rot, verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(loc), verts=bm.verts)
    ob = new_obj(name, bm, mat)
    if bevel > 0:
        mod = ob.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = segs
        mod.limit_method = "NONE"
        apply_modifiers(ob)
    shade_auto(ob)
    return ob


def cylinder(name, r, depth, loc, mat, segs=16, axis="Z"):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=r, radius2=r, depth=depth)
    if axis == "X":
        bmesh.ops.rotate(bm, cent=Vector(), matrix=Matrix.Rotation(math.pi / 2, 3, "Y"), verts=bm.verts)
    elif axis == "Y":
        bmesh.ops.rotate(bm, cent=Vector(), matrix=Matrix.Rotation(math.pi / 2, 3, "X"), verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(loc), verts=bm.verts)
    ob = new_obj(name, bm, mat)
    shade_auto(ob)
    return ob


def apply_modifiers(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev)
    ob.modifiers.clear()
    old = ob.data
    ob.data = me
    bpy.data.meshes.remove(old)


def shade_auto(ob, angle=40):
    for p in ob.data.polygons:
        p.use_smooth = True
    try:
        mod = ob.modifiers.new("smooth", "SMOOTH_BY_ANGLE")
        mod["Input_1"] = math.radians(angle)
        apply_modifiers(ob)
    except Exception:
        pass


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    return ob


def tube_path(name, pts, radius, mat, square=False):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    sp = cu.splines.new("BEZIER")
    sp.bezier_points.add(len(pts) - 1)
    for bp, p in zip(sp.bezier_points, pts):
        bp.co = Vector(p)
        bp.handle_left_type = bp.handle_right_type = "AUTO"
    cu.bevel_depth = radius
    cu.bevel_resolution = 0 if square else 2
    cu.resolution_u = 8
    ob = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    mo = bpy.data.objects.new(name + "_m", me)
    bpy.context.collection.objects.link(mo)
    bpy.data.objects.remove(ob)
    me.materials.clear()
    me.materials.append(mat)
    shade_auto(mo)
    return mo


def export(path, objs):
    OUT.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True, export_materials="EXPORT",
                              export_image_format="AUTO", export_animations=False)
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs if o.type == "MESH")
    print(f"wrote {path.name}: {tris} tris, {path.stat().st_size / 1024:.0f} KB")


# --- ball --------------------------------------------------------------------------------

def ball_textures(w=1024, h=512):
    lon = (np.arange(w) + 0.5) / w * 2 * np.pi - np.pi
    lat = np.pi / 2 - (np.arange(h) + 0.5) / h * np.pi
    lon, lat = np.meshgrid(lon, lat)
    x = np.cos(lat) * np.cos(lon)
    y = np.cos(lat) * np.sin(lon)
    z = np.sin(lat)
    width = 0.022
    # Two perpendicular great circles + two curved channels (small circles around +/-X).
    d = np.minimum(np.abs(y), np.abs(z))
    curve = np.abs(np.abs(x) - 0.70)
    d = np.minimum(d, curve * 1.15)
    seam = np.clip(1.0 - (d - width * 0.5) / (width * 0.5), 0, 1)
    rng = np.random.default_rng(7)
    # Pebbles: a jittered dot field on the sphere surface (via the equirect), blurred.
    bumps = np.zeros((h, w), np.float32)
    n = 60000
    u = rng.random(n)
    v = np.arccos(2 * rng.random(n) - 1)
    px = (u * w).astype(int) % w
    py = (v / np.pi * h).astype(int).clip(0, h - 1)
    bumps[py, px] = 1.0
    from PIL import Image, ImageFilter
    bimg = Image.fromarray((bumps * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.1))
    height = np.asarray(bimg, np.float32) / 255.0
    height = height / max(1e-6, height.max()) * (1 - seam) - seam * 1.5
    gy, gx = np.gradient(height)
    nx, ny = -gx * 3.0, -gy * 3.0
    nz = np.ones_like(nx)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    normal = np.stack([nx / ln * 0.5 + 0.5, -ny / ln * 0.5 + 0.5, nz / ln * 0.5 + 0.5], -1)
    leather = np.array([0.80, 0.33, 0.11]) * (0.93 + 0.07 * rng.random((h, w, 1)))
    col = leather * (1 - seam[..., None]) + np.array([0.04, 0.03, 0.03]) * seam[..., None]
    out = []
    for name, arr in (("ball_albedo", col), ("ball_normal", normal)):
        img = bpy.data.images.new(name, w, h, alpha=False)
        rgba = np.concatenate([arr, np.ones((h, w, 1))], -1)[::-1].astype(np.float32)
        img.pixels.foreach_set(rgba.ravel())
        img.file_format = "PNG"
        img.pack()
        out.append(img)
    return out


def build_ball():
    reset()
    alb, nrm = ball_textures()
    m = material("Ball", (1, 1, 1), rough=0.72, image=alb, normal=nrm)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=20, radius=BALL_R, calc_uvs=True)
    ob = new_obj("Ball", bm, m)
    for p in ob.data.polygons:
        p.use_smooth = True
    export(OUT / "ball.glb", [ob])


# --- hoop --------------------------------------------------------------------------------

def build_hoop():
    reset()
    rim_m = material("Rim", (0.95, 0.30, 0.06), rough=0.35, metal=0.6)
    steel = material("Steel", (0.05, 0.05, 0.055), rough=0.45, metal=0.5)
    frame = material("Frame", (0.75, 0.76, 0.78), rough=0.3, metal=0.8)
    pad = material("Pad", (0.1, 0.2, 0.6), rough=0.75)
    parts = []
    # Rim: torus + 12 net hooks + flange plate + breakaway spring housing.
    bpy.ops.mesh.primitive_torus_add(major_radius=RIM_R + RIM_TUBE, minor_radius=RIM_TUBE,
                                     major_segments=48, minor_segments=8)
    rim = bpy.context.object
    rim.name = "Rim"
    rim.data.materials.append(rim_m)
    shade_auto(rim)
    parts.append(rim)
    for i in range(12):
        a = i / 12 * 2 * math.pi
        r = RIM_R + RIM_TUBE
        parts.append(box("hook%d" % i, (0.006, 0.012, 0.03), (math.cos(a) * r, math.sin(a) * r, -0.018), rim_m,
                         rot=Matrix.Rotation(a, 3, "Z")))
    flange_len = BOARD_DX - RIM_R - 0.01
    parts.append(box("flange", (flange_len, 0.11, 0.012), (RIM_R + flange_len / 2 + 0.005, 0, -0.004), rim_m, 0.003))
    parts.append(box("spring", (0.07, 0.13, 0.075), (BOARD_DX - 0.045, 0, -0.03), rim_m, 0.01))
    parts.append(box("plate", (0.012, 0.2, 0.16), (BOARD_DX - 0.006, 0, -0.03), steel, 0.003))
    # Backboard frame behind the glass (glass itself is drawn by the game).
    bx = BOARD_DX + 0.03
    cy = BOARD_BOTTOM + BOARD_H / 2
    t = 0.035
    for zz in (BOARD_BOTTOM - t / 2 + 0.01, BOARD_BOTTOM + BOARD_H - 0.01 + t / 2):
        parts.append(box("frame_h", (0.04, BOARD_W + 0.04, t), (bx, 0, zz), frame, 0.006))
    for yy in (-BOARD_W / 2 - 0.005, BOARD_W / 2 + 0.005):
        parts.append(box("frame_v", (0.04, t, BOARD_H + 0.02), (bx, yy, cy), frame, 0.006))
    parts.append(box("frame_back_v", (0.05, 0.08, BOARD_H * 0.9), (bx + 0.04, 0, cy), steel, 0.01))
    parts.append(box("frame_back_h", (0.05, BOARD_W * 0.8, 0.08), (bx + 0.04, 0, cy), steel, 0.01))
    # Padding: rounded bar along the bottom edge, wrapping up both sides.
    pads = [box("pad_bottom", (0.10, BOARD_W + 0.06, 0.075), (BOARD_DX + 0.025, 0, BOARD_BOTTOM - 0.03), pad, 0.03, 3)]
    for yy in (-1, 1):
        pads.append(box("pad_side", (0.10, 0.06, 0.38), (BOARD_DX + 0.025, yy * (BOARD_W / 2 + 0.02),
                                                        BOARD_BOTTOM + 0.16), pad, 0.025, 3))
    # Shot-clock housing on top of the board.
    top = BOARD_BOTTOM + BOARD_H
    parts.append(box("clock_housing", (0.2, 0.95, 0.46), (BOARD_DX + 0.12, 0, top + 0.27), steel, 0.025, 2))
    parts.append(box("clock_bracket", (0.12, 0.1, 0.1), (BOARD_DX + 0.12, 0, top + 0.02), steel))
    # Stanchion: padded base, post, curved boom arm with a truss brace.
    base_x = BOARD_DX + 11.0 * FT
    pads.append(box("base_pad", (5.0 * FT, 6.0 * FT, 3.6 * FT), (base_x, 0, FLOOR + 1.8 * FT), pad, 0.12, 4))
    post_x = base_x + 1.0 * FT
    arm_y = 12.6 * FT - 10.0 * FT
    parts.append(box("post", (1.0 * FT, 1.0 * FT, arm_y - (FLOOR + 3.6 * FT)), (post_x, 0, (arm_y + FLOOR + 3.6 * FT) / 2),
                     steel, 0.04))
    pads.append(box("post_pad", (1.25 * FT, 1.25 * FT, 3.2 * FT), (post_x, 0, FLOOR + 3.6 * FT + 1.6 * FT), pad, 0.06, 3))
    parts.append(tube_path("boom", [(post_x, 0, arm_y + 0.05), (post_x - 1.2, 0, arm_y + 0.35),
                                    (BOARD_DX + 0.35, 0, cy + 0.05), (BOARD_DX + 0.08, 0, cy)], 0.11, steel))
    parts.append(tube_path("brace", [(post_x, 0, arm_y - 1.0), (post_x - 1.4, 0, arm_y - 0.25),
                                     (BOARD_DX + 0.5, 0, cy - 0.15)], 0.05, steel))
    hoop = join(parts, "HoopSteel")
    padding = join(pads, "HoopPad")
    export(OUT / "hoop.glb", [hoop, padding])


# --- crowd ---------------------------------------------------------------------------------

PART_V = {"shirt": 0.0, "pants": 0.33, "skin": 0.66, "hair": 1.0}


def tag_uv(ob, arm, part):
    me = ob.data
    uv = me.uv_layers.new(name="UVMap") if not me.uv_layers else me.uv_layers[0]
    for loop in me.loops:
        uv.data[loop.index].uv = (arm, PART_V[part])


def fan(hi=True):
    reset()
    m = material("Fan", (0.8, 0.8, 0.8), rough=0.9)
    parts = []

    def add(ob, arm, part):
        tag_uv(ob, arm, part)
        parts.append(ob)

    # Mesh front is Blender -Y (Godot +Z). Origin at the seat surface.
    add(box("torso", (0.40, 0.22, 0.52), (0, 0.02, 0.27), m, rot=None), 0, "shirt")
    add(box("hips", (0.38, 0.30, 0.12), (0, -0.02, 0.06), m), 0, "pants")
    if hi:
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=6, radius=0.105)
        bmesh.ops.scale(bm, vec=Vector((0.9, 1.0, 1.1)), verts=bm.verts)
        bmesh.ops.translate(bm, vec=Vector((0, 0.0, 0.67)), verts=bm.verts)
        add(new_obj("head", bm, m), 0, "skin")
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=4, radius=0.112)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < 0.0], context="VERTS")
        bmesh.ops.scale(bm, vec=Vector((0.92, 1.02, 1.0)), verts=bm.verts)
        bmesh.ops.translate(bm, vec=Vector((0, 0.012, 0.69)), verts=bm.verts)
        add(new_obj("hair", bm, m), 0, "hair")
        add(box("neck", (0.09, 0.09, 0.08), (0, 0.01, 0.56), m), 0, "skin")
        for s in (-1, 1):
            add(box("upper_arm", (0.09, 0.10, 0.28), (s * 0.245, 0.0, 0.38), m), 0.5, "shirt")
            add(box("forearm", (0.075, 0.26, 0.075), (s * 0.24, -0.12, 0.22), m), 1.0, "skin")
            add(box("thigh", (0.15, 0.42, 0.14), (s * 0.1, -0.2, 0.06), m), 0, "pants")
            add(box("shin", (0.12, 0.12, 0.42), (s * 0.1, -0.38, -0.16), m), 0, "pants")
            add(box("shoe", (0.11, 0.22, 0.07), (s * 0.1, -0.43, -0.38), m), 0, "hair")
    else:
        add(box("head", (0.18, 0.2, 0.22), (0, 0.0, 0.67), m), 0, "skin")
        for s in (-1, 1):
            add(box("arm", (0.08, 0.26, 0.08), (s * 0.24, -0.08, 0.3), m), 1.0, "shirt")
        add(box("legs", (0.36, 0.42, 0.14), (0, -0.2, 0.06), m), 0, "pants")
    ob = join(parts, "Fan")
    for p in ob.data.polygons:
        p.use_smooth = False
    export(OUT / ("fan_hi.glb" if hi else "fan_lo.glb"), [ob])


# --- courtside ----------------------------------------------------------------------------

def build_chair():
    reset()
    seat = material("Seat", (0.12, 0.12, 0.14), rough=0.6)
    legs = material("Legs", (0.6, 0.6, 0.62), rough=0.3, metal=0.8)
    parts = [box("seat", (0.46, 0.44, 0.07), (0, 0, 0.47), seat, 0.02),
             box("back", (0.46, 0.06, 0.42), (0, 0.22, 0.75), seat, 0.02,
                 rot=Matrix.Rotation(math.radians(-8), 3, "X"))]
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(box("leg", (0.025, 0.025, 0.46), (sx * 0.2, sy * 0.19, 0.23), legs))
    export(OUT / "chair.glb", [join(parts, "Chair")])


def build_stadium_seat():
    """Bowl seat: pan + back on a pedestal, ~40 tris (instanced ~10k times)."""
    reset()
    m = material("StadiumSeat", (0.5, 0.5, 0.5), rough=0.55)
    parts = [box("pan", (0.46, 0.40, 0.05), (0, -0.02, 0.42), m),
             box("back", (0.46, 0.04, 0.40), (0, 0.2, 0.66), m, rot=Matrix.Rotation(math.radians(-10), 3, "X")),
             box("pedestal", (0.06, 0.06, 0.4), (0, 0.12, 0.2), m)]
    export(OUT / "stadium_seat.glb", [join(parts, "StadiumSeat")])


def build_table():
    reset()
    dark = material("Table", (0.06, 0.06, 0.07), rough=0.5)
    top = material("TableTop", (0.15, 0.15, 0.17), rough=0.35)
    L = 32.0 * FT
    parts = [box("top", (L + 0.1, 2.6 * FT, 0.05), (0, 0.05, 2.6 * FT), top, 0.01),
             box("body", (L, 2.3 * FT, 2.5 * FT), (0, 0.12, 1.25 * FT), dark, 0.02),
             box("kick", (L - 0.1, 2.0 * FT, 0.12), (0, 0.15, 0.06), dark)]
    for i in range(8):
        parts.append(box("monitor", (0.5, 0.05, 0.32), (-L / 2 + 0.9 + i * (L - 1.8) / 7, 0.28, 2.6 * FT + 0.2), dark, 0.01,
                         rot=Matrix.Rotation(math.radians(15), 3, "X")))
    export(OUT / "scorer_table.glb", [join(parts, "ScorerTable")])


def build_wood():
    """Tileable maple grain strip (u along the board, v across) for the court shader:
    long wavy growth lines, flecks and a little figure. Grayscale, 1024x128."""
    from PIL import Image
    w, h = 1024, 128
    rng = np.random.default_rng(3)
    x = np.arange(w)[None, :] / w
    y = np.arange(h)[:, None] / h
    val = np.zeros((h, w), np.float32)
    for k in range(14):
        freq = rng.integers(1, 4)
        phase = rng.random() * 2 * np.pi
        amp = 0.04 + rng.random() * 0.08
        center = rng.random()
        wav = center + amp * np.sin(2 * np.pi * freq * x + phase)
        d = np.abs(((y - wav) + 0.5) % 1.0 - 0.5)
        val += np.exp(-(d / (0.006 + rng.random() * 0.01)) ** 2) * (0.35 + rng.random() * 0.4)
    fleck = (rng.random((h, w)) > 0.9985).astype(np.float32)
    val += fleck * 0.8
    fig = 0.5 + 0.5 * np.sin(2 * np.pi * (x * 37 + 0.3 * np.sin(2 * np.pi * y * 3)))
    val += fig * 0.08
    val = (val - val.min()) / (val.max() - val.min())
    Image.fromarray((255 - val * 150).astype(np.uint8), "L").save(OUT / "court_wood.png")
    print("wrote court_wood.png")


def main():
    build_wood()
    build_ball()
    build_hoop()
    fan(True)
    fan(False)
    build_chair()
    build_stadium_seat()
    build_table()


if __name__ == "__main__":
    main()
