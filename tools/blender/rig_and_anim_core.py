"""Core 26-bone Humanoid Armature, Analytical Smooth Skinning, Sculpted Dark-Fantasy
Anatomy Mesh Builders, and Bezier Keyframe Combat Animation Baker for Blender 5.1.2.

Coordinate convention (Blender Z-up -> glTF/Godot Y-up):
  Blender (X, Y, Z) -> Godot (X, Z, -Y)
  Characters face Blender -Y == Godot +Z.
  Left = +X, Right = -X, Up = +Z, Back = +Y.

Deterministic Pose-Space Bone Axes (set via explicit align_roll):
  - Upward trunk bones (Hips, Spine, Chest, Neck, Head):
      +Y = Up (+Z), +X = Left (+X), +Z = Forward (-Y)
      rot_x > 0 bends FORWARD; rot_x < 0 arches BACKWARD
      rot_y > 0 twists LEFT;   rot_y < 0 twists RIGHT
      rot_z > 0 leans RIGHT;   rot_z < 0 leans LEFT
  - Downward limb/cloth bones (UpperArm, Forearm, Hand, Thigh, Shin, Cape_01..04, CoatTail_*):
      +Y = Down (-Z), +X = Left (+X), +Z = Back (+Y)
      rot_x < 0 swings FORWARD / flexes ELBOW forward; rot_x > 0 swings BACKWARD / flexes KNEE backward / lifts CAPE back
      rot_y > 0 twists inward/outward cleanly around limb axis
      rot_z < 0 abducts LEFT arm outward (+X); rot_z > 0 abducts RIGHT arm outward (-X)
  - Foot bones (Foot.L/R):
      +Y = Forward (-Y), +Z = Up (+Z), +X = Right (-X)
  - Weapon bone (Weapon.R):
      +Y = Forward (-Y, along blade), +Z = Up (+Z)
"""
import math
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler


# ---------------------------------------------------------------------------
# Scene & Material Helpers
# ---------------------------------------------------------------------------

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, color=(0.3, 0.3, 0.35), metallic: float = 0.0, roughness: float = 0.65,
             emission=None, emission_strength: float = 0.0):
    mat = bpy.data.materials.get(name)
    if mat is not None:
        return mat
    mat = bpy.data.materials.new(name=name)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
        bsdf.inputs["Metallic"].default_value = float(metallic)
        bsdf.inputs["Roughness"].default_value = float(roughness)
        if emission is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
            bsdf.inputs["Emission Strength"].default_value = float(emission_strength)
    return mat


def _assign_smart_uv(bm: bmesh.types.BMesh, scale: float = 1.6):
    uv_layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                loop[uv_layer].uv = (co.x * scale, co.y * scale)
            elif ax >= ay and ax >= az:
                loop[uv_layer].uv = (co.y * scale, co.z * scale)
            else:
                loop[uv_layer].uv = (co.x * scale, co.z * scale)


def finalize_skinned_mesh(name: str, bm: bmesh.types.BMesh, mat, arm_obj,
                          weight_fn, smooth: bool = True, uv_scale: float = 1.8):
    """Builds a triangulated mesh in world space, attaches an Armature modifier to arm_obj,
    and assigns deterministic normalized vertex weights via weight_fn(vert_co) -> dict[bone_name, weight]."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _assign_smart_uv(bm, scale=uv_scale)
    bmesh.ops.triangulate(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    if smooth:
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if mat is not None:
        obj.data.materials.append(mat)

    obj.parent = arm_obj
    mod = obj.modifiers.new(name="Armature", type='ARMATURE')
    mod.object = arm_obj

    vgroups = {}
    for v in mesh.vertices:
        wdict = weight_fn(v.co)
        # Filter tiny weights, keep top 4, normalize to 1.0 for clean GPU skinning
        items = [(bn, float(w)) for bn, w in wdict.items() if w > 0.002]
        if not items:
            items = [("Hips", 1.0)]
        items.sort(key=lambda kv: kv[1], reverse=True)
        items = items[:4]
        total = sum(w for _, w in items)
        if total <= 1e-6:
            items = [("Hips", 1.0)]
            total = 1.0
        for bn, w in items:
            vg = vgroups.get(bn)
            if vg is None:
                vg = obj.vertex_groups.new(name=bn)
                vgroups[bn] = vg
            vg.add([v.index], w / total, 'REPLACE')
    return obj


def make_bone_socket(name: str, arm_obj, bone_name: str, local_offset=(0.0, 0.0, 0.0)):
    """Creates a named Empty parented to a specific bone so Godot imports a BoneAttachment3D /
    named marker preserving all gameplay & test node contracts (WeaponPivot, ArmorShell, etc.)."""
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.parent = arm_obj
    obj.parent_type = 'BONE'
    obj.parent_bone = bone_name
    # Note: In Blender, BONE parenting originates at the bone's TAIL in bone space.
    obj.location = local_offset
    return obj


def attach_rigid_mesh_to_bone(name: str, bm: bmesh.types.BMesh, mat, arm_obj, bone_name: str,
                              smooth: bool = True, uv_scale: float = 1.8):
    """Skins a rigid armor/weapon/prop mesh in world space 100% to a single bone (zero stretching!)."""
    return finalize_skinned_mesh(
        name, bm, mat, arm_obj,
        lambda _co, bn=bone_name: {bn: 1.0},
        smooth=smooth, uv_scale=uv_scale
    )


# ---------------------------------------------------------------------------
# Smooth Hermite Weight Blending Utilities
# ---------------------------------------------------------------------------

def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if abs(edge1 - edge0) < 1e-6:
        return 1.0 if x >= edge1 else 0.0
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def make_chain_weight_fn(bone_z_pairs, blend_half_width: float = 0.075):
    """Creates a smooth weight mapper along world Z for vertical chains (trunk, arms, legs, cape).
    bone_z_pairs: ordered list of (bone_name, z_start, z_end) in increasing or decreasing Z order.
    """
    def _w(co: Vector):
        z = co.z
        weights = {}
        n = len(bone_z_pairs)
        for i, (bn, z0, z1) in enumerate(bone_z_pairs):
            lo, hi = min(z0, z1), max(z0, z1)
            # Distance outside [lo, hi]
            if lo <= z <= hi:
                d = 0.0
            else:
                d = min(abs(z - lo), abs(z - hi))
            w = 1.0 - smoothstep(0.0, blend_half_width * 2.0, d)
            if w > 0.001:
                weights[bn] = weights.get(bn, 0.0) + w
        if not weights:
            # Clamp to nearest end bone
            best_bn = bone_z_pairs[0][0]
            best_d = 1e9
            for bn, z0, z1 in bone_z_pairs:
                mid = 0.5 * (z0 + z1)
                if abs(z - mid) < best_d:
                    best_d = abs(z - mid)
                    best_bn = bn
            weights[best_bn] = 1.0
        return weights
    return _w


# ---------------------------------------------------------------------------
# Standard 26-Bone Humanoid Action-RPG Armature Builder
# ---------------------------------------------------------------------------

def create_humanoid_armature(name: str = "HeroRig", scale: float = 1.0,
                             shoulder_w: float = 0.21, hip_w: float = 0.115,
                             has_legs: bool = True, has_cape: bool = True,
                             has_coattails: bool = True, floating_z: float = 0.0):
    """Builds a clean 26-bone humanoid Armature with deterministic pose-space axes.
    Returns (arm_obj, joint_coords_dict) where joint_coords_dict gives exact world positions
    so mesh builders & skinning weights align 100% with bone joints!
    """
    s = scale
    fz = floating_z

    # Exact 7.5-head athletic dark-fantasy human proportions (~1.84m at scale=1.0)
    J = {
        "hips":       Vector((0.0, 0.0, 0.96 * s + fz)),
        "spine":      Vector((0.0, 0.0, 1.12 * s + fz)),
        "chest":      Vector((0.0, 0.0, 1.32 * s + fz)),
        "neck":       Vector((0.0, 0.0, 1.50 * s + fz)),
        "head":       Vector((0.0, -0.005 * s, 1.59 * s + fz)),
        "head_top":   Vector((0.0, -0.005 * s, 1.83 * s + fz)),
        "clav_L":     Vector((0.055 * s, 0.01 * s, 1.44 * s + fz)),
        "shld_L":     Vector((shoulder_w * s, 0.01 * s, 1.44 * s + fz)),
        "elbow_L":    Vector(((shoulder_w + 0.025) * s, 0.02 * s, 1.16 * s + fz)),
        "wrist_L":    Vector(((shoulder_w + 0.03) * s, -0.01 * s, 0.90 * s + fz)),
        "hand_end_L": Vector(((shoulder_w + 0.03) * s, -0.02 * s, 0.78 * s + fz)),
        "clav_R":     Vector((-0.055 * s, 0.01 * s, 1.44 * s + fz)),
        "shld_R":     Vector((-shoulder_w * s, 0.01 * s, 1.44 * s + fz)),
        "elbow_R":    Vector((-(shoulder_w + 0.025) * s, 0.02 * s, 1.16 * s + fz)),
        "wrist_R":    Vector((-(shoulder_w + 0.03) * s, -0.01 * s, 0.90 * s + fz)),
        "hand_end_R": Vector((-(shoulder_w + 0.03) * s, -0.02 * s, 0.78 * s + fz)),
        "hip_L":      Vector((hip_w * s, 0.0, 0.94 * s + fz)),
        "knee_L":     Vector((hip_w * s, -0.015 * s, 0.51 * s + fz)),
        "ankle_L":    Vector((hip_w * s, 0.01 * s, 0.09 * s + fz)),
        "toe_L":      Vector((hip_w * s, -0.15 * s, 0.03 * s + fz)),
        "hip_R":      Vector((-hip_w * s, 0.0, 0.94 * s + fz)),
        "knee_R":     Vector((-hip_w * s, -0.015 * s, 0.51 * s + fz)),
        "ankle_R":    Vector((-hip_w * s, 0.01 * s, 0.09 * s + fz)),
        "toe_R":      Vector((-hip_w * s, -0.15 * s, 0.03 * s + fz)),
        "cape_0":     Vector((0.0, 0.135 * s, 1.44 * s + fz)),
        "cape_1":     Vector((0.0, 0.175 * s, 1.14 * s + fz)),
        "cape_2":     Vector((0.0, 0.220 * s, 0.84 * s + fz)),
        "cape_3":     Vector((0.0, 0.265 * s, 0.54 * s + fz)),
        "cape_4":     Vector((0.0, 0.310 * s, 0.24 * s + fz)),
    }

    arm_data = bpy.data.armatures.new(name + "_Data")
    arm_obj = bpy.data.objects.new(name, arm_data)
    bpy.context.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode='EDIT')
    ebones = arm_data.edit_bones

    def add_bone(bname, head, tail, parent_name=None, align_z=Vector((0.0, -1.0, 0.0)), connected=False):
        b = ebones.new(bname)
        b.head = head
        b.tail = tail
        b.align_roll(align_z)
        if parent_name is not None:
            b.parent = ebones[parent_name]
            b.use_connect = connected
        return b

    # Root at ground origin (enables crisp 360-degree spins & height offsets!)
    add_bone("Root", Vector((0, 0, 0)), Vector((0, 0, 0.25 * s)), None, Vector((0, -1, 0)))
    # Upward trunk chain (+Z = Forward -Y)
    add_bone("Hips",  J["hips"],  J["spine"],    "Root",  Vector((0, -1, 0)))
    add_bone("Spine", J["spine"], J["chest"],    "Hips",  Vector((0, -1, 0)), connected=True)
    add_bone("Chest", J["chest"], J["neck"],     "Spine", Vector((0, -1, 0)), connected=True)
    add_bone("Neck",  J["neck"],  J["head"],     "Chest", Vector((0, -1, 0)), connected=True)
    add_bone("Head",  J["head"],  J["head_top"], "Neck",  Vector((0, -1, 0)), connected=True)

    # Arms (downward limb convention: align +Z to World +Y Back!)
    add_bone("Clavicle.L", J["clav_L"],  J["shld_L"],     "Chest",      Vector((0, 1, 0)))
    add_bone("UpperArm.L", J["shld_L"],  J["elbow_L"],    "Clavicle.L", Vector((0, 1, 0)), connected=True)
    add_bone("Forearm.L",  J["elbow_L"], J["wrist_L"],    "UpperArm.L", Vector((0, 1, 0)), connected=True)
    add_bone("Hand.L",     J["wrist_L"], J["hand_end_L"], "Forearm.L",  Vector((0, 1, 0)), connected=True)

    add_bone("Clavicle.R", J["clav_R"],  J["shld_R"],     "Chest",      Vector((0, 1, 0)))
    add_bone("UpperArm.R", J["shld_R"],  J["elbow_R"],    "Clavicle.R", Vector((0, 1, 0)), connected=True)
    add_bone("Forearm.R",  J["elbow_R"], J["wrist_R"],    "UpperArm.R", Vector((0, 1, 0)), connected=True)
    add_bone("Hand.R",     J["wrist_R"], J["hand_end_R"], "Forearm.R",  Vector((0, 1, 0)), connected=True)

    # Weapon socket bone extending forward (-Y) from Right Hand grip
    wpn_head = J["hand_end_R"] + Vector((0.0, -0.02 * s, 0.03 * s))
    wpn_tail = wpn_head + Vector((0.0, -0.32 * s, 0.0))
    add_bone("Weapon.R", wpn_head, wpn_tail, "Hand.R", Vector((0, 0, 1)))
    J["weapon_R"] = wpn_head

    # Legs (downward limb convention: align +Z to World +Y Back!)
    if has_legs:
        add_bone("Thigh.L", J["hip_L"],   J["knee_L"],  "Hips",    Vector((0, 1, 0)))
        add_bone("Shin.L",  J["knee_L"],  J["ankle_L"], "Thigh.L", Vector((0, 1, 0)), connected=True)
        add_bone("Foot.L",  J["ankle_L"], J["toe_L"],   "Shin.L",  Vector((0, 0, 1)), connected=True)

        add_bone("Thigh.R", J["hip_R"],   J["knee_R"],  "Hips",    Vector((0, 1, 0)))
        add_bone("Shin.R",  J["knee_R"],  J["ankle_R"], "Thigh.R", Vector((0, 1, 0)), connected=True)
        add_bone("Foot.R",  J["ankle_R"], J["toe_R"],   "Shin.R",  Vector((0, 0, 1)), connected=True)

    # 4-Bone Flowing Cloth Cape Chain (align +Z to World +Y Back!)
    if has_cape:
        add_bone("Cape_01", J["cape_0"], J["cape_1"], "Chest",   Vector((0, 1, 0)))
        add_bone("Cape_02", J["cape_1"], J["cape_2"], "Cape_01", Vector((0, 1, 0)), connected=True)
        add_bone("Cape_03", J["cape_2"], J["cape_3"], "Cape_02", Vector((0, 1, 0)), connected=True)
        add_bone("Cape_04", J["cape_3"], J["cape_4"], "Cape_03", Vector((0, 1, 0)), connected=True)

    # 3-Panel Split Coattail Bones (parented to Hips so coattails flare over striding thighs!)
    if has_coattails:
        add_bone("CoatTail_L", Vector((0.16 * s, 0.03 * s, 0.94 * s + fz)),
                 Vector((0.23 * s, 0.06 * s, 0.44 * s + fz)), "Hips", Vector((0, 1, 0)))
        add_bone("CoatTail_R", Vector((-0.16 * s, 0.03 * s, 0.94 * s + fz)),
                 Vector((-0.23 * s, 0.06 * s, 0.44 * s + fz)), "Hips", Vector((0, 1, 0)))
        add_bone("CoatTail_B", Vector((0.0, 0.13 * s, 0.94 * s + fz)),
                 Vector((0.0, 0.21 * s, 0.38 * s + fz)), "Hips", Vector((0, 1, 0)))

    bpy.ops.object.mode_set(mode='OBJECT')

    # Ensure every pose bone uses XYZ Euler for clean deterministic animation authoring
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = 'XYZ'

    return arm_obj, J


# ---------------------------------------------------------------------------
# High-Detail Dark-Fantasy Sculpted Geometry Builders
# ---------------------------------------------------------------------------

def add_bevel_box(bm, size, center=(0, 0, 0), rot=(0, 0, 0), bevel_w=0.01, segs=2):
    sx, sy, sz = size
    mat = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4() @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    if bevel_w > 0.0:
        verts = ret["verts"]
        edges = list({e for v in verts for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=bevel_w, segments=segs, affect='EDGES', clamp_overlap=True)
    return ret["verts"]


def add_lofted_tube(bm, profile_specs, segs=20, center=(0, 0, 0), rot=(0, 0, 0),
                    close_ends=True, shape_fn=None):
    """profile_specs: list of (z, rx, ry, ox, oy).
    Optional shape_fn(angle, z, rx, ry) -> (dx, dy) adds anatomical sculpting (chest, jaw, calves, pleats)."""
    xform = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4()
    rings = []
    for z, rx, ry, ox, oy in profile_specs:
        ring = []
        for i in range(segs):
            a = (i / float(segs)) * math.tau
            dx = math.cos(a) * rx
            dy = math.sin(a) * ry
            if shape_fn is not None:
                dx, dy = shape_fn(a, z, dx, dy)
            p = Vector((ox + dx, oy + dy, z))
            ring.append(bm.verts.new(xform @ p))
        rings.append(ring)
    for r_idx in range(len(rings) - 1):
        r0, r1 = rings[r_idx], rings[r_idx + 1]
        for i in range(segs):
            inext = (i + 1) % segs
            bm.faces.new((r0[i], r0[inext], r1[inext], r1[i]))
    if close_ends and len(rings) >= 2:
        c_bot = bm.verts.new(xform @ Vector((profile_specs[0][3], profile_specs[0][4], profile_specs[0][0])))
        c_top = bm.verts.new(xform @ Vector((profile_specs[-1][3], profile_specs[-1][4], profile_specs[-1][0])))
        for i in range(segs):
            inext = (i + 1) % segs
            bm.faces.new((c_bot, rings[0][inext], rings[0][i]))
            bm.faces.new((c_top, rings[-1][i], rings[-1][inext]))


def add_sphere(bm, radius, scale=(1, 1, 1), center=(0, 0, 0), rot=(0, 0, 0), subdiv=3):
    xform = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4() @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
    ret = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius, matrix=xform)
    return ret["verts"]


def add_torus(bm, major_r, minor_r, maj_segs=32, min_segs=10, center=(0, 0, 0), rot=(0, 0, 0), squash_z=1.0):
    xform = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4()
    rings = []
    for i in range(maj_segs):
        theta = (i / float(maj_segs)) * math.tau
        ct, st = math.cos(theta), math.sin(theta)
        ring = []
        for j in range(min_segs):
            phi = (j / float(min_segs)) * math.tau
            cp, sp = math.cos(phi), math.sin(phi)
            rr = major_r + minor_r * cp
            p = Vector((rr * ct, rr * st, minor_r * sp * squash_z))
            ring.append(bm.verts.new(xform @ p))
        rings.append(ring)
    for i in range(maj_segs):
        r0, r1 = rings[i], rings[(i + 1) % maj_segs]
        for j in range(min_segs):
            jn = (j + 1) % min_segs
            bm.faces.new((r0[j], r1[j], r1[jn], r0[jn]))


def add_curved_hair_lock(bm, root_pos: Vector, dir_vec: Vector, droop: float = 0.08,
                         length: float = 0.20, width: float = 0.032, thick: float = 0.015, segs: int = 7):
    """Builds a sculpted curved, tapered hair lock with diamond/ribbon cross-section."""
    fwd = dir_vec.normalized()
    up = Vector((0, 0, 1))
    side = fwd.cross(up)
    if side.length < 0.01:
        side = Vector((1, 0, 0))
    else:
        side.normalize()
    norm = side.cross(fwd).normalized()

    rings = []
    for i in range(segs + 1):
        t = i / float(segs)
        # Graceful gravity arc curving downward & slightly outward at tip
        p = root_pos + fwd * (t * length) + Vector((0, 0, -droop * (t ** 1.75)))
        w = width * (0.65 + 0.55 * math.sin(t * math.pi * 0.78)) * (1.0 - 0.88 * (t ** 1.8))
        th = thick * (1.0 - 0.80 * t)
        if i == segs:
            w = 0.002
            th = 0.002
        ring = [
            bm.verts.new(p + side * w),
            bm.verts.new(p + norm * th),
            bm.verts.new(p - side * w),
            bm.verts.new(p - norm * th),
        ]
        rings.append(ring)
    for i in range(segs):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(4):
            jn = (j + 1) % 4
            bm.faces.new((r0[j], r1[j], r1[jn], r0[jn]))


def add_sculpted_head_and_hair(bm_skin, bm_hair, bm_eye, neck_pos: Vector, head_pos: Vector,
                               scale: float = 1.0, hair_style: str = "hero_swept"):
    """Sculpts a dark-fantasy 7.5-head anatomical cranium, jawline, cheekbones, nose bridge,
    eyebrows, ears, recessed eye sockets, and thick cohesive layered hair (zero spiky comb teeth!)."""
    s = scale
    # Sculpted neck with sternocleidomastoid taper
    add_lofted_tube(bm_skin, [
        (neck_pos.z - 0.04 * s, 0.062 * s, 0.058 * s, 0.0, 0.006 * s),
        (neck_pos.z + 0.03 * s, 0.050 * s, 0.050 * s, 0.0, 0.002 * s),
        (head_pos.z + 0.03 * s, 0.052 * s, 0.054 * s, 0.0, 0.0),
    ], segs=18)

    def _head_sculpt(a, z, dx, dy):
        rel_z = (z - head_pos.z) / max(s, 0.01)
        front = max(0.0, -math.sin(a))
        side = abs(math.cos(a))
        # Taper jawline cleanly into defined chin
        if rel_z < 0.075:
            dx *= (0.72 + 0.28 * (rel_z / 0.075))
            dy -= front * (0.016 * s) * (1.0 - rel_z / 0.075)
        # Cheekbone structure
        if 0.07 <= rel_z <= 0.135:
            cheek = math.sin((rel_z - 0.07) / 0.065 * math.pi)
            dx *= (1.0 + 0.08 * cheek * side * front)
        # Subtle lip ridge
        lip_band = math.exp(-((rel_z - 0.062) / 0.012) ** 2)
        if front > 0.6:
            dy -= lip_band * ((front - 0.6) / 0.4) * 0.010 * s
        # Recessed eye sockets
        eye_band = math.exp(-((rel_z - 0.125) / 0.022) ** 2)
        eye_x = math.exp(-((abs(math.cos(a)) - 0.36) / 0.18) ** 2)
        if front > 0.3:
            dy += eye_band * eye_x * front * 0.018 * s
        # Sculpted nose bridge & tip
        nose_band = math.exp(-((rel_z - 0.105) / 0.030) ** 2)
        nose_center = max(0.0, front - 0.85) / 0.15
        dy -= nose_band * nose_center * 0.028 * s
        # Brow ridge shelf
        brow_band = math.exp(-((rel_z - 0.152) / 0.015) ** 2)
        dy -= brow_band * (front ** 2) * 0.014 * s
        return dx, dy

    add_lofted_tube(bm_skin, [
        (head_pos.z + 0.000 * s, 0.030 * s, 0.042 * s, 0, -0.024 * s),
        (head_pos.z + 0.026 * s, 0.062 * s, 0.076 * s, 0, -0.014 * s),
        (head_pos.z + 0.065 * s, 0.082 * s, 0.094 * s, 0, -0.008 * s),
        (head_pos.z + 0.108 * s, 0.092 * s, 0.104 * s, 0, -0.004 * s),
        (head_pos.z + 0.145 * s, 0.095 * s, 0.108 * s, 0,  0.002 * s),
        (head_pos.z + 0.188 * s, 0.094 * s, 0.108 * s, 0,  0.008 * s),
        (head_pos.z + 0.222 * s, 0.072 * s, 0.086 * s, 0,  0.010 * s),
        (head_pos.z + 0.242 * s, 0.034 * s, 0.042 * s, 0,  0.008 * s),
    ], segs=24, shape_fn=_head_sculpt)

    for sx in (-1.0, 1.0):
        add_sphere(bm_skin, 0.020 * s, scale=(0.42, 0.85, 1.35),
                   center=(sx * 0.092 * s, 0.008 * s, head_pos.z + 0.115 * s), subdiv=2)

    if bm_eye is not None:
        for sx in (-0.034 * s, 0.034 * s):
            add_sphere(bm_eye, 0.010 * s, scale=(1.35, 0.55, 0.65),
                       center=(sx, -0.094 * s, head_pos.z + 0.124 * s), subdiv=2)

    # Thick cohesive dark-fantasy hair silhouette (NO bald scalp gap, NO thin spiky comb teeth!)
    if bm_hair is not None and hair_style != "none":
        # Sculpted eyebrow arches
        for sx in (-1.0, 1.0):
            add_bevel_box(bm_hair, (0.038 * s, 0.014 * s, 0.010 * s),
                          center=(sx * 0.036 * s, -0.104 * s, head_pos.z + 0.148 * s),
                          rot=(0.0, sx * -0.16, sx * -0.18), bevel_w=0.003 * s, segs=1)

        # Full fitted cranial hair helmet volume covering top, sides & back cleanly
        add_sphere(bm_hair, 0.112 * s, scale=(1.01, 1.10, 0.96),
                   center=(0.0, 0.014 * s, head_pos.z + 0.172 * s), subdiv=3)
        add_sphere(bm_hair, 0.102 * s, scale=(0.98, 1.04, 0.88),
                   center=(0.0, 0.032 * s, head_pos.z + 0.118 * s), subdiv=3)

        if hair_style == "hero_swept":
            # Broad, overlapping sculpted wolf-cut back & side locks (thick tapered ribbons!)
            for i in range(9):
                ang = -1.35 + i * (2.70 / 8.0)
                root_p = Vector((math.sin(ang) * 0.072 * s, 0.048 * s + math.cos(ang) * 0.042 * s, head_pos.z + 0.195 * s))
                dvec = Vector((math.sin(ang) * 0.44, 0.68, -0.68 - (i % 2) * 0.10))
                add_curved_hair_lock(bm_hair, root_p, dvec, droop=0.08 * s,
                                     length=(0.24 + (i % 2) * 0.04) * s, width=0.056 * s, thick=0.026 * s, segs=8)
            # Thick lower nape locks draping cleanly over the high coat collar
            for i in range(5):
                ang = -0.82 + i * (1.64 / 4.0)
                root_p = Vector((math.sin(ang) * 0.062 * s, 0.085 * s, head_pos.z + 0.112 * s))
                dvec = Vector((math.sin(ang) * 0.32, 0.48, -0.90))
                add_curved_hair_lock(bm_hair, root_p, dvec, droop=0.05 * s,
                                     length=0.18 * s, width=0.048 * s, thick=0.022 * s, segs=7)
            # Broad asymmetrical side-swept dark-fantasy bangs (4 wide overlapping locks, zero needle look!)
            bang_specs = [
                (Vector((-0.058 * s, -0.042 * s, head_pos.z + 0.215 * s)), Vector((0.35, -0.78, -0.64)), 0.155 * s, 0.048 * s),
                (Vector((-0.015 * s, -0.058 * s, head_pos.z + 0.218 * s)), Vector((0.46, -0.74, -0.62)), 0.165 * s, 0.052 * s),
                (Vector(( 0.042 * s, -0.052 * s, head_pos.z + 0.212 * s)), Vector((0.58, -0.65, -0.68)), 0.150 * s, 0.046 * s),
                (Vector((-0.084 * s, -0.015 * s, head_pos.z + 0.185 * s)), Vector((-0.26, -0.42, -0.92)), 0.180 * s, 0.044 * s),
                (Vector(( 0.084 * s, -0.015 * s, head_pos.z + 0.185 * s)), Vector(( 0.26, -0.42, -0.92)), 0.180 * s, 0.044 * s),
            ]
            for bp, bd, blen, bw in bang_specs:
                add_curved_hair_lock(bm_hair, bp, bd, droop=0.055 * s, length=blen, width=bw, thick=0.022 * s, segs=7)
        elif hair_style == "paladin_short":
            for i in range(7):
                ang = -1.1 + i * (2.2 / 6.0)
                root_p = Vector((math.sin(ang) * 0.068 * s, 0.02 * s, head_pos.z + 0.20 * s))
                dvec = Vector((math.sin(ang) * 0.35, 0.85, -0.42))
                add_curved_hair_lock(bm_hair, root_p, dvec, droop=0.045 * s,
                                     length=0.16 * s, width=0.050 * s, thick=0.022 * s)
        elif hair_style == "sorceress_long":
            for i in range(11):
                ang = -1.35 + i * (2.70 / 10.0)
                root_p = Vector((math.sin(ang) * 0.075 * s, 0.045 * s + math.cos(ang) * 0.03 * s, head_pos.z + 0.192 * s))
                dvec = Vector((math.sin(ang) * 0.36, 0.60, -0.85))
                add_curved_hair_lock(bm_hair, root_p, dvec, droop=0.095 * s,
                                     length=(0.44 + (i % 3) * 0.05) * s, width=0.054 * s, thick=0.022 * s)
            for sx in (-1.0, 1.0):
                root_p = Vector((sx * 0.076 * s, -0.035 * s, head_pos.z + 0.195 * s))
                add_curved_hair_lock(bm_hair, root_p, Vector((sx * 0.22, -0.42, -0.90)), droop=0.05 * s,
                                     length=0.28 * s, width=0.044 * s, thick=0.018 * s)


def add_gothic_knight_helm(bm_plate, bm_gold, bm_plume, bm_eye, head_pos: Vector, scale: float = 1.0):
    """Sculpts an iconic Elden-Ring/Dark-Souls fluted visored knight greathelm with gold crest,
    beaked visor prow, recessed glowing visor eyes, and sweeping crimson horsehair plume."""
    s = scale
    hz = head_pos.z
    # Fluted armored gorget + helmet dome + pointed gothic visor prow
    def _helm_shape(a, z, dx, dy):
        front = max(0.0, -math.sin(a))
        rel_z = (z - hz) / max(s, 0.01)
        # Sharp medieval visor keel jutting forward at face level
        if 0.02 < rel_z < 0.17:
            prow = math.sin((rel_z - 0.02) / 0.15 * math.pi)
            dy -= (front ** 2.4) * prow * 0.055 * s
            dx *= (1.0 - 0.08 * front)
        return dx, dy

    add_lofted_tube(bm_plate, [
        (hz - 0.03 * s, 0.095 * s, 0.098 * s, 0,  0.005 * s),
        (hz + 0.02 * s, 0.108 * s, 0.118 * s, 0, -0.008 * s),
        (hz + 0.09 * s, 0.118 * s, 0.128 * s, 0, -0.012 * s),
        (hz + 0.16 * s, 0.122 * s, 0.134 * s, 0, -0.004 * s),
        (hz + 0.22 * s, 0.106 * s, 0.118 * s, 0,  0.006 * s),
        (hz + 0.265 * s, 0.056 * s, 0.068 * s, 0, 0.008 * s),
    ], segs=22, shape_fn=_helm_shape)

    # Ornate gilded brow crown + vertical nasal ridge + dorsal crest fin
    add_torus(bm_gold, 0.126 * s, 0.014 * s, 28, 8, center=(0, -0.006 * s, hz + 0.165 * s), rot=(0.06, 0, 0))
    add_bevel_box(bm_gold, (0.020 * s, 0.042 * s, 0.15 * s), center=(0, -0.155 * s, hz + 0.095 * s), bevel_w=0.004 * s, segs=1)
    add_bevel_box(bm_gold, (0.024 * s, 0.22 * s, 0.065 * s), center=(0, 0.02 * s, hz + 0.255 * s), rot=(-0.22, 0, 0), bevel_w=0.006 * s, segs=2)

    # Glowing ember eyes visible inside dark visor slit
    for sx in (-0.036 * s, 0.036 * s):
        add_bevel_box(bm_eye, (0.034 * s, 0.018 * s, 0.012 * s),
                      center=(sx, -0.142 * s, hz + 0.128 * s), rot=(0, 0, sx * -0.18), bevel_w=0.003 * s, segs=1)

    # Sweeping crimson knight crest plume cascading down back of helm
    if bm_plume is not None:
        for i in range(7):
            off_x = (i - 3) * 0.014 * s
            root_p = Vector((off_x, 0.075 * s, hz + 0.265 * s))
            dvec = Vector((off_x * 1.4, 0.82, -0.58 - abs(i - 3) * 0.06))
            add_curved_hair_lock(bm_plume, root_p, dvec, droop=0.14 * s,
                                 length=(0.38 - abs(i - 3) * 0.03) * s, width=0.036 * s, thick=0.020 * s, segs=8)


def add_gothic_pauldron(bm_plate, bm_trim, shld_pos: Vector, side_sign: float, scale: float = 1.0, heavy: bool = False):
    """Builds layered crescent gothic steel pauldrons hugging the shoulder (zero balloon spheres!)."""
    s = scale
    lames = 3 if not heavy else 4
    w_mult = 1.24 if heavy else 0.96
    for li in range(lames):
        t = li / float(max(lames - 1, 1))
        dz = (0.068 - t * 0.135) * s
        dx = side_sign * (0.018 + t * 0.036) * s
        rad_y = (0.118 - t * 0.022) * s * w_mult
        rad_x = (0.096 - t * 0.014) * s * w_mult
        tilt_y = side_sign * (0.28 + t * 0.42)
        # Sculpted curved crescent plate via flattened arched box-bevel shell
        add_bevel_box(bm_plate, (rad_x * 1.65, rad_y * 1.85, 0.038 * s * (1.12 if heavy else 0.92)),
                      center=shld_pos + Vector((dx, 0.005 * s, dz)),
                      rot=(0.06, tilt_y, 0.0), bevel_w=0.014 * s, segs=2)
        if bm_trim is not None and (li == 0 or li == lames - 1):
            add_bevel_box(bm_trim, (rad_x * 1.72, rad_y * 1.92, 0.016 * s),
                          center=shld_pos + Vector((dx, 0.005 * s, dz + 0.016 * s)),
                          rot=(0.06, tilt_y, 0.0), bevel_w=0.005 * s, segs=1)


def add_sculpted_arm_mesh(bm_sleeve, bm_gauntlet, bm_trim, shld: Vector, elbow: Vector, wrist: Vector,
                          hand_end: Vector, scale: float = 1.0, armored_elbow: bool = True):
    """Builds a continuous anatomical upper-arm -> elbow -> forearm -> gauntlet -> curled fingers mesh
    with a rounded deltoid shoulder cap extending smoothly into the chest socket (zero open cylinder seam!)."""
    s = scale
    side_sign = 1.0 if shld.x >= 0.0 else -1.0
    inward_cap = shld + Vector((-side_sign * 0.055 * s, 0.0, 0.015 * s))
    # Continuous multi-ring sleeve starting smoothly inside deltoid shoulder cap
    specs = [
        (inward_cap.z, 0.056 * s, 0.058 * s, inward_cap.x, inward_cap.y),
    ]
    pts_sleeve = [
        (0.00, 0.072 * s, 0.070 * s),
        (0.18, 0.064 * s, 0.062 * s),
        (0.42, 0.056 * s, 0.055 * s),
        (0.47, 0.055 * s, 0.054 * s),
        (0.50, 0.054 * s, 0.053 * s),
        (0.53, 0.056 * s, 0.055 * s),
        (0.62, 0.057 * s, 0.056 * s),
    ]
    for t, rx, ry in pts_sleeve:
        p = shld.lerp(elbow, t * 2.0) if t <= 0.5 else elbow.lerp(wrist, (t - 0.5) * 2.0)
        specs.append((p.z, rx, ry, p.x, p.y))
    add_lofted_tube(bm_sleeve, specs, segs=18)

    pts_g = [
        (0.22, 0.066 * s, 0.064 * s),
        (0.32, 0.058 * s, 0.056 * s),
        (0.68, 0.048 * s, 0.046 * s),
        (0.96, 0.040 * s, 0.036 * s),
    ]
    gspecs = []
    for t, rx, ry in pts_g:
        p = elbow.lerp(wrist, t)
        gspecs.append((p.z, rx, ry, p.x, p.y))
    add_lofted_tube(bm_gauntlet, gspecs, segs=16)

    palm_c = wrist.lerp(hand_end, 0.45) + Vector((0, -0.008 * s, 0))
    add_bevel_box(bm_gauntlet, (0.068 * s, 0.044 * s, 0.088 * s), center=palm_c, bevel_w=0.012 * s, segs=2)
    for fi in range(4):
        fz = hand_end.z + (0.045 - fi * 0.016) * s
        add_bevel_box(bm_gauntlet, (0.056 * s, 0.048 * s, 0.015 * s),
                      center=(palm_c.x, palm_c.y - 0.026 * s, fz), rot=(0.25, 0, 0), bevel_w=0.004 * s, segs=1)
    if armored_elbow and bm_trim is not None:
        add_bevel_box(bm_trim, (0.078 * s, 0.052 * s, 0.092 * s),
                      center=elbow + Vector((0, 0.032 * s, 0)), bevel_w=0.016 * s, segs=2)


def add_sculpted_leg_mesh(bm_pants, bm_boot, bm_armor, hip: Vector, knee: Vector, ankle: Vector,
                          toe: Vector, scale: float = 1.0):
    """Builds a continuous anatomical thigh -> knee (extra bend loops) -> calf -> heeled leather boot."""
    s = scale
    # Continuous thigh + upper shin trousers with 3 dense knee edge loops for 115-degree lunges!
    pts_leg = [
        (0.00, 0.098 * s, 0.102 * s),  # Upper thigh
        (0.24, 0.088 * s, 0.090 * s),  # Mid quad
        (0.45, 0.072 * s, 0.074 * s),  # Above knee
        (0.50, 0.068 * s, 0.070 * s),  # Knee center
        (0.55, 0.070 * s, 0.072 * s),  # Below knee
        (0.64, 0.072 * s, 0.076 * s),  # Upper calf
    ]
    lspecs = []
    for t, rx, ry in pts_leg:
        p = hip.lerp(knee, t * 2.0) if t <= 0.5 else knee.lerp(ankle, (t - 0.5) * 2.0)
        lspecs.append((p.z, rx, ry, p.x, p.y))
    add_lofted_tube(bm_pants, lspecs, segs=18)

    # Tall strapped leather cavalry boot with sculpted calf taper + flared cuff
    pts_boot = [
        (0.18, 0.078 * s, 0.082 * s),  # Boot top cuff
        (0.28, 0.075 * s, 0.080 * s),  # Calf bulge
        (0.68, 0.058 * s, 0.062 * s),  # Lower shin
        (0.95, 0.052 * s, 0.058 * s),  # Ankle
        (1.06, 0.054 * s, 0.062 * s),  # Heel cup
    ]
    bspecs = []
    for t, rx, ry in pts_boot:
        p = knee.lerp(ankle, min(t, 1.0)) + Vector((0, 0, -max(0.0, t - 1.0) * 0.45 * s))
        bspecs.append((p.z, rx, ry, p.x, p.y))
    add_lofted_tube(bm_boot, bspecs, segs=16)

    # Sculpted tapered foot + leather sole + heel extending from ankle toward toe (-Y)
    foot_mid = ankle.lerp(toe, 0.52)
    foot_mid.z = 0.044 * s + (ankle.z - 0.09 * s)
    add_bevel_box(bm_boot, (0.098 * s, 0.215 * s, 0.068 * s), center=foot_mid, bevel_w=0.018 * s, segs=2)
    add_bevel_box(bm_boot, (0.092 * s, 0.078 * s, 0.044 * s),
                  center=(ankle.x, ankle.y + 0.018 * s, foot_mid.z - 0.016 * s), bevel_w=0.008 * s, segs=1)

    # Sculpted steel knee poleyn + shin greave plate
    if bm_armor is not None:
        add_sphere(bm_armor, 0.062 * s, scale=(1.02, 0.65, 1.25),
                   center=knee + Vector((0, -0.055 * s, 0.01 * s)), subdiv=2)
        shin_mid = knee.lerp(ankle, 0.52)
        add_bevel_box(bm_armor, (0.086 * s, 0.032 * s, 0.26 * s),
                      center=shin_mid + Vector((0, -0.058 * s, 0)), rot=(0.06, 0, 0), bevel_w=0.010 * s, segs=2)


def add_skinned_cape_mesh(bm, cape_pts, width_top=0.40, width_bot=0.88, thickness=0.020,
                          rows=16, cols=14, wave_amp=0.034, split=True):
    """Builds a high-resolution pleated, double-sided dark-fantasy cloak following cape_pts[0..4]
    for silky-smooth 4-bone cloth physics deformation."""
    def sample_spine(v: float) -> Vector:
        seg_f = v * (len(cape_pts) - 1)
        idx = min(int(seg_f), len(cape_pts) - 2)
        frac = seg_f - idx
        return cape_pts[idx].lerp(cape_pts[idx + 1], frac)

    grid_f, grid_b = [], []
    for r in range(rows + 1):
        v = r / float(rows)
        cp = sample_spine(v)
        w = width_top + (width_bot - width_top) * (v ** 1.12)
        rf, rb = [], []
        for c in range(cols + 1):
            u = (c / float(cols)) * 2.0 - 1.0
            x = cp.x + u * w * 0.5
            pleat = math.sin(u * math.pi * 3.0) * wave_amp * (0.18 + 0.82 * v)
            wrap_y = (1.0 - u * u) * 0.048 * (1.0 - 0.55 * v)
            y = cp.y + pleat + wrap_y
            dz = 0.0
            if split and v > 0.52:
                # Stylish swallowtail / weathered ragged gothic hem
                dz = (1.0 - abs(u)) * 0.13 * ((v - 0.52) / 0.48) + math.sin(u * math.pi * 5.0) * 0.025 * v
            rf.append(bm.verts.new((x, y - thickness * 0.5, cp.z + dz)))
            rb.append(bm.verts.new((x, y + thickness * 0.5, cp.z + dz)))
        grid_f.append(rf)
        grid_b.append(rb)

    for r in range(rows):
        for c in range(cols):
            bm.faces.new((grid_f[r][c], grid_f[r][c + 1], grid_f[r + 1][c + 1], grid_f[r + 1][c]))
            bm.faces.new((grid_b[r][c], grid_b[r + 1][c], grid_b[r + 1][c + 1], grid_b[r][c + 1]))
    for c in range(cols):
        bm.faces.new((grid_f[0][c], grid_b[0][c], grid_b[0][c + 1], grid_f[0][c + 1]))
        bm.faces.new((grid_f[rows][c], grid_f[rows][c + 1], grid_b[rows][c + 1], grid_b[rows][c]))
    for r in range(rows):
        bm.faces.new((grid_f[r][0], grid_f[r + 1][0], grid_b[r + 1][0], grid_b[r][0]))
        bm.faces.new((grid_f[r][cols], grid_b[r][cols], grid_b[r + 1][cols], grid_f[r + 1][cols]))


def add_sculpted_sword_mesh(bm_blade, bm_guard, bm_grip, bm_rune, origin: Vector,
                            length: float = 1.24, width: float = 0.062):
    """Builds a sculpted dark-fantasy runic longsword extending forward (-Y) from Weapon.R origin."""
    ox, oy, oz = origin.x, origin.y, origin.z
    segs = 12
    rings = []
    for i in range(segs + 1):
        t = i / float(segs)
        y = oy - 0.11 - t * length
        taper = 1.0 - 0.22 * t if t < 0.82 else max(0.05, (1.0 - t) / 0.18 * 0.78)
        hw = width * 0.5 * taper
        ht = 0.015 * (1.0 - 0.55 * t)
        r = [
            bm_blade.verts.new((ox, y, oz + hw)),
            bm_blade.verts.new((ox + ht, y, oz)),
            bm_blade.verts.new((ox, y, oz - hw)),
            bm_blade.verts.new((ox - ht, y, oz)),
        ]
        rings.append(r)
    for i in range(segs):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(4):
            jn = (j + 1) % 4
            bm_blade.faces.new((r0[j], r1[j], r1[jn], r0[jn]))
    tip = bm_blade.verts.new((ox, oy - 0.11 - length - 0.10, oz))
    for j in range(4):
        jn = (j + 1) % 4
        bm_blade.faces.new((rings[-1][j], tip, rings[-1][jn]))

    # Inlaid glowing force fuller + ricasso runes
    add_bevel_box(bm_rune, (0.020, length * 0.68, 0.015), center=(ox, oy - 0.15 - length * 0.36, oz), bevel_w=0.003, segs=1)
    # Ornate gothic winged crossguard
    add_bevel_box(bm_guard, (0.048, 0.048, 0.30), center=(ox, oy - 0.095, oz), bevel_w=0.009, segs=2)
    for sz in (-0.15, 0.15):
        add_bevel_box(bm_guard, (0.036, 0.088, 0.044), center=(ox, oy - 0.125, oz + sz),
                      rot=(0.38 * (1 if sz > 0 else -1), 0, 0), bevel_w=0.006, segs=1)
    # Wrapped leather grip + faceted crystal pommel
    add_lofted_tube(bm_grip, [(0.0, 0.021, 0.025, 0, 0), (0.23, 0.018, 0.022, 0, 0)], segs=12,
                    center=(ox, oy - 0.06, oz), rot=(-math.pi * 0.5, 0, 0))
    add_sphere(bm_guard, 0.035, scale=(1.0, 1.32, 1.0), center=(ox, oy + 0.19, oz), subdiv=2)
    add_sphere(bm_rune, 0.023, center=(ox, oy - 0.095, oz), subdiv=2)


# ---------------------------------------------------------------------------
# Bezier Keyframe Animation Baker (Blender 5.1.2 Slotted Actions + NLA Compatible!)
# ---------------------------------------------------------------------------

def _iter_action_fcurves(action):
    """Safely yields all FCurves for both Blender 5.x Slotted Actions and legacy Actions."""
    if hasattr(action, "layers"):
        for layer in action.layers:
            for strip in layer.strips:
                if hasattr(strip, "channelbags"):
                    for cb in strip.channelbags:
                        for fc in cb.fcurves:
                            yield fc
    elif hasattr(action, "fcurves"):
        for fc in action.fcurves:
            yield fc


def bake_action(arm_obj, action_name: str, keyframes: list, fps: int = 30):
    """Bakes a multi-bone pose sequence into a named Action pushed onto an NLA strip so glTF
    exports every animation cleanly into Godot's AnimationPlayer.

    keyframes: list of tuples (frame_int, pose_dict)
      where pose_dict maps bone_name -> dict with optional:
        "rot": (rx_deg, ry_deg, rz_deg)   # Euler XYZ degrees in pose space
        "loc": (lx, ly, lz)               # Pose-space location offset (meters)
    """
    bpy.context.scene.render.fps = fps
    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()

    action = bpy.data.actions.new(name=action_name)
    arm_obj.animation_data.action = action

    # Collect all animated bones so every bone has clean boundary keyframes (prevents bleed!)
    used_bones = set()
    for _fr, pdict in keyframes:
        for bn in pdict.keys():
            if bn in arm_obj.pose.bones:
                used_bones.add(bn)

    # Reset all pose bones before authoring
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = 'XYZ'
        pb.rotation_euler = (0.0, 0.0, 0.0)
        pb.location = (0.0, 0.0, 0.0)

    for fr, pdict in keyframes:
        bpy.context.scene.frame_set(int(fr))
        for bn in used_bones:
            pb = arm_obj.pose.bones[bn]
            cfg = pdict.get(bn, None)
            if cfg is None:
                continue
            if "rot" in cfg:
                rx, ry, rz = cfg["rot"]
                pb.rotation_euler = (math.radians(rx), math.radians(ry), math.radians(rz))
                pb.keyframe_insert(data_path="rotation_euler", frame=int(fr))
            if "loc" in cfg:
                pb.location = cfg["loc"]
                pb.keyframe_insert(data_path="location", frame=int(fr))

    # Smooth Bezier AUTO_CLAMPED tangents (zero overshoot ringing, silky anticipation->snap!)
    for fc in _iter_action_fcurves(action):
        for kp in fc.keyframe_points:
            kp.interpolation = 'BEZIER'
            kp.handle_left_type = 'AUTO_CLAMPED'
            kp.handle_right_type = 'AUTO_CLAMPED'

    # Push onto NLA track so glTF exporter outputs ALL clips reliably
    track = arm_obj.animation_data.nla_tracks.new()
    track.name = action_name
    start_f = int(keyframes[0][0])
    strip = track.strips.new(action_name, start_f, action)
    strip.name = action_name
    arm_obj.animation_data.action = None

    # Restore neutral rest pose
    for pb in arm_obj.pose.bones:
        pb.rotation_euler = (0.0, 0.0, 0.0)
        pb.location = (0.0, 0.0, 0.0)
    return action


# ---------------------------------------------------------------------------
# Reusable Athletic Pose Library & Full 16-Clip Hero Swordsman Animator
# ---------------------------------------------------------------------------

def _pose_en_garde(breath: float = 0.0) -> dict:
    """Athletic dark-fantasy swordsman en-garde combat idle stance (NOT a stiff T-pose!)."""
    return {
        "Root":       {"rot": (0, 0, 0), "loc": (0, 0, 0)},
        "Hips":       {"rot": (5, 16, -2), "loc": (0, -0.045 + breath * 0.012, 0)},
        "Spine":      {"rot": (4 + breath * 2.5, 6, 1)},
        "Chest":      {"rot": (3 + breath * 3.0, 8, 1)},
        "Neck":       {"rot": (-4, -14, 0)},
        "Head":       {"rot": (-4 - breath * 2.0, -14, 2)},
        "Clavicle.R": {"rot": (0, 0, 4)},
        "UpperArm.R": {"rot": (-22, -16, 14)},
        "Forearm.R":  {"rot": (-48 - breath * 4.0, 12, 8)},
        "Hand.R":     {"rot": (-12, 18, -8)},
        "Weapon.R":   {"rot": (-10, 0, -6)},
        "Clavicle.L": {"rot": (0, 0, -4)},
        "UpperArm.L": {"rot": (-26, 18, -16)},
        "Forearm.L":  {"rot": (-58 + breath * 3.0, -14, -6)},
        "Hand.L":     {"rot": (-8, -10, 6)},
        "Thigh.L":    {"rot": (-24, 6, -8)},
        "Shin.L":     {"rot": (26, 0, 0)},
        "Foot.L":     {"rot": (-4, 0, 0)},
        "Thigh.R":    {"rot": (16, -8, 10)},
        "Shin.R":     {"rot": (18, 0, 0)},
        "Foot.R":     {"rot": (-18, 0, 0)},
        "Cape_01":    {"rot": (4 + breath * 1.5, 0, 0)},
        "Cape_02":    {"rot": (2 + breath * 2.0, 0, 0)},
        "Cape_03":    {"rot": (1 - breath * 1.5, 0, 0)},
        "Cape_04":    {"rot": (1 - breath * 2.0, 0, 0)},
    }


def bake_lance_animations(arm_obj):
    """Bakes all 16 modern action-RPG Bezier animations for Lance directly into lance.glb!"""
    g0 = _pose_en_garde(0.0)
    g1 = _pose_en_garde(1.0)
    g_neg = _pose_en_garde(-1.0)

    # 1. idle (60f loop = 2.0s breathing & subtle athletic weight shift)
    bake_action(arm_obj, "idle", [
        (0, g0), (15, g1), (30, g0), (45, g_neg), (60, g0)
    ])

    # 2. run (20f loop = 0.67s dynamic athletic sprint with knee lift, hip bounce & counter-rotation)
    run_a = {
        "Hips":       {"rot": (16, -14, 4), "loc": (0, -0.09, 0)},
        "Spine":      {"rot": (10, 12, -3)},
        "Chest":      {"rot": (8, 16, -3)},
        "Neck":       {"rot": (-12, -10, 0)},
        "Head":       {"rot": (-12, -8, 0)},
        "UpperArm.R": {"rot": (34, -14, 18)},
        "Forearm.R":  {"rot": (-42, 10, 0)},
        "Hand.R":     {"rot": (12, 16, -12)},
        "Weapon.R":   {"rot": (-28, 0, 8)},
        "UpperArm.L": {"rot": (-46, 12, -14)},
        "Forearm.L":  {"rot": (-82, -10, 0)},
        "Thigh.L":    {"rot": (-58, 0, -4)},
        "Shin.L":     {"rot": (36, 0, 0)},
        "Foot.L":     {"rot": (14, 0, 0)},
        "Thigh.R":    {"rot": (42, 0, 4)},
        "Shin.R":     {"rot": (58, 0, 0)},
        "Foot.R":     {"rot": (-25, 0, 0)},
        "Cape_01":    {"rot": (36, 0, 0)}, "Cape_02": {"rot": (16, 0, 0)},
        "Cape_03":    {"rot": (10, 0, 0)}, "Cape_04": {"rot": (8, 0, 0)},
    }
    run_pass_a = {
        "Hips":       {"rot": (14, 0, -2), "loc": (0, -0.02, 0)},
        "Spine":      {"rot": (9, 0, 2)},
        "Chest":      {"rot": (7, 0, 2)},
        "Neck":       {"rot": (-10, 0, 0)},
        "Head":       {"rot": (-10, 0, 0)},
        "UpperArm.R": {"rot": (16, -10, 16)},
        "Forearm.R":  {"rot": (-52, 8, 0)},
        "Hand.R":     {"rot": (6, 12, -8)},
        "Weapon.R":   {"rot": (-22, 0, 4)},
        "UpperArm.L": {"rot": (-12, 8, -12)},
        "Forearm.L":  {"rot": (-68, -8, 0)},
        "Thigh.L":    {"rot": (-14, 0, -3)},
        "Shin.L":     {"rot": (18, 0, 0)},
        "Foot.L":     {"rot": (-6, 0, 0)},
        "Thigh.R":    {"rot": (-18, 0, 3)},
        "Shin.R":     {"rot": (94, 0, 0)},
        "Foot.R":     {"rot": (-18, 0, 0)},
        "Cape_01":    {"rot": (42, 0, 0)}, "Cape_02": {"rot": (18, 0, 0)},
        "Cape_03":    {"rot": (12, 0, 0)}, "Cape_04": {"rot": (10, 0, 0)},
    }
    run_b = {
        "Hips":       {"rot": (16, 14, -4), "loc": (0, -0.09, 0)},
        "Spine":      {"rot": (10, -12, 3)},
        "Chest":      {"rot": (8, -16, 3)},
        "Neck":       {"rot": (-12, 10, 0)},
        "Head":       {"rot": (-12, 8, 0)},
        "UpperArm.R": {"rot": (8, -12, 22)},
        "Forearm.R":  {"rot": (-62, 12, 0)},
        "Hand.R":     {"rot": (8, 14, -10)},
        "Weapon.R":   {"rot": (-24, 0, 6)},
        "UpperArm.L": {"rot": (38, 12, -16)},
        "Forearm.L":  {"rot": (-56, -8, 0)},
        "Thigh.L":    {"rot": (42, 0, -4)},
        "Shin.L":     {"rot": (58, 0, 0)},
        "Foot.L":     {"rot": (-25, 0, 0)},
        "Thigh.R":    {"rot": (-58, 0, 4)},
        "Shin.R":     {"rot": (36, 0, 0)},
        "Foot.R":     {"rot": (14, 0, 0)},
        "Cape_01":    {"rot": (36, 0, 0)}, "Cape_02": {"rot": (16, 0, 0)},
        "Cape_03":    {"rot": (10, 0, 0)}, "Cape_04": {"rot": (8, 0, 0)},
    }
    run_pass_b = {
        "Hips":       {"rot": (14, 0, 2), "loc": (0, -0.02, 0)},
        "Spine":      {"rot": (9, 0, -2)},
        "Chest":      {"rot": (7, 0, -2)},
        "Neck":       {"rot": (-10, 0, 0)},
        "Head":       {"rot": (-10, 0, 0)},
        "UpperArm.R": {"rot": (22, -10, 18)},
        "Forearm.R":  {"rot": (-50, 8, 0)},
        "Hand.R":     {"rot": (10, 12, -8)},
        "Weapon.R":   {"rot": (-25, 0, 6)},
        "UpperArm.L": {"rot": (12, 8, -12)},
        "Forearm.L":  {"rot": (-68, -8, 0)},
        "Thigh.L":    {"rot": (-18, 0, -3)},
        "Shin.L":     {"rot": (94, 0, 0)},
        "Foot.L":     {"rot": (-18, 0, 0)},
        "Thigh.R":    {"rot": (-14, 0, 3)},
        "Shin.R":     {"rot": (18, 0, 0)},
        "Foot.R":     {"rot": (-6, 0, 0)},
        "Cape_01":    {"rot": (42, 0, 0)}, "Cape_02": {"rot": (18, 0, 0)},
        "Cape_03":    {"rot": (12, 0, 0)}, "Cape_04": {"rot": (10, 0, 0)},
    }
    bake_action(arm_obj, "run", [
        (0, run_a), (5, run_pass_a), (10, run_b), (15, run_pass_b), (20, run_a)
    ])

    # 3. attack_light_1 (18f = 0.60s: Right-to-Left Kinetic-Chain Diagonal Cleave)
    l1_wind = {
        "Hips":       {"rot": (12, -38, -6), "loc": (0, -0.14, 0)},
        "Spine":      {"rot": (8, -22, -4)},
        "Chest":      {"rot": (6, -24, -4)},
        "Neck":       {"rot": (-6, 36, 0)},
        "Head":       {"rot": (-6, 36, 4)},
        "Clavicle.R": {"rot": (-12, -18, 12)},
        "UpperArm.R": {"rot": (-108, -48, 52)},
        "Forearm.R":  {"rot": (-88, 22, 10)},
        "Hand.R":     {"rot": (-26, 28, -18)},
        "Weapon.R":   {"rot": (-18, 0, -14)},
        "UpperArm.L": {"rot": (-56, 28, -22)},
        "Forearm.L":  {"rot": (-44, -20, 0)},
        "Thigh.L":    {"rot": (-38, 12, -12)},
        "Shin.L":     {"rot": (44, 0, 0)},
        "Thigh.R":    {"rot": (26, -16, 14)},
        "Shin.R":     {"rot": (34, 0, 0)},
        "Cape_01":    {"rot": (28, -22, 0)}, "Cape_02": {"rot": (18, -14, 0)},
    }
    l1_strike = {
        "Hips":       {"rot": (20, 44, 8), "loc": (0, -0.18, 0)},
        "Spine":      {"rot": (14, 24, 6)},
        "Chest":      {"rot": (12, 26, 6)},
        "Neck":       {"rot": (-12, -38, 0)},
        "Head":       {"rot": (-10, -40, -6)},
        "Clavicle.R": {"rot": (14, 24, -8)},
        "UpperArm.R": {"rot": (-86, 56, -42)},
        "Forearm.R":  {"rot": (-24, -36, -14)},
        "Hand.R":     {"rot": (28, -32, 22)},
        "Weapon.R":   {"rot": (32, 0, 18)},
        "UpperArm.L": {"rot": (34, -24, -42)},
        "Forearm.L":  {"rot": (-54, 14, 0)},
        "Thigh.L":    {"rot": (-54, -8, -10)},
        "Shin.L":     {"rot": (62, 0, 0)},
        "Thigh.R":    {"rot": (38, 14, 10)},
        "Shin.R":     {"rot": (26, 0, 0)},
        "Cape_01":    {"rot": (52, 34, 0)}, "Cape_02": {"rot": (26, 22, 0)},
    }
    l1_follow = {
        "Hips":       {"rot": (16, 54, 6), "loc": (0, -0.14, 0)},
        "Spine":      {"rot": (10, 28, 4)},
        "Chest":      {"rot": (8, 28, 4)},
        "Neck":       {"rot": (-8, -42, 0)},
        "Head":       {"rot": (-8, -44, -4)},
        "UpperArm.R": {"rot": (-62, 68, -56)},
        "Forearm.R":  {"rot": (-38, -42, -16)},
        "Hand.R":     {"rot": (18, -24, 14)},
        "Weapon.R":   {"rot": (22, 0, 12)},
        "UpperArm.L": {"rot": (42, -26, -48)},
        "Forearm.L":  {"rot": (-64, 16, 0)},
        "Thigh.L":    {"rot": (-46, -6, -10)},
        "Shin.L":     {"rot": (52, 0, 0)},
        "Thigh.R":    {"rot": (32, 10, 10)},
        "Shin.R":     {"rot": (22, 0, 0)},
        "Cape_01":    {"rot": (40, 26, 0)}, "Cape_02": {"rot": (20, 16, 0)},
    }
    bake_action(arm_obj, "attack_light_1", [
        (0, g0), (5, l1_wind), (9, l1_strike), (12, l1_follow), (18, g0)
    ])

    # 4. attack_light_2 (18f = 0.60s: Reverse Rising Uppercut Slash flowing from left hip!)
    l2_wind = {
        "Hips":       {"rot": (22, 50, 8), "loc": (0, -0.20, 0)},
        "Spine":      {"rot": (16, 26, 6)},
        "Chest":      {"rot": (12, 26, 6)},
        "Neck":       {"rot": (-14, -42, 0)},
        "Head":       {"rot": (-12, -42, -4)},
        "UpperArm.R": {"rot": (-48, 72, -48)},
        "Forearm.R":  {"rot": (-78, -32, -10)},
        "Hand.R":     {"rot": (-14, -38, 22)},
        "Weapon.R":   {"rot": (-16, 0, 22)},
        "UpperArm.L": {"rot": (28, -20, -34)},
        "Forearm.L":  {"rot": (-66, 0, 0)},
        "Thigh.L":    {"rot": (-56, 0, -12)},
        "Shin.L":     {"rot": (66, 0, 0)},
        "Thigh.R":    {"rot": (36, 12, 12)},
        "Shin.R":     {"rot": (34, 0, 0)},
        "Cape_01":    {"rot": (34, 24, 0)},
    }
    l2_strike = {
        "Hips":       {"rot": (-4, -46, -8), "loc": (0, -0.02, 0)},
        "Spine":      {"rot": (-6, -24, -6)},
        "Chest":      {"rot": (-8, -26, -6)},
        "Neck":       {"rot": (6, 38, 0)},
        "Head":       {"rot": (4, 40, 6)},
        "Clavicle.R": {"rot": (-16, -20, 14)},
        "UpperArm.R": {"rot": (-148, -38, 44)},
        "Forearm.R":  {"rot": (-18, 28, 12)},
        "Hand.R":     {"rot": (22, 34, -18)},
        "Weapon.R":   {"rot": (26, 0, -14)},
        "UpperArm.L": {"rot": (44, 22, -42)},
        "Forearm.L":  {"rot": (-52, -18, 0)},
        "Thigh.L":    {"rot": (22, 8, -10)},
        "Shin.L":     {"rot": (20, 0, 0)},
        "Thigh.R":    {"rot": (-46, -12, 10)},
        "Shin.R":     {"rot": (48, 0, 0)},
        "Cape_01":    {"rot": (56, -38, 0)}, "Cape_02": {"rot": (28, -24, 0)},
    }
    bake_action(arm_obj, "attack_light_2", [
        (0, l1_follow), (4, l2_wind), (9, l2_strike), (13, l2_strike), (18, g0)
    ])

    # 5. attack_light_3 (24f = 0.80s: 360-Degree Spinning Finisher Cleave!)
    l3_coil = {
        "Root":       {"rot": (0, 0, 0)},
        "Hips":       {"rot": (24, -44, -8), "loc": (0, -0.24, 0)},
        "Spine":      {"rot": (16, -26, -6)},
        "Chest":      {"rot": (12, -26, -6)},
        "Head":       {"rot": (-14, 48, 0)},
        "UpperArm.R": {"rot": (-76, -54, 62)},
        "Forearm.R":  {"rot": (-92, 24, 10)},
        "Hand.R":     {"rot": (-18, 22, -12)},
        "UpperArm.L": {"rot": (-62, 34, -22)},
        "Forearm.L":  {"rot": (-78, -24, 0)},
        "Thigh.L":    {"rot": (-58, 0, -14)}, "Shin.L": {"rot": (72, 0, 0)},
        "Thigh.R":    {"rot": (34, 0, 14)},  "Shin.R": {"rot": (44, 0, 0)},
        "Cape_01":    {"rot": (32, -26, 0)},
    }
    l3_spin_mid = {
        "Root":       {"rot": (0, 185, 0), "loc": (0, 0.14, 0)},
        "Hips":       {"rot": (14, 24, 8), "loc": (0, -0.06, 0)},
        "Spine":      {"rot": (10, 16, 4)},
        "Chest":      {"rot": (8, 18, 6)},
        "Head":       {"rot": (-6, -24, 0)},
        "UpperArm.R": {"rot": (-92, 10, 74)},
        "Forearm.R":  {"rot": (-14, -18, 0)},
        "Hand.R":     {"rot": (16, -22, 16)},
        "Weapon.R":   {"rot": (26, 0, 14)},
        "UpperArm.L": {"rot": (-78, -14, -68)},
        "Forearm.L":  {"rot": (-28, 12, 0)},
        "Thigh.L":    {"rot": (-44, 0, -12)}, "Shin.L": {"rot": (66, 0, 0)},
        "Thigh.R":    {"rot": (28, 0, 12)},  "Shin.R": {"rot": (48, 0, 0)},
        "Cape_01":    {"rot": (68, 48, 0)}, "Cape_02": {"rot": (32, 34, 0)},
    }
    l3_land = {
        "Root":       {"rot": (0, 360, 0), "loc": (0, 0, 0)},
        "Hips":       {"rot": (24, 48, 10), "loc": (0, -0.24, 0)},
        "Spine":      {"rot": (16, 26, 6)},
        "Chest":      {"rot": (12, 24, 6)},
        "Neck":       {"rot": (-14, -44, 0)},
        "Head":       {"rot": (-12, -44, -6)},
        "UpperArm.R": {"rot": (-68, 66, -54)},
        "Forearm.R":  {"rot": (-26, -34, -12)},
        "Hand.R":     {"rot": (24, -30, 18)},
        "Weapon.R":   {"rot": (30, 0, 16)},
        "UpperArm.L": {"rot": (46, -22, -52)},
        "Forearm.L":  {"rot": (-52, 16, 0)},
        "Thigh.L":    {"rot": (-62, 0, -14)}, "Shin.L": {"rot": (74, 0, 0)},
        "Thigh.R":    {"rot": (44, 0, 14)},  "Shin.R": {"rot": (32, 0, 0)},
        "Cape_01":    {"rot": (58, 38, 0)}, "Cape_02": {"rot": (28, 22, 0)},
    }
    g0_360 = dict(g0)
    g0_360["Root"] = {"rot": (0, 360, 0), "loc": (0, 0, 0)}
    bake_action(arm_obj, "attack_light_3", [
        (0, g0), (5, l3_coil), (11, l3_spin_mid), (16, l3_land), (20, l3_land), (24, g0_360)
    ])

    # 6. attack_heavy (26f = 0.87s: Two-Handed Overhead Earth-Splitter Slam!)
    h_hoist = {
        "Hips":       {"rot": (-12, -18, 0), "loc": (0, 0.04, 0)},
        "Spine":      {"rot": (-14, -10, 0)},
        "Chest":      {"rot": (-16, -10, 0)},
        "Head":       {"rot": (14, 22, 0)},
        "Clavicle.R": {"rot": (-24, 0, 14)},
        "UpperArm.R": {"rot": (-168, -14, 12)},
        "Forearm.R":  {"rot": (-64, 18, 0)},
        "Hand.R":     {"rot": (-24, 12, 0)},
        "Weapon.R":   {"rot": (-32, 0, 0)},
        "Clavicle.L": {"rot": (-22, 0, -14)},
        "UpperArm.L": {"rot": (-156, 26, -22)},
        "Forearm.L":  {"rot": (-72, -24, 0)},
        "Thigh.L":    {"rot": (-28, 0, -10)}, "Shin.L": {"rot": (24, 0, 0)},
        "Thigh.R":    {"rot": (26, 0, 10)},  "Shin.R": {"rot": (28, 0, 0)},
        "Cape_01":    {"rot": (44, 0, 0)}, "Cape_02": {"rot": (24, 0, 0)},
    }
    h_slam = {
        "Hips":       {"rot": (34, 22, 4), "loc": (0, -0.32, 0)},
        "Spine":      {"rot": (22, 12, 2)},
        "Chest":      {"rot": (18, 12, 2)},
        "Neck":       {"rot": (-18, -16, 0)},
        "Head":       {"rot": (-18, -18, 0)},
        "UpperArm.R": {"rot": (-54, 16, -8)},
        "Forearm.R":  {"rot": (-22, -10, 0)},
        "Hand.R":     {"rot": (36, 0, 0)},
        "Weapon.R":   {"rot": (42, 0, 0)},
        "UpperArm.L": {"rot": (-56, -28, 16)},
        "Forearm.L":  {"rot": (-34, 18, 0)},
        "Thigh.L":    {"rot": (-72, 0, -12)}, "Shin.L": {"rot": (82, 0, 0)},
        "Thigh.R":    {"rot": (48, 0, 14)},  "Shin.R": {"rot": (56, 0, 0)},
        "Cape_01":    {"rot": (74, 0, 0)}, "Cape_02": {"rot": (34, 0, 0)},
    }
    bake_action(arm_obj, "attack_heavy", [
        (0, g0), (8, h_hoist), (11, h_hoist), (15, h_slam), (20, h_slam), (26, g0)
    ])

    # 7. attack_decay (20f = 0.67s: Fencer's Full-Extension Piercing Lunge!)
    d_coil = {
        "Hips":       {"rot": (14, -52, -4), "loc": (0, -0.16, 0)},
        "Spine":      {"rot": (10, -24, 0)},
        "Chest":      {"rot": (8, -22, 0)},
        "Head":       {"rot": (-8, 62, 0)},
        "UpperArm.R": {"rot": (24, -22, 26)},
        "Forearm.R":  {"rot": (-108, 18, 0)},
        "Hand.R":     {"rot": (12, 0, 0)},
        "Weapon.R":   {"rot": (18, 0, 0)},
        "UpperArm.L": {"rot": (-62, 18, -14)},
        "Forearm.L":  {"rot": (-44, 0, 0)},
        "Thigh.L":    {"rot": (-36, 0, -10)}, "Shin.L": {"rot": (42, 0, 0)},
        "Thigh.R":    {"rot": (32, 0, 12)},  "Shin.R": {"rot": (48, 0, 0)},
    }
    d_lunge = {
        "Hips":       {"rot": (28, -32, -6), "loc": (0, -0.28, 0)},
        "Spine":      {"rot": (16, -16, -4)},
        "Chest":      {"rot": (12, -16, -4)},
        "Neck":       {"rot": (-18, 34, 0)},
        "Head":       {"rot": (-14, 34, 4)},
        "Clavicle.R": {"rot": (16, 18, 0)},
        "UpperArm.R": {"rot": (-98, 6, 4)},
        "Forearm.R":  {"rot": (-8, 0, 0)},
        "Hand.R":     {"rot": (18, 0, 0)},
        "Weapon.R":   {"rot": (24, 0, 0)},
        "UpperArm.L": {"rot": (66, -18, -46)},
        "Forearm.L":  {"rot": (-18, 0, 0)},
        "Thigh.L":    {"rot": (-68, 0, -10)}, "Shin.L": {"rot": (74, 0, 0)},
        "Thigh.R":    {"rot": (56, 0, 10)},  "Shin.R": {"rot": (14, 0, 0)},
        "Cape_01":    {"rot": (66, -18, 0)}, "Cape_02": {"rot": (28, 0, 0)},
    }
    bake_action(arm_obj, "attack_decay", [
        (0, g0), (5, d_coil), (9, d_lunge), (14, d_lunge), (20, g0)
    ])

    # 8. dodge_dash (14f = 0.47s: Low athletic combat dash-tuck!)
    dodge_p = {
        "Hips":       {"rot": (42, 18, -8), "loc": (0, -0.34, 0)},
        "Spine":      {"rot": (24, 10, -4)},
        "Chest":      {"rot": (18, 8, -4)},
        "Neck":       {"rot": (-28, -14, 0)},
        "Head":       {"rot": (-24, -14, 4)},
        "UpperArm.R": {"rot": (56, -18, 28)},
        "Forearm.R":  {"rot": (-64, 12, 0)},
        "Weapon.R":   {"rot": (-32, 0, 12)},
        "UpperArm.L": {"rot": (-64, 24, -22)},
        "Forearm.L":  {"rot": (-96, -18, 0)},
        "Thigh.L":    {"rot": (-78, 0, -10)}, "Shin.L": {"rot": (92, 0, 0)},
        "Thigh.R":    {"rot": (52, 0, 10)},  "Shin.R": {"rot": (64, 0, 0)},
        "Cape_01":    {"rot": (72, 0, 0)}, "Cape_02": {"rot": (28, 0, 0)},
    }
    bake_action(arm_obj, "dodge_dash", [(0, g0), (4, dodge_p), (9, dodge_p), (14, g0)])

    # 9 & 10. jump_rise & jump_fall
    j_rise = {
        "Hips":       {"rot": (10, 12, 0), "loc": (0, 0.04, 0)},
        "Spine":      {"rot": (-4, 6, 0)},
        "Chest":      {"rot": (-6, 6, 0)},
        "UpperArm.R": {"rot": (-38, -18, 28)}, "Forearm.R": {"rot": (-62, 14, 0)},
        "UpperArm.L": {"rot": (-74, 14, -34)}, "Forearm.L": {"rot": (-56, -12, 0)},
        "Thigh.L":    {"rot": (-74, 0, -8)},  "Shin.L": {"rot": (96, 0, 0)},
        "Thigh.R":    {"rot": (-24, 0, 8)},   "Shin.R": {"rot": (42, 0, 0)},
        "Cape_01":    {"rot": (22, 0, 0)}, "Cape_02": {"rot": (12, 0, 0)},
    }
    j_fall = {
        "Hips":       {"rot": (16, 14, 0), "loc": (0, -0.02, 0)},
        "Spine":      {"rot": (6, 8, 0)},
        "Chest":      {"rot": (4, 8, 0)},
        "UpperArm.R": {"rot": (-68, -22, 46)}, "Forearm.R": {"rot": (-44, 16, 0)},
        "UpperArm.L": {"rot": (-88, 18, -52)}, "Forearm.L": {"rot": (-36, -14, 0)},
        "Thigh.L":    {"rot": (-48, 0, -10)}, "Shin.L": {"rot": (72, 0, 0)},
        "Thigh.R":    {"rot": (12, 0, 10)},   "Shin.R": {"rot": (38, 0, 0)},
        "Cape_01":    {"rot": (78, 0, 0)}, "Cape_02": {"rot": (36, 0, 0)},
    }
    bake_action(arm_obj, "jump_rise", [(0, j_rise), (12, j_rise)])
    bake_action(arm_obj, "jump_fall", [(0, j_fall), (12, j_fall)])

    # 11 & 12. air_slash_1 & air_slash_2
    bake_action(arm_obj, "air_slash_1", [(0, j_rise), (4, l1_wind), (8, l1_strike), (14, j_fall)])
    bake_action(arm_obj, "air_slash_2", [(0, l1_strike), (4, l2_wind), (8, l2_strike), (14, j_fall)])

    # 13 & 14. plunge_fall & plunge_land
    pl_fall = {
        "Hips":       {"rot": (22, 0, 0), "loc": (0, 0, 0)},
        "Spine":      {"rot": (14, 0, 0)},
        "Chest":      {"rot": (10, 0, 0)},
        "UpperArm.R": {"rot": (-158, -12, 16)}, "Forearm.R": {"rot": (-48, 12, 0)},
        "Weapon.R":   {"rot": (-24, 0, 0)},
        "UpperArm.L": {"rot": (-144, 24, -22)}, "Forearm.L": {"rot": (-62, -16, 0)},
        "Thigh.L":    {"rot": (-64, 0, -12)}, "Shin.L": {"rot": (98, 0, 0)},
        "Thigh.R":    {"rot": (-28, 0, 12)},  "Shin.R": {"rot": (72, 0, 0)},
        "Cape_01":    {"rot": (96, 0, 0)}, "Cape_02": {"rot": (40, 0, 0)},
    }
    bake_action(arm_obj, "plunge_fall", [(0, pl_fall), (10, pl_fall)])
    bake_action(arm_obj, "plunge_land", [(0, pl_fall), (4, h_slam), (12, h_slam), (18, g0)])

    # 15 & 16. guard_loop, parry_deflect, channel_loop, ult_cast, hit_react, death
    guard_p = {
        "Hips":       {"rot": (16, 26, 0), "loc": (0, -0.14, 0)},
        "Spine":      {"rot": (8, 10, 0)},
        "Chest":      {"rot": (6, 10, 0)},
        "Neck":       {"rot": (-8, -22, 0)},
        "Head":       {"rot": (-6, -22, 0)},
        "UpperArm.R": {"rot": (-68, 42, -18)},
        "Forearm.R":  {"rot": (-92, -26, 24)},
        "Hand.R":     {"rot": (-14, -18, 22)},
        "Weapon.R":   {"rot": (24, 0, 32)},
        "UpperArm.L": {"rot": (-64, -26, 16)},
        "Forearm.L":  {"rot": (-88, 22, 0)},
        "Thigh.L":    {"rot": (-44, 0, -12)}, "Shin.L": {"rot": (52, 0, 0)},
        "Thigh.R":    {"rot": (28, 0, 12)},  "Shin.R": {"rot": (34, 0, 0)},
    }
    parry_p = {
        "Hips":       {"rot": (-4, -36, -6), "loc": (0, -0.04, 0)},
        "Spine":      {"rot": (-6, -18, -4)},
        "Chest":      {"rot": (-8, -20, -4)},
        "Head":       {"rot": (6, 36, 0)},
        "UpperArm.R": {"rot": (-126, -34, 48)},
        "Forearm.R":  {"rot": (-28, 28, 14)},
        "Weapon.R":   {"rot": (24, 0, -18)},
        "UpperArm.L": {"rot": (24, 22, -46)},
        "Forearm.L":  {"rot": (-46, -14, 0)},
        "Thigh.L":    {"rot": (-28, 0, -12)}, "Shin.L": {"rot": (32, 0, 0)},
        "Thigh.R":    {"rot": (20, 0, 12)},  "Shin.R": {"rot": (22, 0, 0)},
        "Cape_01":    {"rot": (58, -32, 0)},
    }
    chan_p = {
        "Hips":       {"rot": (8, 12, 0), "loc": (0, -0.08, 0)},
        "Spine":      {"rot": (4, 6, 0)},
        "Chest":      {"rot": (2, 6, 0)},
        "Head":       {"rot": (-6, -16, 0)},
        "UpperArm.R": {"rot": (-78, -14, 18)}, "Forearm.R": {"rot": (-66, 16, 0)},
        "Weapon.R":   {"rot": (-20, 0, 0)},
        "UpperArm.L": {"rot": (-84, 16, -18)}, "Forearm.L": {"rot": (-54, -18, 0)},
        "Thigh.L":    {"rot": (-30, 0, -10)}, "Shin.L": {"rot": (34, 0, 0)},
        "Thigh.R":    {"rot": (18, 0, 10)},  "Shin.R": {"rot": (24, 0, 0)},
        "Cape_01":    {"rot": (32, 0, 0)}, "Cape_02": {"rot": (18, 0, 0)},
    }
    ult_raise = {
        "Hips":       {"rot": (-8, -24, -4), "loc": (0, -0.06, 0)},
        "Spine":      {"rot": (-10, -12, -2)},
        "Chest":      {"rot": (-12, -14, -2)},
        "Head":       {"rot": (-12, 24, 0)},
        "Clavicle.R": {"rot": (-24, 0, 14)},
        "UpperArm.R": {"rot": (-166, -16, 22)},
        "Forearm.R":  {"rot": (-24, 12, 0)},
        "Weapon.R":   {"rot": (-14, 0, 0)},
        "UpperArm.L": {"rot": (-98, 28, -32)},
        "Forearm.L":  {"rot": (-42, -20, 0)},
        "Thigh.L":    {"rot": (-34, 0, -12)}, "Shin.L": {"rot": (38, 0, 0)},
        "Thigh.R":    {"rot": (24, 0, 12)},  "Shin.R": {"rot": (26, 0, 0)},
        "Cape_01":    {"rot": (76, 0, 0)}, "Cape_02": {"rot": (34, 0, 0)},
    }
    ult_drop = {
        "Hips":       {"rot": (26, 38, 6), "loc": (0, -0.22, 0)},
        "Spine":      {"rot": (18, 18, 4)},
        "Chest":      {"rot": (14, 20, 4)},
        "Head":       {"rot": (-16, -34, 0)},
        "UpperArm.R": {"rot": (-62, 34, -24)},
        "Forearm.R":  {"rot": (-18, -22, 0)},
        "Weapon.R":   {"rot": (32, 0, 12)},
        "UpperArm.L": {"rot": (36, -24, -48)},
        "Forearm.L":  {"rot": (-44, 0, 0)},
        "Thigh.L":    {"rot": (-58, 0, -12)}, "Shin.L": {"rot": (66, 0, 0)},
        "Thigh.R":    {"rot": (42, 0, 12)},  "Shin.R": {"rot": (28, 0, 0)},
        "Cape_01":    {"rot": (84, 28, 0)}, "Cape_02": {"rot": (38, 18, 0)},
    }
    hit_p = {
        "Hips":       {"rot": (-18, -12, 6), "loc": (0, -0.10, 0)},
        "Spine":      {"rot": (-16, -8, 4)},
        "Chest":      {"rot": (-18, -8, 4)},
        "Head":       {"rot": (-22, 10, 8)},
        "UpperArm.R": {"rot": (-44, -22, 46)}, "Forearm.R": {"rot": (-52, 0, 0)},
        "UpperArm.L": {"rot": (-48, 22, -46)}, "Forearm.L": {"rot": (-56, 0, 0)},
        "Thigh.L":    {"rot": (-26, 0, -10)}, "Shin.L": {"rot": (34, 0, 0)},
        "Thigh.R":    {"rot": (22, 0, 10)},  "Shin.R": {"rot": (32, 0, 0)},
    }
    bake_action(arm_obj, "guard_loop",   [(0, guard_p), (15, guard_p)])
    bake_action(arm_obj, "parry_deflect", [(0, guard_p), (4, parry_p), (10, parry_p), (16, g0)])
    bake_action(arm_obj, "channel_loop", [(0, chan_p), (15, chan_p)])
    bake_action(arm_obj, "ult_cast",     [(0, g0), (5, ult_raise), (12, ult_raise), (16, ult_drop), (24, ult_drop), (30, g0)])
    bake_action(arm_obj, "hit_react",    [(0, g0), (3, hit_p), (8, hit_p), (14, g0)])


def bake_paladin_animations(arm_obj):
    """Bakes heavy paladin Boss animations for Cassius (with tower shield + greatsword)."""
    idle_a = {
        "Hips":       {"rot": (6, 18, 0), "loc": (0, -0.05, 0)},
        "Spine":      {"rot": (4, 6, 0)}, "Chest": {"rot": (4, 8, 0)},
        "Head":       {"rot": (-4, -18, 0)},
        "UpperArm.R": {"rot": (-20, -14, 16)}, "Forearm.R": {"rot": (-44, 12, 0)},
        "Weapon.R":   {"rot": (-8, 0, 0)},
        "UpperArm.L": {"rot": (-38, 28, -14)}, "Forearm.L": {"rot": (-78, -28, 12)},
        "Thigh.L":    {"rot": (-20, 0, -8)}, "Shin.L": {"rot": (22, 0, 0)},
        "Thigh.R":    {"rot": (14, 0, 8)},  "Shin.R": {"rot": (16, 0, 0)},
        "Cape_01":    {"rot": (10, 0, 0)},
    }
    idle_b = dict(idle_a)
    idle_b["Chest"] = {"rot": (7, 8, 0)}
    idle_b["Cape_01"] = {"rot": (14, 0, 0)}
    bake_action(arm_obj, "idle", [(0, idle_a), (24, idle_b), (48, idle_a)])

    # Heavy march walk
    w_a = {
        "Hips": {"rot": (10, -10, 3), "loc": (0, -0.06, 0)},
        "Spine": {"rot": (6, 8, -2)}, "Chest": {"rot": (6, 10, -2)},
        "Head": {"rot": (-6, -8, 0)},
        "UpperArm.R": {"rot": (14, -12, 18)}, "Forearm.R": {"rot": (-38, 10, 0)},
        "UpperArm.L": {"rot": (-46, 26, -14)}, "Forearm.L": {"rot": (-82, -26, 10)},
        "Thigh.L": {"rot": (-36, 0, -6)}, "Shin.L": {"rot": (28, 0, 0)},
        "Thigh.R": {"rot": (28, 0, 6)},  "Shin.R": {"rot": (38, 0, 0)},
        "Cape_01": {"rot": (22, 0, 0)},
    }
    w_b = {
        "Hips": {"rot": (10, 10, -3), "loc": (0, -0.06, 0)},
        "Spine": {"rot": (6, -8, 2)}, "Chest": {"rot": (6, -10, 2)},
        "Head": {"rot": (-6, 8, 0)},
        "UpperArm.R": {"rot": (-22, -12, 18)}, "Forearm.R": {"rot": (-48, 10, 0)},
        "UpperArm.L": {"rot": (-32, 26, -14)}, "Forearm.L": {"rot": (-74, -26, 10)},
        "Thigh.L": {"rot": (28, 0, -6)}, "Shin.L": {"rot": (38, 0, 0)},
        "Thigh.R": {"rot": (-36, 0, 6)}, "Shin.R": {"rot": (28, 0, 0)},
        "Cape_01": {"rot": (22, 0, 0)},
    }
    bake_action(arm_obj, "walk", [(0, w_a), (14, w_b), (28, w_a)])

    # Windup slash & explosive slash
    ws = {
        "Hips": {"rot": (8, -42, -6), "loc": (0, -0.14, 0)},
        "Spine": {"rot": (4, -22, -4)}, "Chest": {"rot": (2, -22, -4)},
        "Head": {"rot": (-4, 48, 0)},
        "UpperArm.R": {"rot": (-124, -44, 48)}, "Forearm.R": {"rot": (-78, 20, 0)},
        "UpperArm.L": {"rot": (-48, 24, -18)}, "Forearm.L": {"rot": (-72, -24, 0)},
        "Thigh.L": {"rot": (-34, 0, -10)}, "Shin.L": {"rot": (38, 0, 0)},
        "Thigh.R": {"rot": (26, 0, 12)},  "Shin.R": {"rot": (32, 0, 0)},
        "Cape_01": {"rot": (34, -22, 0)},
    }
    sl = {
        "Hips": {"rot": (22, 48, 8), "loc": (0, -0.20, 0)},
        "Spine": {"rot": (16, 26, 6)}, "Chest": {"rot": (14, 24, 6)},
        "Head": {"rot": (-14, -48, 0)},
        "UpperArm.R": {"rot": (-72, 62, -48)}, "Forearm.R": {"rot": (-22, -32, 0)},
        "Weapon.R": {"rot": (30, 0, 16)},
        "UpperArm.L": {"rot": (26, -24, -36)}, "Forearm.L": {"rot": (-64, 0, 0)},
        "Thigh.L": {"rot": (-56, 0, -12)}, "Shin.L": {"rot": (64, 0, 0)},
        "Thigh.R": {"rot": (40, 0, 12)},  "Shin.R": {"rot": (24, 0, 0)},
        "Cape_01": {"rot": (56, 36, 0)},
    }
    bake_action(arm_obj, "windup_slash", [(0, idle_a), (10, ws), (18, ws)])
    bake_action(arm_obj, "slash",        [(0, ws), (5, sl), (12, sl), (18, idle_a)])

    # Shield bash windup & ram
    wb = {
        "Hips": {"rot": (18, 36, 4), "loc": (0, -0.18, 0)},
        "Spine": {"rot": (12, 18, 2)}, "Chest": {"rot": (10, 18, 2)},
        "Head": {"rot": (-14, -38, 0)},
        "UpperArm.L": {"rot": (-68, 42, -12)}, "Forearm.L": {"rot": (-96, -34, 14)},
        "UpperArm.R": {"rot": (26, -18, 24)},  "Forearm.R": {"rot": (-58, 0, 0)},
        "Thigh.L": {"rot": (-44, 0, -12)}, "Shin.L": {"rot": (52, 0, 0)},
        "Thigh.R": {"rot": (34, 0, 12)},  "Shin.R": {"rot": (44, 0, 0)},
    }
    sb = {
        "Hips": {"rot": (32, -26, -6), "loc": (0, -0.24, 0)},
        "Spine": {"rot": (18, -14, -4)}, "Chest": {"rot": (16, -14, -4)},
        "Head": {"rot": (-22, 28, 0)},
        "UpperArm.L": {"rot": (-96, -18, 12)}, "Forearm.L": {"rot": (-34, -12, 0)},
        "UpperArm.R": {"rot": (42, -22, 32)},  "Forearm.R": {"rot": (-44, 0, 0)},
        "Thigh.L": {"rot": (-62, 0, -12)}, "Shin.L": {"rot": (66, 0, 0)},
        "Thigh.R": {"rot": (48, 0, 12)},  "Shin.R": {"rot": (18, 0, 0)},
        "Cape_01": {"rot": (68, 0, 0)},
    }
    bake_action(arm_obj, "windup_shield_bash", [(0, idle_a), (10, wb), (18, wb)])
    bake_action(arm_obj, "shield_bash",        [(0, wb), (5, sb), (14, sb), (20, idle_a)])

    # Heavy slam windup & ground crush
    wh = {
        "Hips": {"rot": (-14, -12, 0), "loc": (0, 0.08, 0)},
        "Spine": {"rot": (-14, -6, 0)}, "Chest": {"rot": (-16, -6, 0)},
        "Head": {"rot": (16, 12, 0)},
        "UpperArm.R": {"rot": (-166, -14, 16)}, "Forearm.R": {"rot": (-52, 16, 0)},
        "UpperArm.L": {"rot": (-132, 22, -24)}, "Forearm.L": {"rot": (-64, -18, 0)},
        "Thigh.L": {"rot": (-28, 0, -12)}, "Shin.L": {"rot": (24, 0, 0)},
        "Thigh.R": {"rot": (22, 0, 12)},  "Shin.R": {"rot": (24, 0, 0)},
        "Cape_01": {"rot": (46, 0, 0)},
    }
    hs = {
        "Hips": {"rot": (38, 16, 0), "loc": (0, -0.34, 0)},
        "Spine": {"rot": (22, 8, 0)}, "Chest": {"rot": (20, 8, 0)},
        "Head": {"rot": (-18, -14, 0)},
        "UpperArm.R": {"rot": (-46, 12, -8)}, "Forearm.R": {"rot": (-18, 0, 0)},
        "Weapon.R": {"rot": (44, 0, 0)},
        "UpperArm.L": {"rot": (28, -22, -38)}, "Forearm.L": {"rot": (-54, 0, 0)},
        "Thigh.L": {"rot": (-74, 0, -14)}, "Shin.L": {"rot": (86, 0, 0)},
        "Thigh.R": {"rot": (48, 0, 14)},  "Shin.R": {"rot": (56, 0, 0)},
        "Cape_01": {"rot": (78, 0, 0)},
    }
    bake_action(arm_obj, "windup_heavy_slam", [(0, idle_a), (14, wh), (24, wh)])
    bake_action(arm_obj, "heavy_slam",        [(0, wh), (5, hs), (14, hs), (22, idle_a)])

    # Staggered (dropping dramatically onto one knee!)
    stag = {
        "Hips": {"rot": (26, 8, 4), "loc": (0, -0.44, 0)},
        "Spine": {"rot": (24, 4, 2)}, "Chest": {"rot": (22, 4, 2)},
        "Neck": {"rot": (18, 0, 0)}, "Head": {"rot": (22, -8, 6)},
        "UpperArm.R": {"rot": (-18, 12, 22)}, "Forearm.R": {"rot": (-34, 0, 0)},
        "UpperArm.L": {"rot": (-32, -16, -24)}, "Forearm.L": {"rot": (-46, 0, 0)},
        "Thigh.L": {"rot": (-84, 0, -12)}, "Shin.L": {"rot": (92, 0, 0)},
        "Thigh.R": {"rot": (26, 0, 12)},  "Shin.R": {"rot": (108, 0, 0)},
        "Cape_01": {"rot": (28, 0, 0)},
    }
    bake_action(arm_obj, "staggered", [(0, stag), (20, stag)])


def bake_scout_animations(arm_obj):
    """Bakes agile hunter animations for Patrol Scout."""
    idle = {
        "Hips": {"rot": (14, 22, 0), "loc": (0, -0.10, 0)},
        "Spine": {"rot": (10, 8, 0)}, "Chest": {"rot": (8, 8, 0)},
        "Head": {"rot": (-14, -24, 0)},
        "UpperArm.R": {"rot": (-32, -18, 18)}, "Forearm.R": {"rot": (-62, 16, 0)},
        "UpperArm.L": {"rot": (-42, 22, -18)}, "Forearm.L": {"rot": (-74, -18, 0)},
        "Thigh.L": {"rot": (-34, 0, -10)}, "Shin.L": {"rot": (38, 0, 0)},
        "Thigh.R": {"rot": (22, 0, 10)},  "Shin.R": {"rot": (30, 0, 0)},
        "Cape_01": {"rot": (16, 0, 0)},
    }
    bake_action(arm_obj, "idle", [(0, idle), (20, idle)])

    # Fast hunter run
    r_a = {
        "Hips": {"rot": (22, -14, 4), "loc": (0, -0.14, 0)},
        "Spine": {"rot": (14, 10, -2)}, "Chest": {"rot": (12, 14, -2)},
        "Head": {"rot": (-18, -10, 0)},
        "UpperArm.R": {"rot": (28, -12, 20)}, "Forearm.R": {"rot": (-54, 0, 0)},
        "UpperArm.L": {"rot": (-52, 14, -16)}, "Forearm.L": {"rot": (-84, 0, 0)},
        "Thigh.L": {"rot": (-62, 0, -6)}, "Shin.L": {"rot": (42, 0, 0)},
        "Thigh.R": {"rot": (44, 0, 6)},  "Shin.R": {"rot": (66, 0, 0)},
        "Cape_01": {"rot": (42, 0, 0)},
    }
    r_b = {
        "Hips": {"rot": (22, 14, -4), "loc": (0, -0.14, 0)},
        "Spine": {"rot": (14, -10, 2)}, "Chest": {"rot": (12, -14, 2)},
        "Head": {"rot": (-18, 10, 0)},
        "UpperArm.R": {"rot": (-16, -12, 20)}, "Forearm.R": {"rot": (-66, 0, 0)},
        "UpperArm.L": {"rot": (32, 14, -16)}, "Forearm.L": {"rot": (-58, 0, 0)},
        "Thigh.L": {"rot": (44, 0, -6)}, "Shin.L": {"rot": (66, 0, 0)},
        "Thigh.R": {"rot": (-62, 0, 6)}, "Shin.R": {"rot": (42, 0, 0)},
        "Cape_01": {"rot": (42, 0, 0)},
    }
    bake_action(arm_obj, "run", [(0, r_a), (10, r_b), (20, r_a)])

    ws = {
        "Hips": {"rot": (16, -46, -6), "loc": (0, -0.16, 0)},
        "Spine": {"rot": (10, -24, 0)}, "Chest": {"rot": (8, -24, 0)},
        "Head": {"rot": (-12, 52, 0)},
        "UpperArm.R": {"rot": (-108, -42, 46)}, "Forearm.R": {"rot": (-84, 18, 0)},
        "UpperArm.L": {"rot": (-54, 24, -18)}, "Forearm.L": {"rot": (-62, 0, 0)},
        "Thigh.L": {"rot": (-42, 0, -10)}, "Shin.L": {"rot": (48, 0, 0)},
        "Thigh.R": {"rot": (28, 0, 12)},  "Shin.R": {"rot": (40, 0, 0)},
    }
    sl = {
        "Hips": {"rot": (24, 46, 6), "loc": (0, -0.20, 0)},
        "Spine": {"rot": (16, 26, 4)}, "Chest": {"rot": (14, 26, 4)},
        "Head": {"rot": (-16, -48, 0)},
        "UpperArm.R": {"rot": (-76, 62, -46)}, "Forearm.R": {"rot": (-22, -28, 0)},
        "Weapon.R": {"rot": (28, 0, 14)},
        "UpperArm.L": {"rot": (38, -22, -42)}, "Forearm.L": {"rot": (-48, 0, 0)},
        "Thigh.L": {"rot": (-56, 0, -12)}, "Shin.L": {"rot": (66, 0, 0)},
        "Thigh.R": {"rot": (42, 0, 12)},  "Shin.R": {"rot": (22, 0, 0)},
        "Cape_01": {"rot": (54, 28, 0)},
    }
    lunge = {
        "Hips": {"rot": (34, -28, -4), "loc": (0, -0.28, 0)},
        "Spine": {"rot": (18, -14, 0)}, "Chest": {"rot": (16, -14, 0)},
        "Head": {"rot": (-22, 28, 0)},
        "UpperArm.R": {"rot": (-96, 8, 6)}, "Forearm.R": {"rot": (-10, 0, 0)},
        "Weapon.R": {"rot": (24, 0, 0)},
        "UpperArm.L": {"rot": (62, -16, -44)}, "Forearm.L": {"rot": (-22, 0, 0)},
        "Thigh.L": {"rot": (-72, 0, -10)}, "Shin.L": {"rot": (78, 0, 0)},
        "Thigh.R": {"rot": (58, 0, 10)},  "Shin.R": {"rot": (14, 0, 0)},
        "Cape_01": {"rot": (68, 0, 0)},
    }
    stag = {
        "Hips": {"rot": (-16, -10, 6), "loc": (0, -0.18, 0)},
        "Spine": {"rot": (-14, -6, 4)}, "Chest": {"rot": (-16, -6, 4)},
        "Head": {"rot": (-18, 8, 8)},
        "UpperArm.R": {"rot": (-36, -24, 48)}, "Forearm.R": {"rot": (-54, 0, 0)},
        "UpperArm.L": {"rot": (-36, 24, -48)}, "Forearm.L": {"rot": (-54, 0, 0)},
        "Thigh.L": {"rot": (-34, 0, -10)}, "Shin.L": {"rot": (46, 0, 0)},
        "Thigh.R": {"rot": (24, 0, 10)},  "Shin.R": {"rot": (38, 0, 0)},
    }
    bake_action(arm_obj, "windup_slash", [(0, idle), (8, ws), (14, ws)])
    bake_action(arm_obj, "slash",        [(0, ws), (5, sl), (10, sl), (16, idle)])
    bake_action(arm_obj, "windup_lunge", [(0, idle), (8, ws), (14, ws)])
    bake_action(arm_obj, "lunge",        [(0, ws), (4, lunge), (12, lunge), (18, idle)])
    bake_action(arm_obj, "staggered",    [(0, stag), (16, stag)])


def bake_floating_caster_animations(arm_obj):
    """Bakes regal levitating dark-fantasy caster animations for Vera & Archivist."""
    fl_a = {
        "Hips": {"rot": (-4, 8, 0), "loc": (0, 0.0, 0)},
        "Spine": {"rot": (-4, 4, 0)}, "Chest": {"rot": (-4, 4, 0)},
        "Head": {"rot": (6, -10, 0)},
        "UpperArm.R": {"rot": (-28, -18, 22)}, "Forearm.R": {"rot": (-48, 16, 0)},
        "UpperArm.L": {"rot": (-34, 20, -24)}, "Forearm.L": {"rot": (-56, -18, 0)},
        "Cape_01": {"rot": (16, 0, 0)}, "Cape_02": {"rot": (8, 0, 0)},
    }
    fl_b = {
        "Hips": {"rot": (-6, -8, 0), "loc": (0, 0.08, 0)},
        "Spine": {"rot": (-2, -4, 0)}, "Chest": {"rot": (-2, -4, 0)},
        "Head": {"rot": (4, 10, 0)},
        "UpperArm.R": {"rot": (-36, -14, 28)}, "Forearm.R": {"rot": (-54, 14, 0)},
        "UpperArm.L": {"rot": (-28, 16, -28)}, "Forearm.L": {"rot": (-48, -16, 0)},
        "Cape_01": {"rot": (24, 0, 0)}, "Cape_02": {"rot": (14, 0, 0)},
    }
    bake_action(arm_obj, "idle", [(0, fl_a), (24, fl_b), (48, fl_a)])

    cw = {
        "Hips": {"rot": (-5, 0, 0), "loc": (0, 0.14, 0)},
        "Spine": {"rot": (-4, 0, 0)}, "Chest": {"rot": (-5, 0, 0)},
        "Head": {"rot": (-4, 0, 0)},
        "UpperArm.R": {"rot": (-138, -24, 42)}, "Forearm.R": {"rot": (-34, 18, 0)},
        "UpperArm.L": {"rot": (-134, 24, -42)}, "Forearm.L": {"rot": (-36, -18, 0)},
        "Cape_01": {"rot": (42, 0, 0)}, "Cape_02": {"rot": (22, 0, 0)},
    }
    cr = {
        "Hips": {"rot": (18, 0, 0), "loc": (0, -0.06, 0)},
        "Spine": {"rot": (12, 0, 0)}, "Chest": {"rot": (14, 0, 0)},
        "Head": {"rot": (-10, 0, 0)},
        "UpperArm.R": {"rot": (-82, 22, 62)}, "Forearm.R": {"rot": (-14, -18, 0)},
        "UpperArm.L": {"rot": (-82, -22, -62)}, "Forearm.L": {"rot": (-14, 18, 0)},
        "Cape_01": {"rot": (66, 0, 0)}, "Cape_02": {"rot": (34, 0, 0)},
    }
    sl = {
        "Hips": {"rot": (16, 42, 6), "loc": (0, -0.04, 0)},
        "Spine": {"rot": (10, 22, 4)}, "Chest": {"rot": (10, 24, 4)},
        "Head": {"rot": (-10, -40, 0)},
        "UpperArm.R": {"rot": (-78, 56, -42)}, "Forearm.R": {"rot": (-24, -28, 0)},
        "UpperArm.L": {"rot": (26, -18, -46)}, "Forearm.L": {"rot": (-44, 0, 0)},
        "Cape_01": {"rot": (52, 28, 0)},
    }
    stag = {
        "Hips": {"rot": (22, 0, 6), "loc": (0, -0.22, 0)},
        "Spine": {"rot": (18, 0, 4)}, "Chest": {"rot": (20, 0, 4)},
        "Head": {"rot": (24, -10, 6)},
        "UpperArm.R": {"rot": (-22, 16, 36)}, "Forearm.R": {"rot": (-48, 0, 0)},
        "UpperArm.L": {"rot": (-22, -16, -36)}, "Forearm.L": {"rot": (-48, 0, 0)},
        "Cape_01": {"rot": (24, 0, 0)},
    }
    bake_action(arm_obj, "cast_windup",  [(0, fl_a), (12, cw), (20, cw)])
    bake_action(arm_obj, "cast_release", [(0, cw), (5, cr), (14, cr), (22, fl_a)])
    bake_action(arm_obj, "slash",        [(0, cw), (5, sl), (12, sl), (18, fl_a)])
    bake_action(arm_obj, "staggered",    [(0, stag), (18, stag)])


def export_rigged_glb(out_path: str):
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        export_yup=True,
        export_apply=False,
        export_normals=True,
        export_tangents=True,
        export_materials='EXPORT',
        export_skins=True,
        export_animations=True,
        export_animation_mode='NLA_TRACKS',
        export_nla_strips=True,
        export_force_sampling=True,
        export_frame_step=1,
    )
    print(f"  [RIGGED GLB] Exported {out_path}")
