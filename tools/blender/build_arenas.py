"""Rebuild all 5 3D combat arenas for TheForce in Blender 5.1.2 with modern 2026 dark-fantasy
architectural fidelity, beveled masonry, sculpted cliffs, environmental storytelling props,
UV projection, and semantic PBR materials.

Coordinate mapping (Blender Z-up -> glTF/Godot Y-up):
  Blender (X, Y, Z) -> Godot (X, Z, -Y)
  Playable floor lies strictly flat at Blender Z = 0.0 within combat radius so movement/jump stay clean.

Run via:
  blender --background --python tools/blender/build_arenas.py
"""
import os
import math
import random
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "assets", "models"))
os.makedirs(OUT_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Scene & Material Utilities
# ---------------------------------------------------------------------------
def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, color=(0.3, 0.3, 0.35, 1.0), metallic: float = 0.0, roughness: float = 0.65,
             emission=None, emission_strength: float = 0.0):
    mat = bpy.data.materials.get(name)
    if mat is not None:
        return mat
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
        bsdf.inputs["Metallic"].default_value = float(metallic)
        bsdf.inputs["Roughness"].default_value = float(roughness)
        if emission is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
            bsdf.inputs["Emission Strength"].default_value = float(emission_strength)
    return mat


def make_empty(name: str, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), parent=None):
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = rot
    if parent is not None:
        obj.parent = parent
    return obj


def _assign_box_uv(bm: bmesh.types.BMesh, scale: float = 0.35):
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


def finish_mesh(name: str, bm: bmesh.types.BMesh, mat, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0),
                parent=None, smooth: bool = False, uv_scale: float = 0.35):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _assign_box_uv(bm, scale=uv_scale)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    if smooth:
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = rot
    if mat is not None:
        obj.data.materials.append(mat)
    if parent is not None:
        obj.parent = parent
    return obj


def add_bevel_box(bm: bmesh.types.BMesh, size, center=(0, 0, 0), rot=(0, 0, 0), bevel_w: float = 0.0, segs: int = 2):
    sx, sy, sz = size
    mat = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4() @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    if bevel_w > 0.0:
        verts = ret["verts"]
        edges = list({e for v in verts for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=bevel_w, segments=segs, affect='EDGES', clamp_overlap=True)
    return ret["verts"]


def add_cylinder(bm: bmesh.types.BMesh, r1: float, r2: float, depth: float, segs: int = 16,
                 center=(0, 0, 0), rot=(0, 0, 0), cap: bool = True):
    mat = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4()
    ret = bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=segs,
                                radius1=r1, radius2=r2, depth=depth, matrix=mat)
    return ret["verts"]


def add_torus(bm: bmesh.types.BMesh, major_r: float, minor_r: float, maj_segs: int = 48, min_segs: int = 12,
              center=(0, 0, 0), rot=(0, 0, 0), arc: float = math.tau, squash_z: float = 1.0):
    xform = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4()
    closed = abs(arc - math.tau) < 1e-4
    ring_count = maj_segs if closed else maj_segs + 1
    rings = []
    for i in range(ring_count):
        theta = (float(i) / float(maj_segs)) * arc
        ct, st = math.cos(theta), math.sin(theta)
        ring = []
        for j in range(min_segs):
            phi = (float(j) / float(min_segs)) * math.tau
            cp, sp = math.cos(phi), math.sin(phi)
            rr = major_r + minor_r * cp
            p = Vector((rr * ct, rr * st, minor_r * sp * squash_z))
            ring.append(bm.verts.new(xform @ p))
        rings.append(ring)
    for i in range(maj_segs):
        r0 = rings[i]
        r1 = rings[(i + 1) % len(rings)]
        for j in range(min_segs):
            jn = (j + 1) % min_segs
            try:
                bm.faces.new((r0[j], r1[j], r1[jn], r0[jn]))
            except ValueError:
                pass


def add_pointed_arch(bm: bmesh.types.BMesh, span: float, height: float, depth: float, thickness: float,
                     center=(0, 0, 0), rot=(0, 0, 0), segs: int = 14):
    """Builds a gothic pointed arch along local X (span) and Z (height), extruded in Y (depth)."""
    xform = Matrix.Translation(Vector(center)) @ Euler(rot, 'XYZ').to_matrix().to_4x4()
    half = span * 0.5
    for side in (-1.0, 1.0):
        pts_in = []
        pts_out = []
        for i in range(segs + 1):
            t = float(i) / float(segs)
            # Pointed gothic curve from springing (side*half, 0) to apex (0, height)
            x_in = side * half * math.pow(1.0 - t, 1.25)
            z_in = height * math.sin(t * math.pi * 0.5)
            nx = side * math.cos(t * math.pi * 0.42)
            nz = math.sin(t * math.pi * 0.42) * 0.85
            pts_in.append(Vector((x_in, 0.0, z_in)))
            pts_out.append(Vector((x_in + nx * thickness, 0.0, z_in + nz * thickness)))
        hy = depth * 0.5
        rings = []
        for k in range(len(pts_in)):
            p0 = pts_in[k]
            p1 = pts_out[k]
            v0 = bm.verts.new(xform @ Vector((p0.x, -hy, p0.z)))
            v1 = bm.verts.new(xform @ Vector((p1.x, -hy, p1.z)))
            v2 = bm.verts.new(xform @ Vector((p1.x, hy, p1.z)))
            v3 = bm.verts.new(xform @ Vector((p0.x, hy, p0.z)))
            rings.append((v0, v1, v2, v3))
        for k in range(len(rings) - 1):
            a, b = rings[k], rings[k + 1]
            for j in range(4):
                jn = (j + 1) % 4
                try:
                    bm.faces.new((a[j], b[j], b[jn], a[jn]))
                except ValueError:
                    pass


def add_sculpted_rock(bm: bmesh.types.BMesh, radius: float, height: float, center=(0, 0, 0),
                      seed: int = 1, subdivisions: int = 2, flatness: float = 0.0):
    """Builds sharp angular craggy basalt/slate mountain spires & rocky boulders (never blobby eggs)."""
    rng = random.Random(seed)
    ret = bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=1.0)
    verts = ret["verts"]
    axes = [(rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(0.15, 0.85), rng.uniform(2.2, 4.4)) for _ in range(5)]
    cvec = Vector(center)
    for v in verts:
        p = v.co.copy()
        disp = 1.0
        for ax, ay, az, freq in axes:
            d = abs(math.sin((p.x * ax + p.y * ay + p.z * az) * freq + seed * 0.7))
            disp += (d - 0.5) * 0.34
        # Taper sharply toward summit for jagged mountain peak silhouette
        peak_taper = max(0.18, 1.0 - max(0.0, p.z) * 0.72)
        strata = math.sin(p.z * 11.0 + seed) * 0.10
        x = p.x * radius * peak_taper * (disp + strata)
        y = p.y * radius * peak_taper * (disp - strata * 0.7)
        z = p.z * height * (0.78 + 0.32 * disp)
        if z < -height * 0.25:
            z = -height * 0.25
        if flatness > 0.0 and z > height * (1.0 - flatness):
            z = height * (1.0 - flatness)
        v.co = Vector((x, y, z)) + cvec


def build_distant_obsidian_spire(parent, loc, scale: float = 1.0,
                                 mat_obs=None, mat_glow=None, mat_gold=None):
    spire_root = make_empty("DistantObsidianSpire", loc=loc, parent=parent)
    bm_body = bmesh.new()
    bm_glow = bmesh.new()
    bm_trim = bmesh.new()

    s = scale
    # Tiered gothic monolithic base, mid, upper spire
    add_cylinder(bm_body, 11.0 * s, 7.6 * s, 20.0 * s, segs=8, center=(0, 0, 10.0 * s))
    add_cylinder(bm_body, 7.4 * s, 4.6 * s, 26.0 * s, segs=8, center=(0, 0, 32.0 * s))
    add_cylinder(bm_body, 4.4 * s, 1.4 * s, 22.0 * s, segs=8, center=(0, 0, 55.0 * s))
    # 8 sweeping flying buttresses & fins
    for i in range(8):
        ang = (i / 8.0) * math.tau
        ca, sa = math.cos(ang), math.sin(ang)
        add_bevel_box(bm_body, (1.4 * s, 5.2 * s, 26.0 * s),
                      center=(ca * 8.2 * s, sa * 8.2 * s, 13.0 * s),
                      rot=(0.18 * sa, -0.18 * ca, ang), bevel_w=0.14 * s, segs=1)
        add_bevel_box(bm_body, (0.95 * s, 3.6 * s, 22.0 * s),
                      center=(ca * 5.2 * s, sa * 5.2 * s, 38.0 * s),
                      rot=(0.14 * sa, -0.14 * ca, ang), bevel_w=0.10 * s, segs=1)
        # Glowing vertical seam
        add_bevel_box(bm_glow, (0.38 * s, 0.38 * s, 46.0 * s),
                      center=(ca * 5.6 * s, sa * 5.6 * s, 33.0 * s), rot=(0, 0, ang))
    # Crown spire forks & floating astrolabe ring
    for i in range(4):
        ang = (i / 4.0) * math.tau + math.pi * 0.25
        add_bevel_box(bm_body, (0.9 * s, 1.2 * s, 14.0 * s),
                      center=(math.cos(ang) * 2.5 * s, math.sin(ang) * 2.5 * s, 68.0 * s),
                      rot=(0, 0, ang), bevel_w=0.08 * s, segs=1)
    add_torus(bm_trim, 6.2 * s, 0.35 * s, 36, 10, center=(0, 0, 62.0 * s), rot=(0.25, 0.15, 0))
    add_torus(bm_trim, 8.4 * s, 0.28 * s, 40, 10, center=(0, 0, 52.0 * s), rot=(-0.20, 0.22, 0))
    # Apex glowing beacon core
    ret = bmesh.ops.create_icosphere(bm_glow, subdivisions=2, radius=2.6 * s)
    for v in ret["verts"]:
        v.co += Vector((0, 0, 66.0 * s))

    finish_mesh("SpireMonolithBody", bm_body, mat_obs, parent=spire_root, uv_scale=0.08)
    finish_mesh("SpireApexGlow", bm_glow, mat_glow, parent=spire_root, smooth=True, uv_scale=0.2)
    finish_mesh("SpireCrownTrim", bm_trim, mat_gold or mat_obs, parent=spire_root, smooth=True, uv_scale=0.15)
    return spire_root


def export_glb(filename: str):
    out_path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        export_yup=True,
        export_apply=True,
        export_normals=True,
        export_tangents=True,
        export_materials='EXPORT',
    )
    print(f"  [GLB] Exported {filename}")


# ---------------------------------------------------------------------------
# 1. MINE ARENA (Prologue - Rainy Northern Mine Clearing)
# ---------------------------------------------------------------------------
def build_mine_arena():
    print("Building mine_arena.glb ...")
    clear_scene()
    root = make_empty("MineArenaRoot")

    m_mud = make_mat("Mine_MudGround", (0.20, 0.18, 0.17), 0.02, 0.72)
    m_puddle = make_mat("Mine_WetPuddle", (0.10, 0.13, 0.18), 0.05, 0.06)
    m_slate = make_mat("Mine_SlateRock", (0.22, 0.24, 0.29), 0.04, 0.68)
    m_cliff = make_mat("Mine_DarkCliff", (0.16, 0.18, 0.23), 0.03, 0.78)
    m_wood = make_mat("Mine_WeatheredWood", (0.25, 0.18, 0.13), 0.0, 0.74)
    m_roof = make_mat("Mine_MossRoof", (0.14, 0.19, 0.15), 0.0, 0.80)
    m_iron = make_mat("Mine_RustedIron", (0.26, 0.23, 0.22), 0.82, 0.46)
    m_lantern = make_mat("Mine_LanternGlow", (1.0, 0.72, 0.34), 0.0, 0.2, emission=(1.0, 0.66, 0.24), emission_strength=3.4)
    m_void = make_mat("Mine_TunnelVoid", (0.015, 0.018, 0.028), 0.0, 0.95)
    m_obs = make_mat("Mine_ObsidianSpire", (0.07, 0.08, 0.13), 0.22, 0.18)
    m_spire_glow = make_mat("Mine_SpireViolet", (0.62, 0.32, 1.0), 0.1, 0.15, emission=(0.64, 0.30, 1.0), emission_strength=3.2)
    m_brass = make_mat("Mine_BrassTrim", (0.68, 0.54, 0.28), 0.92, 0.28)

    # 1. Playable Ground (flat at z=0 inside r=20, sloped rim outside)
    bm_g = bmesh.new()
    rings = 16
    segs = 48
    ring_verts = []
    center_v = bm_g.verts.new((0, 0, 0))
    for ri in range(1, rings + 1):
        t = float(ri) / float(rings)
        rad = t * 34.0
        rv = []
        for si in range(segs):
            ang = (si / float(segs)) * math.tau
            x, y = math.cos(ang) * rad, math.sin(ang) * rad
            z = 0.0
            if rad > 19.5:
                edge_t = (rad - 19.5) / 14.5
                z = (edge_t ** 1.6) * (3.6 + 1.4 * math.sin(ang * 5.0) + 0.9 * math.cos(ang * 9.0))
            rv.append(bm_g.verts.new((x, y, z)))
        ring_verts.append(rv)
    for si in range(segs):
        sn = (si + 1) % segs
        bm_g.faces.new((center_v, ring_verts[0][si], ring_verts[0][sn]))
    for ri in range(len(ring_verts) - 1):
        for si in range(segs):
            sn = (si + 1) % segs
            bm_g.faces.new((ring_verts[ri][si], ring_verts[ri + 1][si], ring_verts[ri + 1][sn], ring_verts[ri][sn]))
    # Ensure ClearingGround normals point strictly UP (+Z) and solidify underside so cull_back never hides floor
    bm_g.normal_update()
    for f in bm_g.faces:
        if f.normal.z < 0.0:
            f.normal_flip()
    # Add closed underside skirt + bottom cap so it's a watertight solid terrain volume
    outer = ring_verts[-1]
    bot_ring = [bm_g.verts.new((v.co.x, v.co.y, -4.0)) for v in outer]
    bot_center = bm_g.verts.new((0, 0, -4.0))
    for si in range(segs):
        sn = (si + 1) % segs
        bm_g.faces.new((outer[si], bot_ring[si], bot_ring[sn], outer[sn]))
        bm_g.faces.new((bot_center, bot_ring[sn], bot_ring[si]))
    finish_mesh("ClearingGround", bm_g, m_mud, parent=root, smooth=True, uv_scale=0.22)

    # 2. Carved sunken slate flagstone apron + stone curb ring + wet rain puddles
    bm_flag = bmesh.new()
    # Central combat circle inlaid slate kerbstone slabs (flush at z=0.004)
    for i in range(32):
        ang = (i / 32.0) * math.tau
        rad = 11.8
        add_bevel_box(bm_flag, (2.15, 0.95, 0.08),
                      center=(math.cos(ang) * rad, math.sin(ang) * rad, -0.025),
                      rot=(0, 0, ang + math.pi * 0.5), bevel_w=0.03, segs=1)
    # Scattered sunken stone slabs around perimeter & retaining walls
    for i in range(18):
        ang = (i / 18.0) * math.tau + 0.14
        if abs(ang - 0.95) < 0.35:
            continue
        r_wall = 18.6 + math.sin(i * 2.3) * 0.8
        h_wall = 1.6 + (i % 4) * 0.45
        add_bevel_box(bm_flag, (3.6, 1.35, h_wall),
                      center=(math.cos(ang) * r_wall, math.sin(ang) * r_wall, h_wall * 0.48),
                      rot=(0, 0, ang + math.pi * 0.5), bevel_w=0.08, segs=2)
        # Stone coping slab on top
        add_bevel_box(bm_flag, (3.85, 1.55, 0.24),
                      center=(math.cos(ang) * r_wall, math.sin(ang) * r_wall, h_wall + 0.08),
                      rot=(0, 0, ang + math.pi * 0.5), bevel_w=0.05, segs=1)
    finish_mesh("MineStoneCurbsAndWalls", bm_flag, m_slate, parent=root, uv_scale=0.35)

    # Wet puddles are now handled organically by pbr_arena_surface.gdshader (puddle_strength + rain_ripples)
    # on ClearingGround itself for seamless feathered SSR reflections with zero polygon seams.

    # 3. Embedded curved rusted-iron minecart tracks & wooden sleepers + central drainage grate
    bm_rails = bmesh.new()
    bm_ties = bmesh.new()
    for step in range(28):
        t0 = step / 28.0
        t1 = (step + 1) / 28.0
        def track_pt(t):
            # Curves along east side from (12.8, -11) to tunnel (10.5, 14.5)
            x = 12.8 - 2.3 * (t ** 1.4) + math.sin(t * math.pi) * 1.4
            y = -11.0 + 25.5 * t
            return Vector((x, y, 0.0))
        p0, p1 = track_pt(t0), track_pt(t1)
        d = (p1 - p0).normalized()
        perp = Vector((-d.y, d.x, 0.0))
        mid = (p0 + p1) * 0.5
        ang = math.atan2(d.y, d.x)
        seg_len = (p1 - p0).length + 0.04
        # Wooden sleeper
        add_bevel_box(bm_ties, (0.22, 1.55, 0.05), center=(mid.x, mid.y, 0.015), rot=(0, 0, ang), bevel_w=0.01, segs=1)
        # Twin iron rails
        for side in (-0.52, 0.52):
            rp = mid + perp * side
            add_bevel_box(bm_rails, (seg_len, 0.075, 0.07), center=(rp.x, rp.y, 0.045), rot=(0, 0, ang), bevel_w=0.01, segs=1)
    # Central iron drainage grate bars (flush)
    add_torus(bm_rails, 1.55, 0.06, 28, 8, center=(0, 0, 0.01), squash_z=0.35)
    for gi in range(-3, 4):
        add_bevel_box(bm_rails, (2.8, 0.06, 0.025), center=(0, gi * 0.36, 0.012))
    finish_mesh("MineIronTracks", bm_rails, m_iron, parent=root, uv_scale=0.8)
    finish_mesh("MineTrackSleepers", bm_ties, m_wood, parent=root, uv_scale=0.6)

    # 4. Detailed MineShed (Blender (-11.5, 9.5, 0) -> Godot (-11.5, 0, -9.5))
    shed = make_empty("MineShed", loc=(-11.5, 9.5, 0.0), rot=(0, 0, -0.52), parent=root)
    bm_sw = bmesh.new()
    bm_sr = bmesh.new()
    bm_si = bmesh.new()
    bm_sl = bmesh.new()
    # Stone foundation plinth
    bm_sf = bmesh.new()
    add_bevel_box(bm_sf, (6.2, 4.8, 0.48), center=(0, 0, 0.24), bevel_w=0.06, segs=2)
    finish_mesh("ShedFoundation", bm_sf, m_slate, parent=shed, uv_scale=0.45)
    # Timber corner & mid posts
    for px in (-2.75, 0.0, 2.75):
        for py in (-2.1, 2.1):
            add_bevel_box(bm_sw, (0.28, 0.28, 3.6), center=(px, py, 2.2), bevel_w=0.03, segs=1)
    # Horizontal plank walls with doorway & window recess
    for pi in range(9):
        pz = 0.65 + pi * 0.36
        add_bevel_box(bm_sw, (5.5, 0.16, 0.32), center=(0, 2.05, pz), bevel_w=0.015, segs=1)
        add_bevel_box(bm_sw, (0.16, 4.1, 0.32), center=(-2.7, 0, pz), bevel_w=0.015, segs=1)
        add_bevel_box(bm_sw, (0.16, 4.1, 0.32), center=(2.7, 0, pz), bevel_w=0.015, segs=1)
        # Front wall leaves doorway on right and glowing window on left
        if pz < 2.6:
            add_bevel_box(bm_sw, (2.2, 0.16, 0.32), center=(-1.5, -2.05, pz), bevel_w=0.015, segs=1)
            add_bevel_box(bm_sw, (1.1, 0.16, 0.32), center=(2.1, -2.05, pz), bevel_w=0.015, segs=1)
        else:
            add_bevel_box(bm_sw, (5.5, 0.16, 0.32), center=(0, -2.05, pz), bevel_w=0.015, segs=1)
    # Porch overhang posts & crossbeams
    for px in (-2.6, 2.6):
        add_bevel_box(bm_sw, (0.22, 0.22, 3.4), center=(px, -3.5, 1.9), bevel_w=0.02, segs=1)
    add_bevel_box(bm_sw, (5.8, 0.24, 0.26), center=(0, -3.5, 3.55), bevel_w=0.02, segs=1)
    # Pitched layered slate/moss roof + ridge beam
    add_bevel_box(bm_sr, (6.8, 4.2, 0.24), center=(0, -1.65, 4.45), rot=(0.44, 0, 0), bevel_w=0.04, segs=1)
    add_bevel_box(bm_sr, (6.8, 3.6, 0.24), center=(0, 1.55, 4.55), rot=(-0.44, 0, 0), bevel_w=0.04, segs=1)
    add_bevel_box(bm_sw, (7.0, 0.32, 0.34), center=(0, 0.0, 5.28), bevel_w=0.04, segs=1)
    # Iron chimney + porch lantern bracket
    add_cylinder(bm_si, 0.32, 0.26, 2.4, 12, center=(1.8, 1.1, 5.6))
    add_bevel_box(bm_si, (0.10, 0.95, 0.10), center=(2.5, -3.5, 3.05))
    # Hanging lantern cage & glowing glass core (aligns with Godot (-9.2, 2.8, -8.8))
    add_cylinder(bm_si, 0.22, 0.08, 0.22, 6, center=(2.5, -3.95, 2.95))
    add_cylinder(bm_sl, 0.16, 0.16, 0.38, 8, center=(2.5, -3.95, 2.66))
    add_cylinder(bm_si, 0.20, 0.14, 0.12, 6, center=(2.5, -3.95, 2.42))
    # Warm glowing window pane
    add_bevel_box(bm_sl, (0.95, 0.08, 0.85), center=(-1.5, -2.02, 2.05))
    finish_mesh("ShedTimber", bm_sw, m_wood, parent=shed, uv_scale=0.55)
    finish_mesh("ShedRoof", bm_sr, m_roof, parent=shed, uv_scale=0.45)
    finish_mesh("ShedIronwork", bm_si, m_iron, parent=shed, uv_scale=0.8)
    finish_mesh("ShedLanternGlass", bm_sl, m_lantern, parent=shed, uv_scale=1.0)

    # 5. MineTunnel (Blender (10.5, 14.5, 0) -> Godot (10.5, 0, -14.5))
    tunnel = make_empty("MineTunnel", loc=(10.5, 14.5, 0.0), rot=(0, 0, -0.18), parent=root)
    bm_ts = bmesh.new()
    bm_tw = bmesh.new()
    bm_tv = bmesh.new()
    bm_tl = bmesh.new()
    # Heavy stone portal arch + recessed tunnel depth
    add_pointed_arch(bm_ts, span=4.8, height=5.4, depth=3.8, thickness=1.15, center=(0, 0, 0), segs=12)
    add_bevel_box(bm_ts, (2.2, 4.2, 3.6), center=(-3.1, 0, 1.8), bevel_w=0.14, segs=2)
    add_bevel_box(bm_ts, (2.2, 4.2, 3.6), center=(3.1, 0, 1.8), bevel_w=0.14, segs=2)
    # Timber framing inside tunnel
    for ty in (-1.4, 0.0, 1.4):
        add_bevel_box(bm_tw, (0.34, 0.34, 4.6), center=(-2.1, ty, 2.3), bevel_w=0.03, segs=1)
        add_bevel_box(bm_tw, (0.34, 0.34, 4.6), center=(2.1, ty, 2.3), bevel_w=0.03, segs=1)
        add_bevel_box(bm_tw, (4.8, 0.36, 0.38), center=(0, ty, 4.65), bevel_w=0.03, segs=1)
    # Dark interior void
    add_bevel_box(bm_tv, (4.4, 0.5, 4.8), center=(0, 1.9, 2.4))
    # Tunnel entrance lantern
    add_cylinder(bm_tl, 0.18, 0.18, 0.42, 8, center=(-2.2, -1.9, 2.7))
    finish_mesh("TunnelStonePortal", bm_ts, m_slate, parent=tunnel, uv_scale=0.38)
    finish_mesh("TunnelTimberFrames", bm_tw, m_wood, parent=tunnel, uv_scale=0.52)
    finish_mesh("TunnelVoid", bm_tv, m_void, parent=tunnel)
    finish_mesh("TunnelLantern", bm_tl, m_lantern, parent=tunnel)

    # 6. Storytelling Props: Detailed Ore Minecart, Timber Hoist Crane, Barrels & Crates
    bm_props_w = bmesh.new()
    bm_props_i = bmesh.new()
    bm_props_r = bmesh.new()
    # Minecart on tracks at Blender (12.6, 3.2, 0)
    mc = Vector((12.6, 3.2, 0.0))
    add_bevel_box(bm_props_i, (1.45, 2.15, 0.95), center=mc + Vector((0, 0, 0.85)), rot=(0, 0, 0.14), bevel_w=0.04, segs=2)
    add_bevel_box(bm_props_i, (1.62, 2.32, 0.12), center=mc + Vector((0, 0, 1.32)), rot=(0, 0, 0.14), bevel_w=0.02, segs=1)
    for wx in (-0.65, 0.65):
        for wy in (-0.68, 0.68):
            add_cylinder(bm_props_i, 0.28, 0.28, 0.12, 14, center=mc + Vector((wx, wy, 0.30)), rot=(0, math.pi * 0.5, 0.14))
    add_sculpted_rock(bm_props_r, 0.65, 0.42, center=mc + Vector((0, 0.15, 1.32)), seed=19, subdivisions=2)
    add_sculpted_rock(bm_props_r, 0.52, 0.36, center=mc + Vector((0.1, -0.42, 1.28)), seed=23, subdivisions=2)
    # Timber Hoist Crane at Blender (-13.6, -4.5, 0)
    cr = Vector((-13.6, -4.5, 0.0))
    add_bevel_box(bm_props_w, (0.42, 0.42, 6.8), center=cr + Vector((0, 0, 3.4)), bevel_w=0.04, segs=1)
    add_bevel_box(bm_props_w, (0.34, 4.4, 0.34), center=cr + Vector((0.0, 1.6, 6.5)), rot=(0.25, 0, 0), bevel_w=0.03, segs=1)
    add_bevel_box(bm_props_w, (0.28, 2.6, 0.28), center=cr + Vector((0.0, 1.0, 5.2)), rot=(-0.78, 0, 0), bevel_w=0.02, segs=1)
    add_cylinder(bm_props_i, 0.04, 0.04, 3.4, 8, center=cr + Vector((0, 3.3, 5.1)))
    add_cylinder(bm_props_i, 0.62, 0.48, 0.95, 12, center=cr + Vector((0, 3.3, 3.1)))
    # Barrels & crates near shed and east wall
    for bx, by in [(-8.6, 6.2), (-7.7, 6.6), (-8.2, 5.3), (11.2, -5.8), (12.1, -5.2)]:
        add_cylinder(bm_props_w, 0.36, 0.36, 0.96, 14, center=(bx, by, 0.48))
        add_torus(bm_props_i, 0.37, 0.025, 16, 6, center=(bx, by, 0.22))
        add_torus(bm_props_i, 0.37, 0.025, 16, 6, center=(bx, by, 0.74))
    for cx, cy, crz in [(-10.8, 3.8, 0.3), (-11.9, 2.9, -0.2), (10.5, -7.2, 0.5)]:
        add_bevel_box(bm_props_w, (1.05, 1.05, 0.95), center=(cx, cy, 0.48), rot=(0, 0, crz), bevel_w=0.04, segs=1)
    finish_mesh("MinePropsWood", bm_props_w, m_wood, parent=root, uv_scale=0.65)
    finish_mesh("MinePropsIron", bm_props_i, m_iron, parent=root, uv_scale=0.85)
    finish_mesh("MinePropsOre", bm_props_r, m_slate, parent=root, smooth=True, uv_scale=0.6)

    # 7. Sculpted Angular Slate Cliff Amphitheater & Distant Mountain Ridges (flat-faceted natural crags)
    bm_cliffs = bmesh.new()
    for i in range(22):
        ang = (i / 22.0) * math.tau
        # Leave wider dramatic scenic valley opening toward Spire (+Y) & shed framing
        if abs(ang - math.pi * 0.5) < 0.58:
            continue
        rad = 27.5 + (i % 3) * 4.5
        h = 9.0 + (i % 5) * 3.2
        r_size = 5.2 + (i % 4) * 1.5
        add_sculpted_rock(bm_cliffs, r_size, h,
                          center=(math.cos(ang) * rad, math.sin(ang) * rad, h * 0.34),
                          seed=100 + i * 7, subdivisions=2)
    # Distant silhouette mountain ridges framing the Spire
    for mx, my, mr, mh, sd in [(-36, 56, 17, 26, 301), (38, 54, 19, 29, 302), (-54, 34, 16, 22, 303), (54, 30, 17, 24, 304)]:
        add_sculpted_rock(bm_cliffs, mr, mh, center=(mx, my, mh * 0.30), seed=sd, subdivisions=2)
    finish_mesh("MineCliffAmphitheater", bm_cliffs, m_cliff, parent=root, smooth=False, uv_scale=0.14)

    # 8. Monumental Distant Obsidian Spire at Godot (2.5, 0, -68) = Blender (2.5, 68, 0)
    build_distant_obsidian_spire(root, loc=(2.5, 68.0, -2.0), scale=1.05,
                                 mat_obs=m_obs, mat_glow=m_spire_glow, mat_gold=m_brass)

    export_glb("mine_arena.glb")


# ---------------------------------------------------------------------------
# 2. BRIDGE ARENA (Act 1a - Graystone Misty Gothic Viaduct & Rusted Iron Arch)
# ---------------------------------------------------------------------------
def build_bridge_arena():
    print("Building bridge_arena.glb ...")
    clear_scene()
    root = make_empty("BridgeArenaRoot")

    m_cobble = make_mat("Bridge_Cobble", (0.24, 0.26, 0.30), 0.04, 0.58)
    m_puddle = make_mat("Bridge_WetPuddle", (0.11, 0.16, 0.20), 0.05, 0.05)
    m_pier = make_mat("Bridge_Pier", (0.20, 0.22, 0.26), 0.03, 0.72)
    m_iron = make_mat("Bridge_RustedIron", (0.26, 0.21, 0.19), 0.84, 0.44)
    m_lantern = make_mat("Bridge_Lantern", (1.0, 0.74, 0.36), 0.0, 0.2, emission=(1.0, 0.70, 0.30), emission_strength=3.6)
    m_decay = make_mat("Bridge_DecayMote", (0.24, 0.88, 0.68), 0.1, 0.18, emission=(0.22, 0.88, 0.64), emission_strength=2.8)
    m_spire = make_mat("Bridge_Spire", (0.07, 0.08, 0.13), 0.22, 0.18)
    m_spire_glow = make_mat("Bridge_SpireGlow", (0.58, 0.32, 1.0), 0.1, 0.15, emission=(0.60, 0.30, 1.0), emission_strength=3.0)
    m_brass = make_mat("Bridge_BrassTrim", (0.72, 0.58, 0.30), 0.92, 0.26)

    # 1. BridgeDeck & BridgeRoadMain (flat at z=0, width 18.4m, length 48m)
    bm_road = bmesh.new()
    add_bevel_box(bm_road, (18.4, 48.0, 1.2), center=(0, 0, -0.60), bevel_w=0.06, segs=2)
    finish_mesh("BridgeRoadMain", bm_road, m_cobble, parent=root, uv_scale=0.36)

    # Wet cobblestone puddles are rendered organically by pbr_arena_surface.gdshader on BridgeRoadMain.

    # 2. BridgeDeck under-structure, vaulted stone piers, crenellated parapets, end gatehouses
    bm_deck = bmesh.new()
    # Raised stone sidewalks / curbs along x = +-8.6
    for side in (-1.0, 1.0):
        add_bevel_box(bm_deck, (1.45, 48.0, 0.34), center=(side * 8.95, 0, 0.14), bevel_w=0.05, segs=2)
        # Molded outer cornice under bridge deck
        add_bevel_box(bm_deck, (1.1, 48.0, 1.45), center=(side * 9.45, 0, -1.25), bevel_w=0.08, segs=2)
        # Gothic stone parapet posts + crenellated walls with dramatic battle-damaged gaps
        for idx, py in enumerate(range(-21, 22, 3)):
            add_bevel_box(bm_deck, (0.72, 0.72, 1.55), center=(side * 9.3, float(py), 0.92), bevel_w=0.06, segs=2)
            # Finial cap
            add_bevel_box(bm_deck, (0.88, 0.88, 0.22), center=(side * 9.3, float(py), 1.76), bevel_w=0.04, segs=1)
            if idx not in (5, 10):  # dramatic broken breach in parapet
                add_bevel_box(bm_deck, (0.46, 2.35, 1.15), center=(side * 9.3, float(py) + 1.5, 0.72), bevel_w=0.04, segs=1)
    # Colossal stone piers & under-bridge masonry arches plunging into canyon mist
    for py in (-16.0, 0.0, 16.0):
        for sx in (-7.2, 7.2):
            add_bevel_box(bm_deck, (3.2, 4.4, 28.0), center=(sx, py, -15.0), bevel_w=0.16, segs=2)
        add_pointed_arch(bm_deck, span=14.4, height=6.5, depth=3.6, thickness=1.4, center=(0, py, -7.8), segs=12)
    # Twin ruined Gothic gatehouse watchtowers at both bridge ends (y = +-24.5)
    for ey in (-24.8, 24.8):
        for sx in (-9.6, 9.6):
            add_bevel_box(bm_deck, (3.6, 3.6, 11.5), center=(sx, ey, 5.2), bevel_w=0.14, segs=2)
            add_bevel_box(bm_deck, (4.1, 4.1, 0.55), center=(sx, ey, 11.1), bevel_w=0.06, segs=1)
            # Battlement merlons
            for bx in (-1.4, 0.0, 1.4):
                for by in (-1.4, 1.4):
                    add_bevel_box(bm_deck, (0.72, 0.55, 0.95), center=(sx + bx, ey + by, 11.85), bevel_w=0.04, segs=1)
        # Spanning stone gate arch
        add_pointed_arch(bm_deck, span=16.0, height=8.8, depth=2.6, thickness=1.35, center=(0, ey, 3.2), segs=14)
    finish_mesh("BridgeDeck", bm_deck, m_pier, parent=root, uv_scale=0.28)

    # 3. Monumental Riveted Rusted-Iron Overhead Truss Arches, Chains & 4 Streetlamps
    bm_iron = bmesh.new()
    bm_lamp = bmesh.new()
    for ay in (-11.0, 0.0, 11.0):
        # Twin parallel arch chords + cross-bracing ribs
        add_pointed_arch(bm_iron, span=18.2, height=11.4, depth=0.72, thickness=0.68, center=(0, ay, 0.6), segs=16)
        add_pointed_arch(bm_iron, span=16.8, height=10.1, depth=0.45, thickness=0.42, center=(0, ay, 0.6), segs=16)
        # Hanging iron chains from arch
        for cx in (-4.8, 4.8):
            add_cylinder(bm_iron, 0.07, 0.07, 3.2, 8, center=(cx, ay, 7.2))
            add_torus(bm_iron, 0.24, 0.05, 12, 6, center=(cx, ay, 5.5), rot=(math.pi * 0.5, 0, 0))
    # Longitudinal overhead tie beams connecting the 3 arches
    for bx in (-5.6, 0.0, 5.6):
        bz = 11.4 if bx == 0.0 else 8.8
        add_bevel_box(bm_iron, (0.48, 22.8, 0.52), center=(bx, 0, bz), bevel_w=0.04, segs=1)
    # 4 Ornate wrought-iron curved streetlamps (aligned with ArenaLightingDirector!)
    # Blender (sx*8.2, ly, 4.6) -> Godot (sx*8.2, 4.6, -ly)
    for ly in (-6.0, 10.0):
        for sx in (-1.0, 1.0):
            px = sx * 8.65
            add_cylinder(bm_iron, 0.26, 0.14, 4.9, 10, center=(px, ly, 2.45))
            add_bevel_box(bm_iron, (1.15, 0.14, 0.14), center=(px - sx * 0.48, ly, 4.85), bevel_w=0.02, segs=1)
            lx = px - sx * 0.92
            add_cylinder(bm_iron, 0.28, 0.06, 0.30, 6, center=(lx, ly, 4.72))
            add_cylinder(bm_lamp, 0.22, 0.18, 0.54, 6, center=(lx, ly, 4.34))
            add_cylinder(bm_iron, 0.22, 0.08, 0.18, 6, center=(lx, ly, 4.00))
    finish_mesh("BridgeRustedIronTruss", bm_iron, m_iron, parent=root, uv_scale=0.65)
    finish_mesh("BridgeStreetLamps", bm_lamp, m_lantern, parent=root, uv_scale=1.0)

    # 4. Canyon cliffs (distinct cliff rock material, flat-faceted crags), floating decay shards & Spire
    m_canyon_cliff = make_mat("Bridge_CanyonCliff", (0.14, 0.19, 0.21), 0.02, 0.84)
    bm_canyon = bmesh.new()
    for cx, cy, cr, ch, sd in [(-34, 18, 16, 26, 401), (36, 14, 18, 28, 402), (-38, -18, 15, 22, 403), (37, -16, 16, 24, 404)]:
        add_sculpted_rock(bm_canyon, cr, ch, center=(cx, cy, -6.0), seed=sd, subdivisions=2)
    finish_mesh("BridgeCanyonCliffs", bm_canyon, m_canyon_cliff, parent=root, smooth=False, uv_scale=0.12)

    bm_motes = bmesh.new()
    for i in range(16):
        ang = (i / 16.0) * math.tau
        sx = (11.8 + (i % 3) * 2.2) * (1.0 if i % 2 == 0 else -1.0)
        sy = -16.0 + i * 2.1
        sz = 1.6 + math.sin(i * 1.9) * 2.2
        add_sculpted_rock(bm_motes, 0.35 + (i % 3) * 0.14, 0.52, center=(sx, sy, sz), seed=500 + i, subdivisions=1)
    finish_mesh("BridgeDecayShards", bm_motes, m_decay, parent=root, uv_scale=0.8)

    build_distant_obsidian_spire(root, loc=(4.0, 74.0, -6.0), scale=1.1,
                                 mat_obs=m_spire, mat_glow=m_spire_glow, mat_gold=m_brass)

    export_glb("bridge_arena.glb")


# ---------------------------------------------------------------------------
# 3. OBSERVATORY ARENA (Act 1b - Royal Starlight Observatory Terrace)
# ---------------------------------------------------------------------------
def build_observatory_arena():
    print("Building observatory_arena.glb ...")
    clear_scene()
    root = make_empty("ObservatoryArenaRoot")

    m_marble = make_mat("Obs_DarkMarble", (0.14, 0.16, 0.24), 0.08, 0.22)
    m_stone = make_mat("Obs_CarvedStone", (0.24, 0.25, 0.31), 0.04, 0.58)
    m_brass = make_mat("Obs_GildedBrass", (0.82, 0.66, 0.32), 0.94, 0.22)
    m_star = make_mat("Obs_StarGlow", (0.88, 0.92, 1.0), 0.1, 0.12, emission=(0.82, 0.88, 1.0), emission_strength=3.2)
    m_violet = make_mat("Obs_VioletRune", (0.66, 0.40, 1.0), 0.15, 0.18, emission=(0.66, 0.36, 1.0), emission_strength=2.9)
    m_spire = make_mat("Obs_SpireDark", (0.07, 0.08, 0.13), 0.22, 0.18)

    # 1. Circular Stepped Dark Marble Floor (StarTerraceFloor, flat at z=0 inside r=18.5)
    bm_fl = bmesh.new()
    add_cylinder(bm_fl, 19.6, 19.2, 1.2, segs=64, center=(0, 0, -0.60))
    add_cylinder(bm_fl, 21.4, 21.0, 1.2, segs=64, center=(0, 0, -1.40))
    add_cylinder(bm_fl, 23.2, 22.8, 3.6, segs=48, center=(0, 0, -3.60))
    finish_mesh("StarTerraceFloor", bm_fl, m_marble, parent=root, smooth=True, uv_scale=0.22)

    # 2. Inlaid Gilded Brass Compass Rose, Zodiac Rings & Glowing Violet Star Runes (flush z=0.012)
    bm_inlay = bmesh.new()
    bm_runes = bmesh.new()
    for r_ring, thick in [(3.2, 0.14), (7.6, 0.18), (12.4, 0.20), (16.2, 0.24)]:
        add_torus(bm_inlay, r_ring, thick, 64, 8, center=(0, 0, 0.012), squash_z=0.14)
    add_torus(bm_runes, 7.9, 0.07, 64, 6, center=(0, 0, 0.015), squash_z=0.15)
    add_torus(bm_runes, 12.75, 0.08, 64, 6, center=(0, 0, 0.015), squash_z=0.15)
    for i in range(12):
        ang = (i / 12.0) * math.tau
        ca, sa = math.cos(ang), math.sin(ang)
        add_bevel_box(bm_inlay, (13.0, 0.18, 0.04), center=(ca * 9.7, sa * 9.7, 0.008), rot=(0, 0, ang))
        # Cardinal diamond star points
        if i % 3 == 0:
            add_bevel_box(bm_runes, (1.4, 0.26, 0.04), center=(ca * 5.4, sa * 5.4, 0.014), rot=(0, 0, ang))
    finish_mesh("ObsBrassCompassInlay", bm_inlay, m_brass, parent=root, smooth=True, uv_scale=0.8)
    finish_mesh("ObsFloorRunes", bm_runes, m_violet, parent=root, smooth=True, uv_scale=0.8)

    # 3. 12 Fluted Classical Columns, Carved Capitals, Balustrades, Broken Ribbed Dome & Star Lanterns
    bm_col = bmesh.new()
    bm_brs = bmesh.new()
    bm_lnt = bmesh.new()
    col_r = 18.2
    for i in range(12):
        ang = (i / 12.0) * math.tau
        # Leave grand panoramic sky view behind the Armillary (around +Y, i==3)
        if i == 3:
            continue
        cx, cy = math.cos(ang) * col_r, math.sin(ang) * col_r
        # Pedestal plinth
        add_bevel_box(bm_col, (1.95, 1.95, 1.35), center=(cx, cy, 0.675), rot=(0, 0, ang), bevel_w=0.08, segs=2)
        add_torus(bm_brs, 0.88, 0.12, 20, 8, center=(cx, cy, 1.42))
        # Fluted shaft (main cylinder + 8 surrounding flute ribs)
        add_cylinder(bm_col, 0.72, 0.64, 9.8, 16, center=(cx, cy, 6.35))
        for fi in range(8):
            fa = ang + (fi / 8.0) * math.tau
            add_cylinder(bm_col, 0.14, 0.12, 9.4, 8, center=(cx + math.cos(fa) * 0.66, cy + math.sin(fa) * 0.66, 6.35))
        # Corinthian stepped capital
        add_torus(bm_brs, 0.78, 0.14, 20, 8, center=(cx, cy, 11.25))
        add_bevel_box(bm_col, (1.85, 1.85, 0.62), center=(cx, cy, 11.75), rot=(0, 0, ang), bevel_w=0.08, segs=2)
        # Hanging brass astrolabe brazier lantern on alternating columns
        if i % 2 == 0:
            lx, ly = math.cos(ang) * (col_r - 1.55), math.sin(ang) * (col_r - 1.55)
            add_bevel_box(bm_brs, (1.75, 0.14, 0.14), center=(math.cos(ang) * (col_r - 0.8), math.sin(ang) * (col_r - 0.8), 5.3), rot=(0, 0, ang))
            add_torus(bm_brs, 0.42, 0.05, 16, 6, center=(lx, ly, 4.65), rot=(math.pi * 0.5, 0, ang))
            ret = bmesh.ops.create_icosphere(bm_lnt, subdivisions=2, radius=0.26)
            for v in ret["verts"]:
                v.co += Vector((lx, ly, 4.65))
        # Balustrade railing between columns
        next_i = (i + 1) % 12
        if next_i != 3:
            ang2 = (next_i / 12.0) * math.tau
            p1 = Vector((math.cos(ang) * col_r, math.sin(ang) * col_r, 0))
            p2 = Vector((math.cos(ang2) * col_r, math.sin(ang2) * col_r, 0))
            mid = (p1 + p2) * 0.5
            seg_len = (p2 - p1).length - 1.6
            dir_a = math.atan2(p2.y - p1.y, p2.x - p1.x)
            add_bevel_box(bm_col, (seg_len, 0.42, 0.24), center=(mid.x, mid.y, 1.25), rot=(0, 0, dir_a), bevel_w=0.04, segs=1)
            add_bevel_box(bm_col, (seg_len, 0.48, 0.30), center=(mid.x, mid.y, 0.15), rot=(0, 0, dir_a), bevel_w=0.04, segs=1)
            for bi in range(5):
                bt = (bi + 1) / 6.0
                bp = p1.lerp(p2, bt)
                add_cylinder(bm_col, 0.11, 0.09, 1.0, 10, center=(bp.x, bp.y, 0.72))

    # Open Gothic Ribbed Sky-Dome Ring & Broken Arch Ribs
    add_torus(bm_col, col_r, 0.65, 64, 10, center=(0, 0, 12.2))
    add_torus(bm_brs, col_r - 0.55, 0.18, 64, 8, center=(0, 0, 12.2))
    for i in range(6):
        ang = (i / 6.0) * math.tau + 0.26
        # Sweeping partial dome rib curving upward toward open starry zenith
        rib_segs = 14
        prev_rings = None
        for rs in range(rib_segs + 1):
            t = rs / float(rib_segs)
            theta = t * 0.92  # stops open before apex to frame stars
            rr = col_r * math.cos(theta)
            zz = 12.2 + col_r * 0.72 * math.sin(theta)
            ca, sa = math.cos(ang), math.sin(ang)
            tang = Vector((-sa, ca, 0))
            radv = Vector((ca, sa, 0))
            c = Vector((ca * rr, sa * rr, zz))
            w, h = 0.48 * (1.0 - 0.35 * t), 0.72 * (1.0 - 0.3 * t)
            ring = [
                bm_col.verts.new(c - tang * w - radv * h),
                bm_col.verts.new(c + tang * w - radv * h),
                bm_col.verts.new(c + tang * w + radv * h),
                bm_col.verts.new(c - tang * w + radv * h),
            ]
            if prev_rings is not None:
                for j in range(4):
                    jn = (j + 1) % 4
                    bm_col.faces.new((prev_rings[j], ring[j], ring[jn], prev_rings[jn]))
            prev_rings = ring

    finish_mesh("ObsColonnadeAndDome", bm_col, m_stone, parent=root, smooth=True, uv_scale=0.32)
    finish_mesh("ObsBrassTrims", bm_brs, m_brass, parent=root, smooth=True, uv_scale=0.75)
    finish_mesh("ObsStarLanterns", bm_lnt, m_star, parent=root, smooth=True, uv_scale=1.0)

    # 4. Grand Rotating Celestial Armillary Sphere (GrandArmillaryA) at Blender (0, 16.5, 11.2)
    arm_root = make_empty("GrandArmillaryA", loc=(0.0, 16.5, 11.2), parent=root)
    bm_ab = bmesh.new()
    bm_ag = bmesh.new()
    add_torus(bm_ab, 6.4, 0.24, 56, 12, rot=(0.35, 0.18, 0.0))
    add_torus(bm_ab, 5.1, 0.20, 48, 10, rot=(-0.62, 0.45, 0.3))
    add_torus(bm_ab, 3.8, 0.16, 44, 10, rot=(1.08, -0.35, 0.6))
    add_torus(bm_ag, 5.75, 0.09, 48, 8, rot=(0.35, 0.18, 0.0))
    # Celestial axis rod & glowing star heart
    add_cylinder(bm_ab, 0.14, 0.14, 14.5, 12, rot=(0.35, 0.18, 0.0))
    ret = bmesh.ops.create_icosphere(bm_ag, subdivisions=3, radius=1.25)
    # Orbiting brass planetoid nodes
    for pi in range(6):
        pa = (pi / 6.0) * math.tau
        ret2 = bmesh.ops.create_icosphere(bm_ab, subdivisions=2, radius=0.42)
        off = Vector((math.cos(pa) * 5.1, math.sin(pa) * 5.1, math.sin(pa * 2.0) * 1.4))
        for v in ret2["verts"]:
            v.co += off
    finish_mesh("GrandArmillaryRings", bm_ab, m_brass, parent=arm_root, smooth=True, uv_scale=0.7)
    finish_mesh("GrandArmillaryCore", bm_ag, m_star, parent=arm_root, smooth=True, uv_scale=0.8)

    # 5. Distant Obsidian Spire rising beyond the observatory horizon
    build_distant_obsidian_spire(root, loc=(12.0, 76.0, -14.0), scale=1.15,
                                 mat_obs=m_spire, mat_glow=m_violet, mat_gold=m_brass)

    export_glb("observatory_arena.glb")


# ---------------------------------------------------------------------------
# 4. SPIRE SANCTUM ARENA (Act 2 - Obsidian Spire Calibration Cathedral)
# ---------------------------------------------------------------------------
def build_spire_arena():
    print("Building spire_arena.glb ...")
    clear_scene()
    root = make_empty("SpireArenaRoot")

    m_floor = make_mat("Spire_ObsFloor", (0.08, 0.09, 0.14), 0.18, 0.14)
    m_pillar = make_mat("Spire_Pillar", (0.12, 0.13, 0.19), 0.14, 0.28)
    m_brass = make_mat("Spire_Brass", (0.78, 0.62, 0.30), 0.94, 0.22)
    m_cyan = make_mat("Spire_CyanCircuit", (0.24, 0.88, 1.0), 0.15, 0.15, emission=(0.24, 0.88, 1.0), emission_strength=3.0)
    m_violet = make_mat("Spire_VioletCircuit", (0.64, 0.34, 1.0), 0.15, 0.15, emission=(0.64, 0.34, 1.0), emission_strength=2.8)
    m_red = make_mat("Spire_RedCircuit", (1.0, 0.34, 0.22), 0.15, 0.15, emission=(1.0, 0.32, 0.20), emission_strength=2.8)
    m_green = make_mat("Spire_GreenCircuit", (0.28, 0.94, 0.64), 0.15, 0.15, emission=(0.26, 0.92, 0.62), emission_strength=2.8)

    # 1. Mirror-Polished Octagonal Obsidian Chamber Floor (SpireChamberFloor, flat z=0)
    bm_fl = bmesh.new()
    add_cylinder(bm_fl, 22.5, 22.0, 1.4, segs=12, center=(0, 0, -0.70))
    add_cylinder(bm_fl, 25.0, 24.5, 2.4, segs=12, center=(0, 0, -2.00))
    finish_mesh("SpireChamberFloor", bm_fl, m_floor, parent=root, uv_scale=0.25)

    # 2. Concentric Brass Calibration Rings & 4-Force Glowing Floor Circuits
    bm_brs = bmesh.new()
    for rr, th in [(4.2, 0.14), (8.2, 0.16), (12.4, 0.18), (16.4, 0.22)]:
        add_torus(bm_brs, rr, th, 64, 8, center=(0, 0, 0.012), squash_z=0.14)
    finish_mesh("SpireFloorBrassRings", bm_brs, m_brass, parent=root, smooth=True, uv_scale=0.8)

    circuit_mats = [m_violet, m_cyan, m_red, m_green]
    for ci in range(4):
        ang = ci * (math.pi * 0.5) + math.pi * 0.25
        ca, sa = math.cos(ang), math.sin(ang)
        bm_c = bmesh.new()
        add_bevel_box(bm_c, (13.6, 0.28, 0.03), center=(ca * 11.2, sa * 11.2, 0.014), rot=(0, 0, ang))
        add_bevel_box(bm_c, (0.32, 0.32, 22.0), center=(ca * 19.6, sa * 19.6, 11.0), rot=(0, 0, ang))
        finish_mesh(f"SpireCircuit_{ci}", bm_c, circuit_mats[ci], parent=root, uv_scale=0.8)

    # 3. 12 Colossal Buttressed Obsidian Monolith Pillars + Cathedral Vaulted Oculus Ceiling
    bm_pil = bmesh.new()
    bm_pbr = bmesh.new()
    bm_pcm = bmesh.new()
    pil_r = 19.8
    for i in range(12):
        ang = (i / 12.0) * math.tau
        if i == 3:  # reserved for SpireCoreGate at +Y
            continue
        px, py = math.cos(ang) * pil_r, math.sin(ang) * pil_r
        # Multi-tiered gothic buttress pillar
        add_bevel_box(bm_pil, (2.6, 3.2, 2.2), center=(px, py, 1.1), rot=(0, 0, ang), bevel_w=0.14, segs=2)
        add_bevel_box(bm_pil, (1.85, 2.4, 23.0), center=(px, py, 13.5), rot=(0, 0, ang), bevel_w=0.12, segs=2)
        # Stepped inner rib fin
        in_x, in_y = math.cos(ang) * (pil_r - 1.35), math.sin(ang) * (pil_r - 1.35)
        add_bevel_box(bm_pil, (1.1, 0.92, 21.5), center=(in_x, in_y, 12.8), rot=(0, 0, ang), bevel_w=0.08, segs=2)
        # Brass collars along pillar height
        for cz in (2.3, 9.5, 16.8, 23.8):
            add_bevel_box(bm_pbr, (2.25, 2.75, 0.44), center=(px, py, cz), rot=(0, 0, ang), bevel_w=0.05, segs=1)
        # Vertical glowing seam facing arena center
        sx, sy = math.cos(ang) * (pil_r - 1.92), math.sin(ang) * (pil_r - 1.92)
        add_bevel_box(bm_pcm, (0.14, 0.18, 19.2), center=(sx, sy, 12.2), rot=(0, 0, ang))
        # Outer gothic curtain wall & alchemy organ-pipe conduits between pillars
        next_ang = ((i + 1) % 12) / 12.0 * math.tau
        mid_a = ang + (math.tau / 24.0)
        wx, wy = math.cos(mid_a) * (pil_r + 1.4), math.sin(mid_a) * (pil_r + 1.4)
        add_bevel_box(bm_pil, (1.1, 8.8, 26.0), center=(wx, wy, 13.0), rot=(0, 0, mid_a), bevel_w=0.08, segs=1)
        for oi in (-2, -1, 0, 1, 2):
            o_ang = mid_a + oi * 0.055
            ox, oy = math.cos(o_ang) * (pil_r + 0.55), math.sin(o_ang) * (pil_r + 0.55)
            oh = 15.0 + (2 - abs(oi)) * 2.8
            add_cylinder(bm_pbr, 0.24, 0.24, oh, 10, center=(ox, oy, oh * 0.5 + 1.5))

    # Vaulted Gothic Ceiling Ribbing & Open Oculus Crown (z = 26)
    add_torus(bm_pil, pil_r, 1.25, 48, 10, center=(0, 0, 25.0))
    add_torus(bm_pil, 8.2, 1.05, 48, 10, center=(0, 0, 29.2))
    add_torus(bm_pbr, 8.2, 0.28, 48, 8, center=(0, 0, 28.2))
    for i in range(12):
        ang = (i / 12.0) * math.tau
        ca, sa = math.cos(ang), math.sin(ang)
        add_bevel_box(bm_pil, (12.8, 1.05, 1.35),
                      center=(ca * 13.8, sa * 13.8, 27.1),
                      rot=(0.34 * sa, -0.34 * ca, ang), bevel_w=0.10, segs=1)
    finish_mesh("SpireCathedralPillars", bm_pil, m_pillar, parent=root, uv_scale=0.22)
    finish_mesh("SpireBrassConduits", bm_pbr, m_brass, parent=root, smooth=True, uv_scale=0.65)
    finish_mesh("SpirePillarGlowSeams", bm_pcm, m_cyan, parent=root, uv_scale=0.8)

    # 4. Monumental SpireCoreGate at Blender (0, 19.6, 0) -> Godot (0, 0, -19.6)
    gate = make_empty("SpireCoreGate", loc=(0.0, 19.6, 0.0), parent=root)
    bm_go = bmesh.new()
    bm_gb = bmesh.new()
    bm_gc = bmesh.new()
    add_pointed_arch(bm_go, span=12.4, height=18.2, depth=3.4, thickness=2.1, center=(0, 0, 0), segs=16)
    add_pointed_arch(bm_gb, span=10.6, height=16.6, depth=2.2, thickness=0.65, center=(0, -0.4, 0), segs=16)
    add_bevel_box(bm_go, (3.2, 4.0, 16.0), center=(-6.8, 0, 8.0), bevel_w=0.16, segs=2)
    add_bevel_box(bm_go, (3.2, 4.0, 16.0), center=(6.8, 0, 8.0), bevel_w=0.16, segs=2)
    # Central interlocking brass calibration gear & cyan core rift
    add_torus(bm_gb, 4.2, 0.32, 48, 10, center=(0, -0.5, 9.2), rot=(math.pi * 0.5, 0, 0))
    add_torus(bm_gb, 2.8, 0.22, 36, 8, center=(0, -0.6, 9.2), rot=(math.pi * 0.5, 0, 0))
    add_bevel_box(bm_gc, (1.25, 0.45, 13.8), center=(0, 0.2, 8.2), bevel_w=0.12, segs=2)
    add_torus(bm_gc, 3.5, 0.14, 40, 8, center=(0, -0.55, 9.2), rot=(math.pi * 0.5, 0, 0))
    finish_mesh("CoreGateObsidian", bm_go, m_pillar, parent=gate, uv_scale=0.25)
    finish_mesh("CoreGateBrass", bm_gb, m_brass, parent=gate, smooth=True, uv_scale=0.7)
    finish_mesh("CoreGateCyanRift", bm_gc, m_cyan, parent=gate, smooth=True, uv_scale=0.8)

    # 5. Suspended Concentric Rotating Calibration Halos (CeilingHalo_0/1/2)
    for idx, (hr, hz) in enumerate([(11.5, 16.5), (8.4, 19.8), (5.6, 22.8)]):
        h_empty = make_empty(f"CeilingHalo_{idx}", loc=(0, 0, hz), parent=root)
        bm_h = bmesh.new()
        bm_hg = bmesh.new()
        add_torus(bm_h, hr, 0.26, 56, 10)
        add_torus(bm_hg, hr - 0.35, 0.09, 56, 8)
        for p in range(8):
            pa = (p / 8.0) * math.tau
            add_bevel_box(bm_h, (0.55, 0.95, 0.72), center=(math.cos(pa) * hr, math.sin(pa) * hr, 0), rot=(0, 0, pa), bevel_w=0.06, segs=1)
        finish_mesh(f"CeilingHaloBrass_{idx}", bm_h, m_brass, parent=h_empty, smooth=True, uv_scale=0.7)
        finish_mesh(f"CeilingHaloGlow_{idx}", bm_hg, m_cyan, parent=h_empty, smooth=True, uv_scale=0.8)

    export_glb("spire_arena.glb")


# ---------------------------------------------------------------------------
# 5. APEX CORE ARENA (Act 3 Finale - Grand Unification Cosmic Summit)
# ---------------------------------------------------------------------------
def build_apex_arena():
    print("Building apex_arena.glb ...")
    clear_scene()
    root = make_empty("ApexArenaRoot")

    m_obs = make_mat("ApexObsidian", (0.075, 0.085, 0.14), 0.20, 0.14)
    m_stone = make_mat("ApexStone", (0.18, 0.20, 0.28), 0.08, 0.44)
    m_gold = make_mat("ApexGold", (0.86, 0.70, 0.34), 0.95, 0.20)
    m_silver = make_mat("ApexSilver", (0.76, 0.80, 0.90), 0.92, 0.22)
    m_core = make_mat("CoreWhite", (0.94, 0.96, 1.0), 0.15, 0.10, emission=(0.94, 0.96, 1.0), emission_strength=3.4)
    m_g = make_mat("RingG", (0.64, 0.34, 1.0), 0.2, 0.16, emission=(0.64, 0.32, 1.0), emission_strength=3.0)
    m_e = make_mat("RingE", (0.24, 0.88, 1.0), 0.2, 0.16, emission=(0.24, 0.88, 1.0), emission_strength=3.0)
    m_s = make_mat("RingS", (1.0, 0.34, 0.22), 0.2, 0.16, emission=(1.0, 0.32, 0.20), emission_strength=3.0)
    m_w = make_mat("RingW", (0.30, 0.96, 0.66), 0.2, 0.16, emission=(0.28, 0.94, 0.64), emission_strength=3.0)

    # 1. Multi-Tiered Floating Octagonal Celestial Dais (ApexPlatformFloor, flat z=0)
    bm_fl = bmesh.new()
    add_cylinder(bm_fl, 20.6, 19.8, 1.4, segs=16, center=(0, 0, -0.70))
    add_cylinder(bm_fl, 17.2, 13.5, 4.2, segs=16, center=(0, 0, -3.50))
    add_cylinder(bm_fl, 12.2, 5.4, 7.6, segs=12, center=(0, 0, -9.20))
    finish_mesh("ApexPlatformFloor", bm_fl, m_obs, parent=root, uv_scale=0.22)

    # Outer carved bevel stone rim & inlaid gilded radial scales + 4-force floor rings
    bm_rim = bmesh.new()
    bm_gld = bmesh.new()
    add_torus(bm_rim, 20.2, 0.72, 48, 10, center=(0, 0, -0.18), squash_z=0.55)
    add_torus(bm_gld, 19.4, 0.20, 64, 8, center=(0, 0, 0.015), squash_z=0.18)
    for r_g in (4.5, 9.2, 14.2):
        add_torus(bm_gld, r_g, 0.14, 64, 8, center=(0, 0, 0.012), squash_z=0.15)
    for i in range(16):
        ang = (i / 16.0) * math.tau
        ca, sa = math.cos(ang), math.sin(ang)
        add_bevel_box(bm_gld, (14.8, 0.16, 0.03), center=(ca * 11.8, sa * 11.8, 0.01), rot=(0, 0, ang))
    finish_mesh("ApexOuterRim", bm_rim, m_stone, parent=root, smooth=True, uv_scale=0.35)
    finish_mesh("ApexFloorGoldInlay", bm_gld, m_gold, parent=root, smooth=True, uv_scale=0.75)

    for cname, cm, cr in [("FloorCalRing_G", m_g, 5.0), ("FloorCalRing_E", m_e, 9.7), ("FloorCalRing_S", m_s, 14.7), ("FloorCalRing_W", m_w, 18.8)]:
        bm_fc = bmesh.new()
        add_torus(bm_fc, cr, 0.075, 64, 6, center=(0, 0, 0.016), squash_z=0.14)
        finish_mesh(cname, bm_fc, cm, parent=root, smooth=True, uv_scale=0.8)

    # 2. StarlightPillars: 12 Soaring Fractured Gothic Cosmic Ribcage Arches + 4 Elemental Obelisks
    pillars_root = make_empty("StarlightPillars", parent=root)
    bm_sp = bmesh.new()
    bm_sg = bmesh.new()
    for i in range(12):
        ang = (i / 12.0) * math.tau
        ca, sa = math.cos(ang), math.sin(ang)
        # Curving broken gothic flying-buttress rib soaring 24m high
        segs = 14
        prev = None
        for s in range(segs + 1):
            t = s / float(segs)
            rr = 20.6 - math.sin(t * math.pi * 0.72) * 5.2 + (t ** 2) * 2.2
            zz = -1.2 + t * 23.5
            radv = Vector((ca, sa, 0))
            tang = Vector((-sa, ca, 0))
            c = Vector((ca * rr, sa * rr, zz))
            w = 0.72 * (1.0 - 0.55 * t)
            d = 1.35 * (1.0 - 0.45 * t)
            ring = [
                bm_sp.verts.new(c - tang * w - radv * d),
                bm_sp.verts.new(c + tang * w - radv * d),
                bm_sp.verts.new(c + tang * w + radv * d),
                bm_sp.verts.new(c - tang * w + radv * d),
            ]
            if prev is not None:
                for j in range(4):
                    jn = (j + 1) % 4
                    bm_sp.faces.new((prev[j], ring[j], ring[jn], prev[jn]))
            prev = ring
        # Gold anchor clasp at rib base
        add_bevel_box(bm_sg, (2.2, 2.8, 1.4), center=(ca * 20.4, sa * 20.4, 0.55), rot=(0, 0, ang), bevel_w=0.10, segs=2)
    finish_mesh("CosmicRibArches", bm_sp, m_stone, parent=pillars_root, smooth=True, uv_scale=0.22)
    finish_mesh("CosmicRibClasps", bm_sg, m_gold, parent=pillars_root, uv_scale=0.6)

    # 4 Floating Elemental Obelisks at diagonal corners
    ob_specs = [("G", m_g, 0.25), ("E", m_e, 0.75), ("S", m_s, 1.25), ("W", m_w, 1.75)]
    for tag, omat, q in ob_specs:
        ang = q * math.pi
        ox, oy = math.cos(ang) * 23.2, math.sin(ang) * 23.2
        bm_ob = bmesh.new()
        bm_og = bmesh.new()
        add_cylinder(bm_ob, 1.45, 0.45, 11.5, 4, center=(ox, oy, 7.8), rot=(0, 0, ang))
        add_cylinder(bm_ob, 0.35, 1.45, 3.6, 4, center=(ox, oy, 0.25), rot=(0, 0, ang))
        add_torus(bm_og, 1.85, 0.14, 24, 8, center=(ox, oy, 6.2))
        add_bevel_box(bm_og, (0.35, 0.35, 7.2), center=(ox - math.cos(ang) * 0.9, oy - math.sin(ang) * 0.9, 6.5), rot=(0, 0, ang))
        finish_mesh(f"ElementalObelisk_{tag}", bm_ob, m_obs, parent=pillars_root, uv_scale=0.35)
        finish_mesh(f"ElementalObeliskGlow_{tag}", bm_og, omat, parent=pillars_root, smooth=True, uv_scale=0.8)

    # 3. GrandUnificationCore & 4 Rotating Filigree Astrolabe Rings (OrbitRingG/E/S/W)
    # Placed at Blender (0, 18.5, 12.2) -> Godot (0, 12.2, -18.5)
    core_root = make_empty("GrandUnificationCore", loc=(0.0, 18.5, 12.2), parent=root)
    bm_cw = bmesh.new()
    ret = bmesh.ops.create_icosphere(bm_cw, subdivisions=3, radius=2.35)
    finish_mesh("GrandCoreSphere", bm_cw, m_core, parent=core_root, smooth=True, uv_scale=0.6)

    ring_defs = [
        ("OrbitRingG", 5.2, 0.22, (0.42, 0.18, 0.0), m_g, m_gold),
        ("OrbitRingE", 7.1, 0.24, (-0.52, 0.38, 0.3), m_e, m_silver),
        ("OrbitRingS", 9.0, 0.26, (0.86, -0.32, -0.4), m_s, m_gold),
        ("OrbitRingW", 10.9, 0.28, (-0.28, -0.68, 0.7), m_w, m_silver),
    ]
    for rname, rr, mr, rrot, rglow, rmetal in ring_defs:
        r_empty = make_empty(rname, loc=(0, 0, 0), rot=rrot, parent=core_root)
        bm_rm = bmesh.new()
        bm_rg = bmesh.new()
        add_torus(bm_rm, rr, mr, 64, 12)
        add_torus(bm_rg, rr - mr * 1.45, mr * 0.42, 64, 8)
        for p in range(12):
            pa = (p / 12.0) * math.tau
            sz = 0.68 if p % 3 == 0 else 0.36
            add_bevel_box(bm_rm, (sz, sz * 1.35, mr * 2.4),
                          center=(math.cos(pa) * rr, math.sin(pa) * rr, 0),
                          rot=(0, 0, pa), bevel_w=0.05, segs=1)
        finish_mesh(rname + "_Metal", bm_rm, rmetal, parent=r_empty, smooth=True, uv_scale=0.6)
        finish_mesh(rname + "_Glow", bm_rg, rglow, parent=r_empty, smooth=True, uv_scale=0.8)

    # 4. Orbiting Shattered Cosmic Masonry Islands in the Abyss Below
    bm_isl = bmesh.new()
    for i in range(18):
        ang = (i / 18.0) * math.tau + 0.18
        rad = 28.0 + (i % 4) * 5.8
        iz = -4.0 + math.sin(i * 1.7) * 8.5
        add_sculpted_rock(bm_isl, 2.2 + (i % 3) * 1.4, 3.4 + (i % 4) * 1.6,
                          center=(math.cos(ang) * rad, math.sin(ang) * rad, iz),
                          seed=700 + i * 11, subdivisions=2, flatness=0.35)
    finish_mesh("FloatingCosmicIslands", bm_isl, m_obs, parent=root, smooth=True, uv_scale=0.2)

    export_glb("apex_arena.glb")


def main():
    build_mine_arena()
    build_bridge_arena()
    build_observatory_arena()
    build_spire_arena()
    build_apex_arena()
    print("=== All 5 High-Detail 3D Arenas Built Successfully ===")


if __name__ == "__main__":
    main()
