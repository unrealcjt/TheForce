"""Rebuild all 6 hero & Boss 3D character models for TheForce in Blender 5.1.2 with:
  - True 26-bone Smooth-Skinned Humanoid Armatures (Hips/Spine/Chest/Neck/Head,
    Clavicle/UpperArm/Forearm/Hand/Weapon, Thigh/Shin/Foot, 4-bone Flowing Cape, 3-bone Split Coattails)
  - High-detail 7.5-head dark-fantasy sculpted anatomy (real jawline/nose/brow/eyes,
    26+ curved layered hair locks, tailored gothic trenchcoats, riveted layered pauldrons,
    gauntleted fingers, knee poleyns & cavalry boots)
  - Multi-bone Bezier keyframed combat animations baked natively into each .glb
  - 100% preserved backward-compatible node contracts (TorsoPivot, WeaponPivot, ArmorShell,
    AlloyCore, MaskShell, BarrierShell, AstrolabeHaloPivot, GyroOuterPivot, etc.)

Run via:
  blender --background --python tools/blender/build_characters.py
"""
import os
import sys
import math
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from rig_and_anim_core import (
    clear_scene,
    make_mat,
    finalize_skinned_mesh,
    attach_rigid_mesh_to_bone,
    make_chain_weight_fn,
    create_humanoid_armature,
    add_bevel_box,
    add_lofted_tube,
    add_sphere,
    add_torus,
    add_sculpted_head_and_hair,
    add_gothic_knight_helm,
    add_gothic_pauldron,
    add_sculpted_arm_mesh,
    add_sculpted_leg_mesh,
    add_skinned_cape_mesh,
    add_sculpted_sword_mesh,
    bake_action,
    bake_lance_animations,
    bake_paladin_animations,
    bake_scout_animations,
    bake_floating_caster_animations,
    export_rigged_glb,
)

OUT_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", "..", "assets", "models"))
os.makedirs(OUT_DIR, exist_ok=True)


def add_bone_socket_world(name: str, arm_obj, bone_name: str, world_pos: Vector = None):
    """Creates a clean bone-parented Empty at an exact world position (zero parent_inverse bugs)."""
    bone = arm_obj.data.bones[bone_name]
    bmat = bone.matrix_local.to_3x3()
    btail = bone.tail_local
    if world_pos is None:
        local_loc = Vector((0.0, 0.0, 0.0))
    else:
        local_loc = bmat.inverted() @ (world_pos - btail)
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.parent = arm_obj
    obj.parent_type = 'BONE'
    obj.parent_bone = bone_name
    obj.location = local_loc
    return obj


def attach_compat_sockets(arm_obj, J: dict, has_legs: bool = True, has_cape: bool = True):
    """Adds backward-compatible named bone sockets so all existing tests & VFX attachment logic
    work seamlessly alongside the new 26-bone Skeleton3D."""
    add_bone_socket_world("TorsoPivot",    arm_obj, "Chest",      J["chest"])
    add_bone_socket_world("HeadPivot",     arm_obj, "Head",       J["head"])
    add_bone_socket_world("LeftArmPivot",  arm_obj, "UpperArm.L", J["shld_L"])
    add_bone_socket_world("RightArmPivot", arm_obj, "UpperArm.R", J["shld_R"])
    add_bone_socket_world("WeaponPivot",   arm_obj, "Weapon.R",   J["weapon_R"])
    if has_cape:
        add_bone_socket_world("CapePivot", arm_obj, "Cape_01",    J["cape_0"])
    if has_legs:
        add_bone_socket_world("LeftLegPivot",  arm_obj, "Thigh.L", J["hip_L"])
        add_bone_socket_world("RightLegPivot", arm_obj, "Thigh.R", J["hip_R"])


def make_multi_mat_skinned_mesh(name: str, bm_mat_pairs: list, arm_obj, weight_fn,
                                smooth: bool = True, uv_scale: float = 1.8):
    """Merges multiple (bmesh, material) pairs into ONE multi-material skinned mesh so toggleable
    composite props (ArmorShell, AlloyCore, MaskShell) hide/show with a single node!"""
    combined = bmesh.new()
    mats = []
    for mat_idx, (bm_src, mat) in enumerate(bm_mat_pairs):
        mats.append(mat)
        bmesh.ops.recalc_face_normals(bm_src, faces=bm_src.faces)
        bmesh.ops.triangulate(bm_src, faces=bm_src.faces)
        vert_map = {}
        for v in bm_src.verts:
            vert_map[v.index] = combined.verts.new(v.co)
        for f in bm_src.faces:
            try:
                nf = combined.faces.new([vert_map[v.index] for v in f.verts])
                nf.material_index = mat_idx
            except ValueError:
                pass
        bm_src.free()

    uv_layer = combined.loops.layers.uv.verify()
    for face in combined.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                loop[uv_layer].uv = (co.x * uv_scale, co.y * uv_scale)
            elif ax >= ay and ax >= az:
                loop[uv_layer].uv = (co.y * uv_scale, co.z * uv_scale)
            else:
                loop[uv_layer].uv = (co.x * uv_scale, co.z * uv_scale)

    mesh = bpy.data.meshes.new(name + "_Mesh")
    combined.to_mesh(mesh)
    combined.free()
    if smooth:
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    for m in mats:
        mesh.materials.append(m)

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.parent = arm_obj
    mod = obj.modifiers.new(name="Armature", type='ARMATURE')
    mod.object = arm_obj

    vgroups = {}
    for v in mesh.vertices:
        wdict = weight_fn(v.co)
        items = [(bn, float(w)) for bn, w in wdict.items() if w > 0.002]
        if not items:
            items = [("Chest", 1.0)]
        items.sort(key=lambda kv: kv[1], reverse=True)
        items = items[:4]
        tot = sum(w for _, w in items)
        for bn, w in items:
            vg = vgroups.get(bn)
            if vg is None:
                vg = obj.vertex_groups.new(name=bn)
                vgroups[bn] = vg
            vg.add([v.index], w / tot, 'REPLACE')
    return obj


def add_split_coattails(bm_coat, bm_trim, hips_z: float, scale: float = 1.0):
    """Builds tailored 3-panel split dark-fantasy coat tails (Left, Right, Back) so legs never
    clip through a stiff cylinder skirt during deep lunges & sprints!"""
    s = scale
    panels = [
        # (center_ang_deg, arc_deg, top_r, bot_r, length)
        (16,  54, 0.175 * s, 0.255 * s, 0.56 * s),   # Left panel (+X)
        (164, 54, 0.175 * s, 0.255 * s, 0.56 * s),   # Right panel (-X)
        (90,  72, 0.172 * s, 0.270 * s, 0.64 * s),   # Back swallowtail (+Y)
    ]
    rows, cols = 8, 6
    thick = 0.016 * s
    for c_ang, arc, r0, r1, length in panels:
        gf, gb = [], []
        for r in range(rows + 1):
            v = r / float(rows)
            z = hips_z + 0.04 * s - v * length
            rad = r0 + (r1 - r0) * (v ** 1.15)
            rf, rb = [], []
            for c in range(cols + 1):
                u = (c / float(cols)) - 0.5
                a = math.radians(c_ang + u * arc)
                pleat = math.sin(u * math.pi * 4.0) * 0.014 * s * v
                cx, cy = math.cos(a), math.sin(a)
                rf.append(bm_coat.verts.new((cx * (rad - thick * 0.5 + pleat), cy * (rad - thick * 0.5 + pleat), z)))
                rb.append(bm_coat.verts.new((cx * (rad + thick * 0.5 + pleat), cy * (rad + thick * 0.5 + pleat), z)))
            gf.append(rf)
            gb.append(rb)
        for r in range(rows):
            for c in range(cols):
                bm_coat.faces.new((gf[r][c], gf[r][c + 1], gf[r + 1][c + 1], gf[r + 1][c]))
                bm_coat.faces.new((gb[r][c], gb[r + 1][c], gb[r + 1][c + 1], gb[r][c + 1]))
        for c in range(cols):
            bm_coat.faces.new((gf[0][c], gb[0][c], gb[0][c + 1], gf[0][c + 1]))
            bm_coat.faces.new((gf[rows][c], gf[rows][c + 1], gb[rows][c + 1], gb[rows][c]))
        for r in range(rows):
            bm_coat.faces.new((gf[r][0], gf[r + 1][0], gb[r + 1][0], gb[r][0]))
            bm_coat.faces.new((gf[r][cols], gb[r][cols], gb[r + 1][cols], gf[r + 1][cols]))
        # Subtle gilded embroidered hem strip along bottom of each panel
        if bm_trim is not None:
            for c in range(cols):
                u = ((c + 0.5) / float(cols)) - 0.5
                a = math.radians(c_ang + u * arc)
                z = hips_z + 0.04 * s - length
                add_bevel_box(bm_trim, (0.042 * s, 0.022 * s, 0.022 * s),
                              center=(math.cos(a) * r1, math.sin(a) * r1, z + 0.015 * s),
                              rot=(0, 0, a + math.pi * 0.5), bevel_w=0.003 * s, segs=1)


def make_coattail_weight_fn(hips_z: float):
    def _w(co: Vector):
        # Smooth transition from Hips at waist down into CoatTail_L / CoatTail_R / CoatTail_B
        t_drop = max(0.0, min(1.0, (hips_z + 0.02 - co.z) / 0.24))
        w_hips = 1.0 - t_drop
        if co.y > 0.08 and abs(co.x) < 0.16:
            tail_bn = "CoatTail_B"
        elif co.x >= 0.0:
            tail_bn = "CoatTail_L"
        else:
            tail_bn = "CoatTail_R"
        return {"Hips": w_hips, tail_bn: t_drop}
    return _w


def build_common_trunk_weight_fn(J: dict):
    return make_chain_weight_fn([
        ("Hips",  J["hips"].z - 0.14, J["spine"].z),
        ("Spine", J["spine"].z,       J["chest"].z),
        ("Chest", J["chest"].z,       J["neck"].z + 0.08),
    ], blend_half_width=0.085)


def build_arm_weight_fn(side: str, J: dict):
    sh = J["shld_" + side].z
    el = J["elbow_" + side].z
    wr = J["wrist_" + side].z
    he = J["hand_end_" + side].z
    return make_chain_weight_fn([
        ("UpperArm." + side, sh + 0.06, el),
        ("Forearm." + side,  el,        wr),
        ("Hand." + side,     wr,        he - 0.08),
    ], blend_half_width=0.045)


def build_leg_weight_fn(side: str, J: dict):
    hi = J["hip_" + side].z
    kn = J["knee_" + side].z
    an = J["ankle_" + side].z
    return make_chain_weight_fn([
        ("Thigh." + side, hi + 0.06, kn),
        ("Shin." + side,  kn,        an),
        ("Foot." + side,  an,        an - 0.15),
    ], blend_half_width=0.055)


def build_cape_weight_fn(J: dict):
    return make_chain_weight_fn([
        ("Cape_01", J["cape_0"].z + 0.05, J["cape_1"].z),
        ("Cape_02", J["cape_1"].z,        J["cape_2"].z),
        ("Cape_03", J["cape_2"].z,        J["cape_3"].z),
        ("Cape_04", J["cape_3"].z,        J["cape_4"].z - 0.20),
    ], blend_half_width=0.075)


# ---------------------------------------------------------------------------
# 1. LANCE (Player Protagonist - 26-Bone High-Detail Alchemist-Swordsman)
# ---------------------------------------------------------------------------
def build_lance():
    print("Building skinned animated lance.glb ...")
    clear_scene()
    arm_obj, J = create_humanoid_armature("LanceRig", scale=1.0, shoulder_w=0.22, hip_w=0.115,
                                          has_legs=True, has_cape=True, has_coattails=True)

    m_cloak = make_mat("Lance_Cloak", (0.11, 0.13, 0.19), 0.0, 0.84)
    m_lining = make_mat("Lance_CoatLining", (0.28, 0.10, 0.13), 0.0, 0.82)
    m_pants = make_mat("Lance_Pants", (0.14, 0.15, 0.20), 0.0, 0.80)
    m_leather = make_mat("Lance_Leather", (0.20, 0.14, 0.11), 0.06, 0.52)
    m_strap = make_mat("Lance_Strap", (0.27, 0.18, 0.12), 0.08, 0.48)
    m_steel = make_mat("Lance_Steel", (0.68, 0.72, 0.78), 0.94, 0.22)
    m_brass = make_mat("Lance_BrassGold", (0.84, 0.66, 0.30), 0.95, 0.20)
    m_blade = make_mat("Lance_Blade", (0.82, 0.86, 0.92), 0.96, 0.16)
    m_rune = make_mat("Lance_ForceRune", (0.26, 0.86, 1.0), 0.2, 0.14, emission=(0.24, 0.86, 1.0), emission_strength=3.0)
    m_skin = make_mat("Lance_Skin", (0.78, 0.63, 0.54), 0.0, 0.50)
    m_hair = make_mat("Lance_Hair", (0.10, 0.11, 0.15), 0.10, 0.36)
    m_eye = make_mat("Lance_Eye", (0.42, 0.84, 1.0), 0.1, 0.15, emission=(0.36, 0.80, 1.0), emission_strength=1.4)

    trunk_w = build_common_trunk_weight_fn(J)

    # --- Sculpted Heroic V-Taper Coat Bodice & Inner Vest ---
    bm_coat = bmesh.new()
    bm_lth = bmesh.new()
    bm_stl = bmesh.new()
    bm_brs = bmesh.new()
    bm_rn = bmesh.new()

    def _torso_sculpt(a, z, dx, dy):
        # Broad masculine chest pec contour in front (-Y) & shoulder blades in back (+Y)
        front = max(0.0, -math.sin(a))
        if z > 1.24 and z < 1.44:
            pec = math.sin((z - 1.24) / 0.20 * math.pi)
            dy -= front * pec * 0.018
        return dx, dy

    add_lofted_tube(bm_coat, [
        (0.88, 0.168, 0.125, 0, 0.005),  # Pelvis
        (0.98, 0.158, 0.118, 0, 0.002),  # Narrow tailored waist
        (1.09, 0.162, 0.120, 0, 0.000),  # Lower ribs
        (1.22, 0.190, 0.132, 0, 0.000),  # Mid chest
        (1.36, 0.222, 0.140, 0, 0.002),  # Broad hero shoulders
        (1.46, 0.205, 0.128, 0, 0.005),  # Trapezius
        (1.51, 0.095, 0.088, 0, 0.005),  # Collar base
    ], segs=24, shape_fn=_torso_sculpt)

    # Popped Gothic Alchemist High Collar + Draped Shoulder Mantle/Scarf (frames jaw & seals shoulders!)
    add_lofted_tube(bm_coat, [
        (1.44, 0.135, 0.120, 0, 0.014),
        (1.53, 0.148, 0.128, 0, 0.018),
        (1.61, 0.156, 0.132, 0, 0.022),
    ], segs=22, close_ends=False)
    # Draped asymmetric hunter shoulder mantle wrapping upper chest & cloak clasp
    add_lofted_tube(bm_coat, [
        (1.30, 0.255, 0.168, 0, 0.012),
        (1.40, 0.242, 0.155, 0, 0.010),
        (1.48, 0.168, 0.128, 0, 0.010),
    ], segs=24, close_ends=False)
    # Sculpted dark forged-steel half-breastplate over coat + subtle brass filigree trim
    add_lofted_tube(bm_stl, [
        (1.14, 0.175, 0.128, 0, -0.010),
        (1.28, 0.202, 0.142, 0, -0.012),
        (1.40, 0.214, 0.144, 0, -0.008),
    ], segs=20)
    add_bevel_box(bm_brs, (0.026, 0.030, 0.24), center=(0.0, -0.150, 1.28), bevel_w=0.005, segs=1)
    add_torus(bm_brs, 0.145, 0.014, 24, 6, center=(0, -0.005, 1.44))

    # Double-Buckled Leather Sword Belt, Hip Alchemy Pouches & Subtle Belt Force Vials
    add_torus(bm_lth, 0.168, 0.026, 28, 8, center=(0, 0, 0.99), squash_z=1.5)
    add_torus(bm_lth, 0.174, 0.022, 28, 8, center=(0, 0, 0.94), rot=(0.08, 0.10, 0), squash_z=1.3)
    add_bevel_box(bm_brs, (0.075, 0.034, 0.062), center=(0, -0.170, 0.99), bevel_w=0.007, segs=2)
    for sx in (-1.0, 1.0):
        add_bevel_box(bm_lth, (0.055, 0.082, 0.105), center=(sx * 0.185, -0.02, 0.95), bevel_w=0.010, segs=2)
        add_bevel_box(bm_brs, (0.060, 0.032, 0.018), center=(sx * 0.188, -0.02, 0.98), bevel_w=0.004, segs=1)
    # Slim leather baldric + 3 subtle brass-capped crystal force vials on chest strap
    add_bevel_box(bm_lth, (0.040, 0.305, 0.46), center=(0.01, 0.0, 1.24), rot=(0, 0.46, 0), bevel_w=0.006, segs=1)
    for vi in range(3):
        vt = (vi - 1.0) * 0.062
        vc = Vector((-0.03 + vt * 0.78, -0.156, 1.20 + vt * 0.65))
        add_lofted_tube(bm_rn, [(0, 0.009, 0.009, 0, 0), (0.044, 0.009, 0.009, 0, 0)], segs=10,
                        center=vc, rot=(0.16, 0.36, 0))
        add_sphere(bm_brs, 0.012, center=vc, subdiv=2)
    # Back leather scabbard slung diagonally across back
    add_bevel_box(bm_lth, (0.058, 0.036, 0.98), center=(0.04, 0.172, 1.12), rot=(0.07, -0.32, 0), bevel_w=0.008, segs=2)
    add_bevel_box(bm_brs, (0.068, 0.044, 0.058), center=(0.16, 0.188, 1.48), rot=(0.07, -0.32, 0), bevel_w=0.006, segs=1)

    finalize_skinned_mesh("LanceCoatBodice", bm_coat, m_cloak, arm_obj, trunk_w)
    finalize_skinned_mesh("LanceHalfCuirass", bm_stl, m_steel, arm_obj, trunk_w)
    finalize_skinned_mesh("LanceLeatherGear", bm_lth, m_leather, arm_obj, trunk_w)
    finalize_skinned_mesh("LanceBrassBuckles", bm_brs, m_brass, arm_obj, trunk_w)
    finalize_skinned_mesh("LanceBandolierVials", bm_rn, m_rune, arm_obj, trunk_w)

    # --- 3-Panel Split Coattails (Rigged to CoatTail_L/R/B) ---
    bm_tails = bmesh.new()
    bm_ttrim = bmesh.new()
    add_split_coattails(bm_tails, bm_ttrim, J["hips"].z, scale=1.0)
    tail_w = make_coattail_weight_fn(J["hips"].z)
    finalize_skinned_mesh("LanceCoatTails", bm_tails, m_cloak, arm_obj, tail_w)
    finalize_skinned_mesh("LanceCoatTailTrim", bm_ttrim, m_brass, arm_obj, tail_w)

    # --- Asymmetric Layered Gothic Pauldrons on BOTH Shoulders (ZERO disconnected sleeve cap!) ---
    bm_pld_l, bm_pbrs_l = bmesh.new(), bmesh.new()
    add_gothic_pauldron(bm_pld_l, bm_pbrs_l, J["shld_L"], +1.0, scale=1.0, heavy=False)
    attach_rigid_mesh_to_bone("LanceLeftPauldron", bm_pld_l, m_steel, arm_obj, "UpperArm.L")
    attach_rigid_mesh_to_bone("LanceLeftPauldronTrim", bm_pbrs_l, m_brass, arm_obj, "UpperArm.L")

    bm_pld_r, bm_pbrs_r = bmesh.new(), bmesh.new()
    add_gothic_pauldron(bm_pld_r, bm_pbrs_r, J["shld_R"], -1.0, scale=0.84, heavy=False)
    attach_rigid_mesh_to_bone("LanceRightShoulderGuard", bm_pld_r, m_leather, arm_obj, "UpperArm.R")
    attach_rigid_mesh_to_bone("LanceRightShoulderTrim", bm_pbrs_r, m_brass, arm_obj, "UpperArm.R")

    # --- Sculpted Anatomical Head & 28 Sweeping Curved Hair Locks (Bound to Neck/Head!) ---
    bm_skin = bmesh.new()
    bm_hair = bmesh.new()
    bm_eye = bmesh.new()
    add_sculpted_head_and_hair(bm_skin, bm_hair, bm_eye, J["neck"], J["head"], scale=1.0, hair_style="hero_swept")
    head_w = make_chain_weight_fn([("Chest", 1.44, 1.50), ("Neck", 1.50, 1.58), ("Head", 1.58, 1.92)], 0.03)
    finalize_skinned_mesh("LanceHead", bm_skin, m_skin, arm_obj, head_w)
    attach_rigid_mesh_to_bone("LanceHair", bm_hair, m_hair, arm_obj, "Head")
    attach_rigid_mesh_to_bone("LanceEyes", bm_eye, m_eye, arm_obj, "Head")

    # --- 4-Bone Flowing Pleated Dark-Fantasy Cloak (Cape_01 -> Cape_04) ---
    bm_cape = bmesh.new()
    cape_pts = [J["cape_0"], J["cape_1"], J["cape_2"], J["cape_3"], J["cape_4"]]
    add_skinned_cape_mesh(bm_cape, cape_pts, width_top=0.40, width_bot=0.86, rows=16, cols=14, wave_amp=0.034, split=True)
    finalize_skinned_mesh("LanceCapeMesh", bm_cape, m_cloak, arm_obj, build_cape_weight_fn(J))

    # --- Continuous Smooth-Skinned Sculpted Arms (Left & Right) ---
    for side in ("L", "R"):
        bm_slv, bm_gnt, bm_trm = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_arm_mesh(bm_slv, bm_gnt, bm_trm, J["shld_" + side], J["elbow_" + side],
                              J["wrist_" + side], J["hand_end_" + side], scale=1.0, armored_elbow=True)
        aw = build_arm_weight_fn(side, J)
        finalize_skinned_mesh(f"LanceArm_{side}_Sleeve", bm_slv, m_cloak, arm_obj, aw)
        finalize_skinned_mesh(f"LanceArm_{side}_Gauntlet", bm_gnt, m_steel if side == "R" else m_leather, arm_obj, aw)
        finalize_skinned_mesh(f"LanceArm_{side}_ElbowGuard", bm_trm, m_steel, arm_obj, aw)

    # --- Sculpted Runic Longsword bound to Weapon.R + BladeBase/BladeTip trail sockets! ---
    bm_bl, bm_gd, bm_gp, bm_srn = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()
    wpos = J["weapon_R"]
    add_sculpted_sword_mesh(bm_bl, bm_gd, bm_gp, bm_srn, wpos, length=1.24, width=0.062)
    attach_rigid_mesh_to_bone("SwordBlade", bm_bl, m_blade, arm_obj, "Weapon.R", smooth=False, uv_scale=2.2)
    attach_rigid_mesh_to_bone("SwordCrossguard", bm_gd, m_brass, arm_obj, "Weapon.R", uv_scale=2.5)
    attach_rigid_mesh_to_bone("SwordGrip", bm_gp, m_strap, arm_obj, "Weapon.R", uv_scale=3.0)
    attach_rigid_mesh_to_bone("SwordForceRune", bm_srn, m_rune, arm_obj, "Weapon.R", uv_scale=2.5)
    add_bone_socket_world("BladeBase", arm_obj, "Weapon.R", wpos + Vector((0, -0.14, 0)))
    add_bone_socket_world("BladeTip",  arm_obj, "Weapon.R", wpos + Vector((0, -1.42, 0)))

    # --- Continuous Smooth-Skinned Sculpted Legs (Left & Right) ---
    for side in ("L", "R"):
        bm_p, bm_b, bm_a = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_leg_mesh(bm_p, bm_b, bm_a, J["hip_" + side], J["knee_" + side],
                              J["ankle_" + side], J["toe_" + side], scale=1.0)
        lw = build_leg_weight_fn(side, J)
        finalize_skinned_mesh(f"LanceLeg_{side}_Trouser", bm_p, m_pants, arm_obj, lw)
        finalize_skinned_mesh(f"LanceLeg_{side}_Boot", bm_b, m_leather, arm_obj, lw)
        finalize_skinned_mesh(f"LanceLeg_{side}_Greave", bm_a, m_steel, arm_obj, lw)

    attach_compat_sockets(arm_obj, J, has_legs=True, has_cape=True)
    bake_lance_animations(arm_obj)
    export_rigged_glb(os.path.join(OUT_DIR, "lance.glb"))


# ---------------------------------------------------------------------------
# 2. CASSIUS (Act 0 Boss - 26-Bone Heavy Strong-Force Paladin + Shatterable ArmorShell/AlloyCore)
# ---------------------------------------------------------------------------
def build_cassius():
    print("Building skinned animated cassius.glb ...")
    clear_scene()
    arm_obj, J = create_humanoid_armature("CassiusRig", scale=1.14, shoulder_w=0.255, hip_w=0.135,
                                          has_legs=True, has_cape=True, has_coattails=True)

    m_plate = make_mat("Cassius_SilverPlate", (0.74, 0.77, 0.82), 0.94, 0.21)
    m_gold = make_mat("Cassius_BrassGold", (0.88, 0.70, 0.32), 0.95, 0.19)
    m_alloy = make_mat("Cassius_HiddenAlloy", (0.34, 0.37, 0.44), 0.92, 0.26)
    m_circuit = make_mat("Cassius_AlloyCircuit", (1.0, 0.72, 0.28), 0.3, 0.15, emission=(1.0, 0.68, 0.24), emission_strength=3.2)
    m_rune = make_mat("Cassius_StrongRune", (1.0, 0.32, 0.20), 0.2, 0.15, emission=(1.0, 0.30, 0.18), emission_strength=3.4)
    m_tabard = make_mat("Cassius_CrimsonTabard", (0.44, 0.09, 0.11), 0.0, 0.82)
    m_cloak = make_mat("Cassius_Cloak", (0.28, 0.07, 0.09), 0.0, 0.85)
    m_leather = make_mat("Cassius_Leather", (0.18, 0.13, 0.11), 0.06, 0.54)
    m_skin = make_mat("Cassius_Skin", (0.75, 0.61, 0.52), 0.0, 0.50)
    m_hair = make_mat("Cassius_Hair", (0.74, 0.63, 0.42), 0.08, 0.38)
    m_eye = make_mat("Cassius_Eye", (1.0, 0.56, 0.30), 0.1, 0.15, emission=(1.0, 0.50, 0.24), emission_strength=1.5)

    s = 1.14
    trunk_w = build_common_trunk_weight_fn(J)

    # Under-tunic & chainmail torso base
    bm_base = bmesh.new()
    add_lofted_tube(bm_base, [
        (0.98 * s, 0.18 * s, 0.14 * s, 0, 0),
        (1.22 * s, 0.21 * s, 0.15 * s, 0, 0),
        (1.44 * s, 0.24 * s, 0.16 * s, 0, 0),
    ], segs=20)
    finalize_skinned_mesh("CassiusUnderTunic", bm_base, m_leather, arm_obj, trunk_w)

    # Inner AlloyCore (Single multi-material skinned mesh revealed when ArmorShell shatters!)
    bm_ac, bm_cr = bmesh.new(), bmesh.new()
    add_lofted_tube(bm_ac, [
        (1.00 * s, 0.185 * s, 0.142 * s, 0, 0),
        (1.26 * s, 0.220 * s, 0.158 * s, 0, 0),
        (1.46 * s, 0.245 * s, 0.162 * s, 0, 0),
    ], segs=20)
    for cz in (1.14 * s, 1.28 * s, 1.40 * s):
        add_torus(bm_cr, 0.215 * s, 0.016 * s, 28, 8, center=(0, 0, cz))
    add_bevel_box(bm_cr, (0.08 * s, 0.055 * s, 0.36 * s), center=(0, -0.165 * s, 1.28 * s), bevel_w=0.01, segs=2)
    make_multi_mat_skinned_mesh("AlloyCore", [(bm_ac, m_alloy), (bm_cr, m_circuit)], arm_obj, trunk_w)

    # Outer Shatterable ArmorShell (Fluted gothic cuirass + gold filigree + crimson runes + giant pauldrons!)
    bm_pl, bm_gd, bm_rn = bmesh.new(), bmesh.new(), bmesh.new()
    add_lofted_tube(bm_pl, [
        (1.00 * s, 0.22 * s, 0.175 * s, 0, -0.01 * s),
        (1.26 * s, 0.265 * s, 0.205 * s, 0, -0.015 * s),
        (1.47 * s, 0.285 * s, 0.195 * s, 0, 0.0),
    ], segs=22)
    # Gorget collar & crested gold chest cross
    add_torus(bm_gd, 0.155 * s, 0.028 * s, 24, 8, center=(0, 0, 1.48 * s))
    add_bevel_box(bm_gd, (0.055 * s, 0.045 * s, 0.36 * s), center=(0, -0.205 * s, 1.28 * s), bevel_w=0.008, segs=2)
    add_bevel_box(bm_gd, (0.28 * s, 0.045 * s, 0.055 * s), center=(0, -0.205 * s, 1.35 * s), bevel_w=0.008, segs=2)
    add_sphere(bm_rn, 0.048 * s, scale=(1.0, 0.55, 1.25), center=(0, -0.225 * s, 1.35 * s), subdiv=2)
    for sx in (-1.0, 1.0):
        sh_p = J["shld_L"] if sx > 0 else J["shld_R"]
        add_gothic_pauldron(bm_pl, bm_gd, sh_p, sx, scale=s * 0.98, heavy=True)
        add_bevel_box(bm_rn, (0.028 * s, 0.18 * s, 0.026 * s), center=sh_p + Vector((sx * 0.03 * s, 0, 0.115 * s)), rot=(0, sx * 0.28, 0), bevel_w=0.004, segs=1)
    make_multi_mat_skinned_mesh("ArmorShell", [(bm_pl, m_plate), (bm_gd, m_gold), (bm_rn, m_rune)], arm_obj, trunk_w)

    # Crimson Paladin Split Tabards & 4-Bone Flowing Cloak
    bm_tb, bm_tbg = bmesh.new(), bmesh.new()
    add_split_coattails(bm_tb, bm_tbg, J["hips"].z, scale=s)
    tail_w = make_coattail_weight_fn(J["hips"].z)
    finalize_skinned_mesh("CassiusTabard", bm_tb, m_tabard, arm_obj, tail_w)
    finalize_skinned_mesh("CassiusTabardTrim", bm_tbg, m_gold, arm_obj, tail_w)

    bm_cp = bmesh.new()
    add_skinned_cape_mesh(bm_cp, [J["cape_0"], J["cape_1"], J["cape_2"], J["cape_3"], J["cape_4"]],
                          width_top=0.48 * s, width_bot=0.96 * s, rows=16, cols=14, wave_amp=0.038 * s, split=False)
    finalize_skinned_mesh("CassiusCape", bm_cp, m_cloak, arm_obj, build_cape_weight_fn(J))

    # Sculpted Fluted Gothic Knight Greathelm + Gold Crest + Flowing Crimson Plume (Crucible Knight tier!)
    bm_hlm, bm_hgd, bm_plm, bm_ey = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()
    add_gothic_knight_helm(bm_hlm, bm_hgd, bm_plm, bm_ey, J["head"], scale=s)
    attach_rigid_mesh_to_bone("CassiusHelm", bm_hlm, m_plate, arm_obj, "Head")
    attach_rigid_mesh_to_bone("CassiusHelmGold", bm_hgd, m_gold, arm_obj, "Head")
    attach_rigid_mesh_to_bone("CassiusHelmPlume", bm_plm, m_tabard, arm_obj, "Head")
    attach_rigid_mesh_to_bone("CassiusEyes", bm_ey, m_eye, arm_obj, "Head")

    # Sculpted Heavy Armored Arms & Legs
    for side in ("L", "R"):
        bm_sl, bm_gn, bm_tr = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_arm_mesh(bm_sl, bm_gn, bm_tr, J["shld_" + side], J["elbow_" + side],
                              J["wrist_" + side], J["hand_end_" + side], scale=s * 1.06, armored_elbow=True)
        aw = build_arm_weight_fn(side, J)
        finalize_skinned_mesh(f"CassiusArm_{side}_Plate", bm_sl, m_plate, arm_obj, aw)
        finalize_skinned_mesh(f"CassiusArm_{side}_Gauntlet", bm_gn, m_plate, arm_obj, aw)
        finalize_skinned_mesh(f"CassiusArm_{side}_Trim", bm_tr, m_gold, arm_obj, aw)

        bm_p, bm_b, bm_a = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_leg_mesh(bm_p, bm_b, bm_a, J["hip_" + side], J["knee_" + side],
                              J["ankle_" + side], J["toe_" + side], scale=s * 1.04)
        lw = build_leg_weight_fn(side, J)
        finalize_skinned_mesh(f"CassiusLeg_{side}_Cuisses", bm_p, m_leather, arm_obj, lw)
        finalize_skinned_mesh(f"CassiusLeg_{side}_Sabaton", bm_b, m_plate, arm_obj, lw)
        finalize_skinned_mesh(f"CassiusLeg_{side}_Greave", bm_a, m_gold, arm_obj, lw)

    # Giant Paladin Greatsword on Weapon.R
    bm_bl, bm_ggd, bm_gp, bm_srn = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()
    add_sculpted_sword_mesh(bm_bl, bm_ggd, bm_gp, bm_srn, J["weapon_R"], length=1.48 * s, width=0.092 * s)
    attach_rigid_mesh_to_bone("CassiusBlade", bm_bl, m_plate, arm_obj, "Weapon.R", smooth=False)
    attach_rigid_mesh_to_bone("CassiusGuard", bm_ggd, m_gold, arm_obj, "Weapon.R")
    attach_rigid_mesh_to_bone("CassiusGrip", bm_gp, m_leather, arm_obj, "Weapon.R")
    attach_rigid_mesh_to_bone("CassiusSwordRune", bm_srn, m_rune, arm_obj, "Weapon.R")

    # Gothic Sanctum Kite/Tower Shield oriented forward-left on Forearm.L
    bm_sh, bm_shg, bm_shr = bmesh.new(), bmesh.new(), bmesh.new()
    sh_c = J["wrist_L"] + Vector((0.06 * s, -0.09 * s, 0.10 * s))
    sh_rot = (0.05, 0.0, 0.34)
    add_bevel_box(bm_sh, (0.56 * s, 0.062 * s, 1.04 * s), center=sh_c, rot=sh_rot, bevel_w=0.020 * s, segs=2)
    add_bevel_box(bm_shg, (0.60 * s, 0.076 * s, 0.06 * s), center=sh_c + Vector((0, 0, 0.45 * s)), rot=sh_rot, bevel_w=0.01, segs=1)
    add_bevel_box(bm_shg, (0.06 * s, 0.078 * s, 0.94 * s), center=sh_c, rot=sh_rot, bevel_w=0.01, segs=1)
    add_sphere(bm_shr, 0.082 * s, scale=(1.0, 0.5, 1.35), center=sh_c + Vector((0.01 * s, -0.04 * s, 0.08 * s)), subdiv=2)
    attach_rigid_mesh_to_bone("CassiusShieldBody", bm_sh, m_plate, arm_obj, "Forearm.L")
    attach_rigid_mesh_to_bone("CassiusShieldGold", bm_shg, m_gold, arm_obj, "Forearm.L")
    attach_rigid_mesh_to_bone("CassiusShieldRune", bm_shr, m_rune, arm_obj, "Forearm.L")

    attach_compat_sockets(arm_obj, J, has_legs=True, has_cape=True)
    bake_paladin_animations(arm_obj)
    export_rigged_glb(os.path.join(OUT_DIR, "cassius.glb"))


# ---------------------------------------------------------------------------
# 3. PATROL SCOUT (Act 1 Agile Inquisition Hunter - 24-Bone Skinned)
# ---------------------------------------------------------------------------
def build_patrol_scout():
    print("Building skinned animated patrol_scout.glb ...")
    clear_scene()
    arm_obj, J = create_humanoid_armature("ScoutRig", scale=0.96, shoulder_w=0.20, hip_w=0.11,
                                          has_legs=True, has_cape=True, has_coattails=False)

    m_cloak = make_mat("Scout_Cloak", (0.14, 0.16, 0.21), 0.0, 0.84)
    m_leather = make_mat("Scout_Leather", (0.19, 0.14, 0.12), 0.08, 0.54)
    m_steel = make_mat("Scout_Steel", (0.58, 0.62, 0.68), 0.92, 0.28)
    m_brass = make_mat("Scout_Brass", (0.76, 0.60, 0.28), 0.92, 0.24)
    m_visor = make_mat("Scout_VisorGlow", (1.0, 0.36, 0.22), 0.2, 0.18, emission=(1.0, 0.34, 0.18), emission_strength=2.6)

    s = 0.96
    trunk_w = build_common_trunk_weight_fn(J)

    bm_bd, bm_st = bmesh.new(), bmesh.new()
    add_lofted_tube(bm_bd, [
        (0.88 * s, 0.155 * s, 0.118 * s, 0, 0),
        (1.06 * s, 0.152 * s, 0.114 * s, 0, 0),
        (1.28 * s, 0.188 * s, 0.130 * s, 0, 0),
        (1.45 * s, 0.202 * s, 0.132 * s, 0, 0),
    ], segs=20)
    add_torus(bm_st, 0.162 * s, 0.024 * s, 24, 8, center=(0, 0, 0.98 * s), squash_z=1.4)
    add_bevel_box(bm_st, (0.24 * s, 0.16 * s, 0.22 * s), center=(0, -0.02 * s, 1.32 * s), bevel_w=0.018 * s, segs=2)
    finalize_skinned_mesh("ScoutBrigandine", bm_bd, m_leather, arm_obj, trunk_w)
    finalize_skinned_mesh("ScoutChestPlate", bm_st, m_steel, arm_obj, trunk_w)

    # Hooded Inquisitor Helm + Glowing Visor Slit
    bm_hd, bm_mk, bm_vs = bmesh.new(), bmesh.new(), bmesh.new()
    hc = J["head"] + Vector((0, 0, 0.125 * s))
    add_sphere(bm_hd, 0.138 * s, scale=(0.98, 1.15, 1.12), center=hc + Vector((0, 0.015 * s, 0.01 * s)), subdiv=3)
    add_sphere(bm_mk, 0.105 * s, scale=(0.88, 0.95, 1.05), center=hc + Vector((0, -0.02 * s, -0.01 * s)), subdiv=3)
    add_bevel_box(bm_vs, (0.115 * s, 0.03 * s, 0.018 * s), center=hc + Vector((0, -0.105 * s, 0.01 * s)), bevel_w=0.004, segs=1)
    attach_rigid_mesh_to_bone("ScoutHood", bm_hd, m_cloak, arm_obj, "Head")
    attach_rigid_mesh_to_bone("ScoutFaceMask", bm_mk, m_steel, arm_obj, "Head")
    attach_rigid_mesh_to_bone("ScoutVisor", bm_vs, m_visor, arm_obj, "Head")

    # 4-Bone Tattered Scout Mantle
    bm_cp = bmesh.new()
    add_skinned_cape_mesh(bm_cp, [J["cape_0"], J["cape_1"], J["cape_2"], J["cape_3"], J["cape_4"]],
                          width_top=0.38 * s, width_bot=0.72 * s, rows=12, cols=10, wave_amp=0.03 * s, split=True)
    finalize_skinned_mesh("ScoutMantle", bm_cp, m_cloak, arm_obj, build_cape_weight_fn(J))

    for side in ("L", "R"):
        bm_sl, bm_gn, bm_tr = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_arm_mesh(bm_sl, bm_gn, bm_tr, J["shld_" + side], J["elbow_" + side],
                              J["wrist_" + side], J["hand_end_" + side], scale=s, armored_elbow=True)
        aw = build_arm_weight_fn(side, J)
        finalize_skinned_mesh(f"ScoutArm_{side}_Sleeve", bm_sl, m_cloak, arm_obj, aw)
        finalize_skinned_mesh(f"ScoutArm_{side}_Bracer", bm_gn, m_leather, arm_obj, aw)
        finalize_skinned_mesh(f"ScoutArm_{side}_Elbow", bm_tr, m_steel, arm_obj, aw)

        bm_p, bm_b, bm_a = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_leg_mesh(bm_p, bm_b, bm_a, J["hip_" + side], J["knee_" + side],
                              J["ankle_" + side], J["toe_" + side], scale=s)
        lw = build_leg_weight_fn(side, J)
        finalize_skinned_mesh(f"ScoutLeg_{side}_Pants", bm_p, m_cloak, arm_obj, lw)
        finalize_skinned_mesh(f"ScoutLeg_{side}_Boot", bm_b, m_leather, arm_obj, lw)
        finalize_skinned_mesh(f"ScoutLeg_{side}_Knee", bm_a, m_steel, arm_obj, lw)

    # Inquisition Curved Sabre / Poleblade on Weapon.R
    bm_bl, bm_gd, bm_gp, bm_rn = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()
    add_sculpted_sword_mesh(bm_bl, bm_gd, bm_gp, bm_rn, J["weapon_R"], length=1.28 * s, width=0.056 * s)
    attach_rigid_mesh_to_bone("ScoutBlade", bm_bl, m_steel, arm_obj, "Weapon.R", smooth=False)
    attach_rigid_mesh_to_bone("ScoutGuard", bm_gd, m_brass, arm_obj, "Weapon.R")
    attach_rigid_mesh_to_bone("ScoutGrip", bm_gp, m_leather, arm_obj, "Weapon.R")
    attach_rigid_mesh_to_bone("ScoutRune", bm_rn, m_visor, arm_obj, "Weapon.R")

    attach_compat_sockets(arm_obj, J, has_legs=True, has_cape=True)
    bake_scout_animations(arm_obj)
    export_rigged_glb(os.path.join(OUT_DIR, "patrol_scout.glb"))


# ---------------------------------------------------------------------------
# 4. VERA (Act 1 Boss - 24-Bone Levitating Astrolabe Sorceress)
# ---------------------------------------------------------------------------
def build_vera():
    print("Building skinned animated vera.glb ...")
    clear_scene()
    arm_obj, J = create_humanoid_armature("VeraRig", scale=1.02, shoulder_w=0.19, hip_w=0.11,
                                          has_legs=False, has_cape=True, has_coattails=True, floating_z=0.36)

    m_gown = make_mat("Vera_StarlightGown", (0.12, 0.10, 0.22), 0.04, 0.78)
    m_velvet = make_mat("Vera_VelvetCape", (0.20, 0.12, 0.34), 0.04, 0.80)
    m_gold = make_mat("Vera_AstrolabeGold", (0.88, 0.72, 0.34), 0.95, 0.18)
    m_grav = make_mat("Vera_GravityGlow", (0.64, 0.28, 1.0), 0.2, 0.14, emission=(0.60, 0.24, 1.0), emission_strength=3.2)
    m_skin = make_mat("Vera_Skin", (0.82, 0.72, 0.66), 0.0, 0.46)
    m_hair = make_mat("Vera_Hair", (0.68, 0.66, 0.78), 0.14, 0.34)
    m_eye = make_mat("Vera_Eye", (0.76, 0.48, 1.0), 0.1, 0.14, emission=(0.72, 0.44, 1.0), emission_strength=1.8)

    s = 1.02
    fz = 0.36
    # Flowing aristocratic starlight gown skinned from waist down to floating hem
    gown_w = make_chain_weight_fn([
        ("CoatTail_B", fz + 0.02, J["hips"].z - 0.15),
        ("Hips",       J["hips"].z - 0.15, J["spine"].z),
        ("Spine",      J["spine"].z,       J["chest"].z),
        ("Chest",      J["chest"].z,       J["neck"].z + 0.08),
    ], blend_half_width=0.10)

    bm_gn, bm_gd = bmesh.new(), bmesh.new()
    def _gown_pleat(a, z, dx, dy):
        v = max(0.0, min(1.0, (J["hips"].z - z) / 0.92))
        pleat = 1.0 + math.sin(a * 8.0) * 0.085 * v
        return dx * pleat, dy * pleat

    add_lofted_tube(bm_gn, [
        (fz + 0.05, 0.42 * s, 0.42 * s, 0, 0.04 * s),
        (fz + 0.42, 0.30 * s, 0.28 * s, 0, 0.02 * s),
        (fz + 0.78, 0.18 * s, 0.14 * s, 0, 0.0),
        (fz + 1.02, 0.14 * s, 0.11 * s, 0, 0.0),  # Slender corseted waist
        (fz + 1.24, 0.18 * s, 0.13 * s, 0, -0.01 * s),
        (fz + 1.42, 0.19 * s, 0.12 * s, 0, 0.0),
        (fz + 1.50, 0.09 * s, 0.08 * s, 0, 0.0),
    ], segs=28, shape_fn=_gown_pleat)
    # High gilded observatory collar + filigree bodice rings
    add_torus(bm_gd, 0.15 * s, 0.016 * s, 28, 8, center=(0, 0, fz + 1.02))
    add_torus(bm_gd, 0.175 * s, 0.022 * s, 28, 8, center=(0, 0.02 * s, fz + 1.48), rot=(0.24, 0, 0))
    finalize_skinned_mesh("VeraGown", bm_gn, m_gown, arm_obj, gown_w)
    finalize_skinned_mesh("VeraGownGold", bm_gd, m_gold, arm_obj, gown_w)

    # Sculpted Head + Long Flowing Silver-Violet Hair + Diadem
    bm_sk, bm_hr, bm_ey = bmesh.new(), bmesh.new(), bmesh.new()
    add_sculpted_head_and_hair(bm_sk, bm_hr, bm_ey, J["neck"], J["head"], scale=0.95, hair_style="sorceress_long")
    head_w = make_chain_weight_fn([("Chest", fz + 1.44, fz + 1.50), ("Neck", fz + 1.50, fz + 1.58), ("Head", fz + 1.58, fz + 1.95)], 0.03)
    finalize_skinned_mesh("VeraHead", bm_sk, m_skin, arm_obj, head_w)
    attach_rigid_mesh_to_bone("VeraHair", bm_hr, m_hair, arm_obj, "Head")
    attach_rigid_mesh_to_bone("VeraEyes", bm_ey, m_eye, arm_obj, "Head")

    # 4-Bone Flowing Starlight Velvet Mantle
    bm_cp = bmesh.new()
    add_skinned_cape_mesh(bm_cp, [J["cape_0"], J["cape_1"], J["cape_2"], J["cape_3"], J["cape_4"]],
                          width_top=0.38, width_bot=0.98, rows=16, cols=14, wave_amp=0.042, split=True)
    finalize_skinned_mesh("VeraCape", bm_cp, m_velvet, arm_obj, build_cape_weight_fn(J))

    # Slender Sculpted Arms
    for side in ("L", "R"):
        bm_sl, bm_gn2, bm_tr = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_arm_mesh(bm_sl, bm_gn2, bm_tr, J["shld_" + side], J["elbow_" + side],
                              J["wrist_" + side], J["hand_end_" + side], scale=0.88, armored_elbow=False)
        aw = build_arm_weight_fn(side, J)
        finalize_skinned_mesh(f"VeraArm_{side}_Sleeve", bm_sl, m_gown, arm_obj, aw)
        finalize_skinned_mesh(f"VeraArm_{side}_Cuff", bm_gn2, m_gold, arm_obj, aw)

    # Ornate Astrolabe Staff on Weapon.R
    bm_stf, bm_orb = bmesh.new(), bmesh.new()
    wp = J["weapon_R"]
    add_lofted_tube(bm_stf, [(-0.45, 0.018, 0.018, 0, 0), (1.35, 0.022, 0.022, 0, 0)], segs=12,
                    center=wp, rot=(math.pi * 0.5, 0, 0))
    add_torus(bm_stf, 0.14, 0.014, 28, 8, center=wp + Vector((0, -1.42, 0)), rot=(0, 0, 0))
    add_torus(bm_stf, 0.10, 0.012, 24, 8, center=wp + Vector((0, -1.42, 0)), rot=(0.8, 0.6, 0))
    add_sphere(bm_orb, 0.058, center=wp + Vector((0, -1.42, 0)), subdiv=3)
    attach_rigid_mesh_to_bone("VeraStaff", bm_stf, m_gold, arm_obj, "Weapon.R")
    attach_rigid_mesh_to_bone("VeraStaffCore", bm_orb, m_grav, arm_obj, "Weapon.R")

    # Rotating Astrolabe Halo Pivot behind Chest + Toggleable GravityBarrierMesh
    halo_pivot = add_bone_socket_world("AstrolabeHaloPivot", arm_obj, "Chest", J["chest"] + Vector((0, 0.32, 0.14)))
    bm_hl = bmesh.new()
    add_torus(bm_hl, 0.64, 0.022, 40, 8, rot=(math.pi * 0.5, 0, 0))
    add_torus(bm_hl, 0.44, 0.016, 36, 8, rot=(math.pi * 0.35, 0.4, 0))
    bmesh.ops.recalc_face_normals(bm_hl, faces=bm_hl.faces)
    bmesh.ops.triangulate(bm_hl, faces=bm_hl.faces)
    hl_mesh = bpy.data.meshes.new("AstrolabeHalo_Mesh")
    bm_hl.to_mesh(hl_mesh)
    bm_hl.free()
    hl_obj = bpy.data.objects.new("AstrolabeHaloMesh", hl_mesh)
    bpy.context.collection.objects.link(hl_obj)
    hl_obj.data.materials.append(m_gold)
    hl_obj.parent = halo_pivot

    bm_bar = bmesh.new()
    add_torus(bm_bar, 0.92, 0.032, 42, 10, center=J["chest"], rot=(0.35, 0.25, 0))
    add_torus(bm_bar, 0.86, 0.024, 42, 10, center=J["chest"], rot=(-0.45, -0.30, 0.5))
    attach_rigid_mesh_to_bone("GravityBarrierMesh", bm_bar, m_grav, arm_obj, "Chest")

    attach_compat_sockets(arm_obj, J, has_legs=False, has_cape=True)
    bake_floating_caster_animations(arm_obj)
    export_rigged_glb(os.path.join(OUT_DIR, "vera.glb"))


# ---------------------------------------------------------------------------
# 5. ARCHIVIST BOSS (Act 3 Final Boss - 24-Bone Sovereign + Shatterable MaskShell)
# ---------------------------------------------------------------------------
def build_archivist():
    print("Building skinned animated archivist_boss.glb ...")
    clear_scene()
    arm_obj, J = create_humanoid_armature("ArchivistRig", scale=1.12, shoulder_w=0.23, hip_w=0.125,
                                          has_legs=False, has_cape=True, has_coattails=True, floating_z=0.38)

    m_robe = make_mat("Archivist_ObsidianRobe", (0.08, 0.09, 0.14), 0.08, 0.72)
    m_gold = make_mat("Archivist_GildedTrim", (0.88, 0.72, 0.34), 0.95, 0.18)
    m_silver = make_mat("Archivist_SilverMask", (0.84, 0.88, 0.94), 0.96, 0.16)
    m_core = make_mat("Archivist_UnificationGlow", (0.64, 0.88, 1.0), 0.2, 0.12, emission=(0.56, 0.86, 1.0), emission_strength=3.4)
    m_skin = make_mat("Archivist_Skin", (0.72, 0.62, 0.56), 0.0, 0.52)
    m_hair = make_mat("Archivist_Hair", (0.76, 0.78, 0.84), 0.10, 0.40)
    m_eye = make_mat("Archivist_Eye", (0.58, 0.92, 1.0), 0.1, 0.14, emission=(0.52, 0.90, 1.0), emission_strength=1.8)

    s = 1.12
    fz = 0.38
    robe_w = make_chain_weight_fn([
        ("CoatTail_B", fz + 0.02, J["hips"].z - 0.15),
        ("Hips",       J["hips"].z - 0.15, J["spine"].z),
        ("Spine",      J["spine"].z,       J["chest"].z),
        ("Chest",      J["chest"].z,       J["neck"].z + 0.08),
    ], blend_half_width=0.10)

    bm_rb, bm_gd = bmesh.new(), bmesh.new()
    def _arch_pleat(a, z, dx, dy):
        v = max(0.0, min(1.0, (J["hips"].z - z) / 0.95))
        pleat = 1.0 + math.sin(a * 10.0) * 0.095 * v
        return dx * pleat, dy * pleat
    add_lofted_tube(bm_rb, [
        (fz + 0.04, 0.48 * s, 0.48 * s, 0, 0.04 * s),
        (fz + 0.46, 0.34 * s, 0.30 * s, 0, 0.02 * s),
        (fz + 0.92, 0.20 * s, 0.15 * s, 0, 0.0),
        (fz + 1.24, 0.22 * s, 0.16 * s, 0, 0.0),
        (fz + 1.46, 0.26 * s, 0.17 * s, 0, 0.0),
        (fz + 1.56, 0.12 * s, 0.11 * s, 0, 0.0),
    ], segs=28, shape_fn=_arch_pleat)
    # Ornate gilded pectoral collar, waist sash & dual hanging ritual stoles
    add_torus(bm_gd, 0.21 * s, 0.024 * s, 28, 8, center=(0, 0, fz + 0.96 * s))
    add_torus(bm_gd, 0.20 * s, 0.026 * s, 28, 8, center=(0, 0.01 * s, fz + 1.48 * s))
    for sx in (-1.0, 1.0):
        add_bevel_box(bm_gd, (0.055 * s, 0.026 * s, 1.18 * s), center=(sx * 0.09 * s, -0.22 * s, fz + 0.80 * s), bevel_w=0.006, segs=1)
        sh_p = J["shld_L"] if sx > 0 else J["shld_R"]
        add_gothic_pauldron(bm_gd, None, sh_p, sx, scale=s * 0.92, heavy=False)
    finalize_skinned_mesh("ArchivistRobe", bm_rb, m_robe, arm_obj, robe_w)
    finalize_skinned_mesh("ArchivistTrim", bm_gd, m_gold, arm_obj, robe_w)

    # Sculpted Weathered Face Underneath + Toggleable Sculpted Silver MaskShell
    bm_sk, bm_hr, bm_ey = bmesh.new(), bmesh.new(), bmesh.new()
    add_sculpted_head_and_hair(bm_sk, bm_hr, bm_ey, J["neck"], J["head"], scale=s * 0.96, hair_style="paladin_short")
    head_w = make_chain_weight_fn([("Chest", fz + 1.44 * s, fz + 1.50 * s), ("Neck", fz + 1.50 * s, fz + 1.58 * s), ("Head", fz + 1.58 * s, fz + 1.98 * s)], 0.03)
    finalize_skinned_mesh("ArchivistHead", bm_sk, m_skin, arm_obj, head_w)
    attach_rigid_mesh_to_bone("ArchivistHair", bm_hr, m_hair, arm_obj, "Head")
    attach_rigid_mesh_to_bone("ArchivistEyes", bm_ey, m_eye, arm_obj, "Head")

    bm_mk, bm_mkg = bmesh.new(), bmesh.new()
    hc = J["head"] + Vector((0, -0.025 * s, 0.125 * s))
    add_sphere(bm_mk, 0.118 * s, scale=(0.94, 0.72, 1.18), center=hc + Vector((0, -0.042 * s, 0)), subdiv=3)
    add_bevel_box(bm_mkg, (0.022 * s, 0.035 * s, 0.24 * s), center=hc + Vector((0, -0.112 * s, 0.02 * s)), bevel_w=0.004, segs=1)
    add_torus(bm_mkg, 0.128 * s, 0.014 * s, 28, 8, center=J["head"] + Vector((0, 0, 0.21 * s)))
    make_multi_mat_skinned_mesh("MaskShell", [(bm_mk, m_silver), (bm_mkg, m_gold)], arm_obj, lambda _co: {"Head": 1.0})

    # 4-Bone Flowing Sovereign Cloak + Sculpted Sleeved Arms
    bm_cp = bmesh.new()
    add_skinned_cape_mesh(bm_cp, [J["cape_0"], J["cape_1"], J["cape_2"], J["cape_3"], J["cape_4"]],
                          width_top=0.46 * s, width_bot=1.08 * s, rows=16, cols=14, wave_amp=0.042 * s, split=True)
    finalize_skinned_mesh("ArchivistCape", bm_cp, m_robe, arm_obj, build_cape_weight_fn(J))

    for side in ("L", "R"):
        bm_sl, bm_gn, bm_tr = bmesh.new(), bmesh.new(), bmesh.new()
        add_sculpted_arm_mesh(bm_sl, bm_gn, bm_tr, J["shld_" + side], J["elbow_" + side],
                              J["wrist_" + side], J["hand_end_" + side], scale=s, armored_elbow=True)
        aw = build_arm_weight_fn(side, J)
        finalize_skinned_mesh(f"ArchivistArm_{side}_Sleeve", bm_sl, m_robe, arm_obj, aw)
        finalize_skinned_mesh(f"ArchivistArm_{side}_Gauntlet", bm_gn, m_silver, arm_obj, aw)
        finalize_skinned_mesh(f"ArchivistArm_{side}_Trim", bm_tr, m_gold, arm_obj, aw)

    # Sovereign Four-Force Scepter on Weapon.R
    bm_bl, bm_gg, bm_gp, bm_sr = bmesh.new(), bmesh.new(), bmesh.new(), bmesh.new()
    add_sculpted_sword_mesh(bm_bl, bm_gg, bm_gp, bm_sr, J["weapon_R"], length=1.42 * s, width=0.072 * s)
    attach_rigid_mesh_to_bone("ArchivistBlade", bm_bl, m_silver, arm_obj, "Weapon.R", smooth=False)
    attach_rigid_mesh_to_bone("ArchivistGuard", bm_gg, m_gold, arm_obj, "Weapon.R")
    attach_rigid_mesh_to_bone("ArchivistGrip", bm_gp, m_robe, arm_obj, "Weapon.R")
    attach_rigid_mesh_to_bone("ArchivistRune", bm_sr, m_core, arm_obj, "Weapon.R")

    # Bone-attached Rotating Unification Halo, Chest Armillary, FourForceOrbs & BarrierShell
    def _add_rotating_prop(pivot_name, bone_name, world_pos, bm_prop, mat_prop):
        piv = add_bone_socket_world(pivot_name, arm_obj, bone_name, world_pos)
        bmesh.ops.recalc_face_normals(bm_prop, faces=bm_prop.faces)
        bmesh.ops.triangulate(bm_prop, faces=bm_prop.faces)
        me = bpy.data.meshes.new(pivot_name + "_Mesh")
        bm_prop.to_mesh(me)
        bm_prop.free()
        ob = bpy.data.objects.new(pivot_name + "_Geo", me)
        bpy.context.collection.objects.link(ob)
        ob.data.materials.append(mat_prop)
        ob.parent = piv
        return piv

    bm_ch = bmesh.new()
    add_torus(bm_ch, 0.14 * s, 0.014 * s, 28, 8, rot=(math.pi * 0.5, 0, 0))
    _add_rotating_prop("ChestArmillaryPivot", "Chest", J["chest"] + Vector((0, -0.22 * s, 0.02 * s)), bm_ch, m_core)

    bm_uh = bmesh.new()
    add_torus(bm_uh, 0.88 * s, 0.024 * s, 44, 8, rot=(math.pi * 0.5, 0, 0))
    add_torus(bm_uh, 0.62 * s, 0.018 * s, 36, 8, rot=(math.pi * 0.35, 0.45, 0))
    _add_rotating_prop("UnificationHaloPivot", "Chest", J["chest"] + Vector((0, 0.34 * s, 0.18 * s)), bm_uh, m_gold)

    bm_orbs = bmesh.new()
    for oi in range(4):
        oa = oi * (math.tau / 4.0)
        add_sphere(bm_orbs, 0.095 * s, center=(math.cos(oa) * 0.92 * s, math.sin(oa) * 0.92 * s, 0), subdiv=3)
    _add_rotating_prop("FourForceOrbsPivot", "Chest", J["chest"] + Vector((0, 0, 0.10 * s)), bm_orbs, m_core)

    bm_bar = bmesh.new()
    add_torus(bm_bar, 1.05 * s, 0.032 * s, 44, 10, center=J["chest"], rot=(0.35, 0.2, 0))
    add_torus(bm_bar, 0.98 * s, 0.024 * s, 44, 10, center=J["chest"], rot=(-0.4, 0.3, 0.5))
    attach_rigid_mesh_to_bone("BarrierShell", bm_bar, m_core, arm_obj, "Chest")

    attach_compat_sockets(arm_obj, J, has_legs=False, has_cape=True)
    bake_floating_caster_animations(arm_obj)
    export_rigged_glb(os.path.join(OUT_DIR, "archivist_boss.glb"))


# ---------------------------------------------------------------------------
# 6. CALIBRATOR AUTOMATON (Act 2 Boss - Articulated Skeletal Ancient Golem)
# ---------------------------------------------------------------------------
def build_calibrator():
    print("Building skinned animated calibrator_automaton.glb ...")
    clear_scene()
    arm_obj, J = create_humanoid_armature("CalibratorRig", scale=1.22, shoulder_w=0.36, hip_w=0.16,
                                          has_legs=False, has_cape=False, has_coattails=False, floating_z=0.52)

    m_obs = make_mat("Cal_ObsidianHull", (0.10, 0.11, 0.15), 0.78, 0.28)
    m_gold = make_mat("Cal_AncientBronze", (0.82, 0.66, 0.32), 0.94, 0.22)
    m_core = make_mat("Cal_EnergyCore", (0.28, 0.86, 1.0), 0.2, 0.12, emission=(0.24, 0.84, 1.0), emission_strength=3.4)

    s = 1.22
    trunk_w = build_common_trunk_weight_fn(J)

    bm_hull, bm_brz, bm_cr = bmesh.new(), bmesh.new(), bmesh.new()
    add_lofted_tube(bm_hull, [
        (J["hips"].z - 0.15 * s, 0.14 * s, 0.14 * s, 0, 0),
        (J["spine"].z,           0.26 * s, 0.24 * s, 0, 0),
        (J["chest"].z + 0.12 * s, 0.34 * s, 0.28 * s, 0, 0),
        (J["neck"].z + 0.08 * s, 0.20 * s, 0.18 * s, 0, 0),
    ], segs=8)
    add_sphere(bm_cr, 0.18 * s, center=J["chest"] + Vector((0, -0.10 * s, 0)), subdiv=3)
    add_torus(bm_brz, 0.32 * s, 0.026 * s, 32, 8, center=J["chest"])
    finalize_skinned_mesh("CalibratorHull", bm_hull, m_obs, arm_obj, trunk_w)
    finalize_skinned_mesh("CalibratorBronze", bm_brz, m_gold, arm_obj, trunk_w)
    finalize_skinned_mesh("CalibratorCore", bm_cr, m_core, arm_obj, trunk_w)

    # Articulated Hydraulic Head Crest
    bm_hd, bm_ey = bmesh.new(), bmesh.new()
    add_bevel_box(bm_hd, (0.24 * s, 0.26 * s, 0.28 * s), center=J["head"] + Vector((0, 0, 0.12 * s)), bevel_w=0.025 * s, segs=2)
    add_bevel_box(bm_ey, (0.18 * s, 0.04 * s, 0.045 * s), center=J["head"] + Vector((0, -0.13 * s, 0.12 * s)), bevel_w=0.008, segs=1)
    attach_rigid_mesh_to_bone("CalibratorHead", bm_hd, m_obs, arm_obj, "Head")
    attach_rigid_mesh_to_bone("CalibratorEye", bm_ey, m_core, arm_obj, "Head")

    # Multi-Joint Hydraulic Golem Arms (UpperArm + Forearm + Articulated Claw Manipulators!)
    for side in ("L", "R"):
        bm_u, bm_f, bm_c = bmesh.new(), bmesh.new(), bmesh.new()
        sh, el, wr, he = J["shld_" + side], J["elbow_" + side], J["wrist_" + side], J["hand_end_" + side]
        add_bevel_box(bm_u, (0.14 * s, 0.14 * s, (sh - el).length * 0.92), center=sh.lerp(el, 0.5), bevel_w=0.02 * s, segs=2)
        add_sphere(bm_f, 0.095 * s, center=el, subdiv=2)
        add_bevel_box(bm_f, (0.13 * s, 0.14 * s, (el - wr).length * 0.92), center=el.lerp(wr, 0.5), bevel_w=0.02 * s, segs=2)
        for ci in (-1, 0, 1):
            add_bevel_box(bm_c, (0.032 * s, 0.06 * s, 0.16 * s),
                          center=he + Vector((ci * 0.055 * s, -0.02 * s, -0.04 * s)), rot=(0.24, 0, ci * 0.16), bevel_w=0.006, segs=1)
        attach_rigid_mesh_to_bone(f"CalArm_{side}_Upper", bm_u, m_obs, arm_obj, "UpperArm." + side)
        attach_rigid_mesh_to_bone(f"CalArm_{side}_Fore", bm_f, m_gold, arm_obj, "Forearm." + side)
        attach_rigid_mesh_to_bone(f"CalArm_{side}_Claw", bm_c, m_core, arm_obj, "Hand." + side)

    # Rotating GyroOuterPivot & ForceNodesPivot
    def _add_rot(piv_name, wpos, bm_p, mat_p):
        piv = add_bone_socket_world(piv_name, arm_obj, "Chest", wpos)
        bmesh.ops.recalc_face_normals(bm_p, faces=bm_p.faces)
        bmesh.ops.triangulate(bm_p, faces=bm_p.faces)
        me = bpy.data.meshes.new(piv_name + "_Mesh")
        bm_p.to_mesh(me)
        bm_p.free()
        ob = bpy.data.objects.new(piv_name + "_Geo", me)
        bpy.context.collection.objects.link(ob)
        ob.data.materials.append(mat_p)
        ob.parent = piv

    bm_gy = bmesh.new()
    add_torus(bm_gy, 0.88 * s, 0.032 * s, 40, 8, rot=(math.pi * 0.5, 0, 0))
    add_torus(bm_gy, 0.72 * s, 0.024 * s, 36, 8, rot=(0.4, 0.5, 0))
    _add_rot("GyroOuterPivot", J["chest"], bm_gy, m_gold)

    bm_fn = bmesh.new()
    for ni in range(4):
        na = ni * (math.tau / 4.0)
        add_sphere(bm_fn, 0.11 * s, center=(math.cos(na) * 0.96 * s, math.sin(na) * 0.96 * s, 0), subdiv=2)
    _add_rot("ForceNodesPivot", J["chest"], bm_fn, m_core)

    attach_compat_sockets(arm_obj, J, has_legs=False, has_cape=False)
    bake_floating_caster_animations(arm_obj)
    export_rigged_glb(os.path.join(OUT_DIR, "calibrator_automaton.glb"))


def main():
    build_lance()
    build_cassius()
    build_patrol_scout()
    build_vera()
    build_archivist()
    build_calibrator()
    print("=== ALL 6 SKINNED ANIMATED CHARACTER GLBs BUILT SUCCESSFULLY ===")


if __name__ == "__main__":
    main()
