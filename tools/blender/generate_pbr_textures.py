"""Generate 9 seamless 1024x1024 PBR texture sets (27 PNGs: albedo, normal, orm)
for TheForce dark-fantasy 3D arenas and characters using Blender 5.1.2 bundled Python + NumPy.

Run via:
  blender --background --python tools/blender/generate_pbr_textures.py
"""
import os
import sys
import math
import numpy as np
import bpy

OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "assets", "textures", "pbr"))
os.makedirs(OUT_DIR, exist_ok=True)
SIZE = 1024


def _tileable_value_noise(size: int, period: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    grid = rng.random((period, period), dtype=np.float32)
    ys = np.linspace(0.0, float(period), size, endpoint=False, dtype=np.float32)
    xs = np.linspace(0.0, float(period), size, endpoint=False, dtype=np.float32)
    y0 = np.floor(ys).astype(np.int32) % period
    x0 = np.floor(xs).astype(np.int32) % period
    y1 = (y0 + 1) % period
    x1 = (x0 + 1) % period
    fy = ys - np.floor(ys)
    fx = xs - np.floor(xs)
    # Quintic smoothstep
    sy = fy * fy * fy * (fy * (fy * 6.0 - 15.0) + 10.0)
    sx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)

    c00 = grid[np.ix_(y0, x0)]
    c10 = grid[np.ix_(y0, x1)]
    c01 = grid[np.ix_(y1, x0)]
    c11 = grid[np.ix_(y1, x1)]
    top = c00 * (1.0 - sx[None, :]) + c10 * sx[None, :]
    bot = c01 * (1.0 - sx[None, :]) + c11 * sx[None, :]
    return (top * (1.0 - sy[:, None]) + bot * sy[:, None]).astype(np.float32)


def fbm(size: int, base_period: int = 8, octaves: int = 5, persistence: float = 0.5, seed: int = 42) -> np.ndarray:
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    p = base_period
    for i in range(octaves):
        acc += amp * _tileable_value_noise(size, min(p, size // 2), seed + i * 97)
        norm += amp
        amp *= persistence
        p *= 2
    return acc / max(norm, 1e-6)


def voronoi_tileable(size: int, cells: int = 12, jitter: float = 0.85, seed: int = 101):
    """Returns (f1, edge_dist, cell_id_norm) tileable Voronoi fields."""
    rng = np.random.default_rng(seed)
    pts_x = (np.arange(cells)[None, :] + 0.5 + (rng.random((cells, cells)) - 0.5) * jitter).astype(np.float32)
    pts_y = (np.arange(cells)[:, None] + 0.5 + (rng.random((cells, cells)) - 0.5) * jitter).astype(np.float32)
    cell_vals = rng.random((cells, cells)).astype(np.float32)

    gy, gx = np.mgrid[0:size, 0:size].astype(np.float32) * (float(cells) / float(size))
    cy = np.floor(gy).astype(np.int32)
    cx = np.floor(gx).astype(np.int32)

    d1 = np.full((size, size), 1e9, dtype=np.float32)
    d2 = np.full((size, size), 1e9, dtype=np.float32)
    cid = np.zeros((size, size), dtype=np.float32)

    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ny = (cy + dy) % cells
            nx = (cx + dx) % cells
            px = pts_x[ny, nx] + (cy + dy - ny) * 0.0 + (cx + dx - nx)
            py = pts_y[ny, nx] + (cy + dy - ny)
            dist = np.sqrt((gx - px) ** 2 + (gy - py) ** 2)
            m1 = dist < d1
            d2 = np.where(m1, d1, np.minimum(d2, dist))
            d1 = np.where(m1, dist, d1)
            cid = np.where(m1, cell_vals[ny, nx], cid)

    edge = np.clip(d2 - d1, 0.0, 1.0)
    return np.clip(d1, 0.0, 1.0), edge, cid


def height_to_normal(height: np.ndarray, strength: float = 4.0) -> np.ndarray:
    """OpenGL tangent-space normal map (+X right, +Y up, +Z out) as RGB float32 [0..1]."""
    h = height.astype(np.float32)
    # Periodic Sobel-like gradient
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5
    nx = -dx * strength
    ny = dy * strength  # image y goes down in array row index; Blender save flips appropriately
    nz = np.ones_like(h, dtype=np.float32)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    nx *= inv_len
    ny *= inv_len
    nz *= inv_len
    rgb = np.stack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def save_png(path: str, rgb: np.ndarray) -> None:
    """Save HxWx3 float32 [0..1] array to PNG via Blender image writer."""
    h, w, _ = rgb.shape
    # Blender stores bottom-to-top RGBA flat float buffer
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    rgba_flipped = np.flipud(rgba)

    img = bpy.data.images.new(name=os.path.basename(path), width=w, height=h, alpha=False, float_buffer=False)
    img.colorspace_settings.name = "Non-Color" if ("_normal" in path or "_orm" in path) else "sRGB"
    img.pixels.foreach_set(rgba_flipped.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def save_set(name: str, albedo: np.ndarray, height: np.ndarray, ao: np.ndarray, rough: np.ndarray, metal: np.ndarray, normal_strength: float = 4.5) -> None:
    normal = height_to_normal(height, strength=normal_strength)
    orm = np.stack([np.clip(ao, 0.0, 1.0), np.clip(rough, 0.0, 1.0), np.clip(metal, 0.0, 1.0)], axis=-1)
    save_png(os.path.join(OUT_DIR, f"{name}_albedo.png"), albedo)
    save_png(os.path.join(OUT_DIR, f"{name}_normal.png"), normal)
    save_png(os.path.join(OUT_DIR, f"{name}_orm.png"), orm)
    print(f"  [PBR] Saved {name} (albedo/normal/orm 1024x1024)")


def gen_stone_slate():
    """Carved dark gothic slate ashlar blocks with mortar joints & stratified rock grain."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    rows = 8
    cols = 4
    row_idx = np.floor(y * rows).astype(np.int32)
    x_shift = np.where((row_idx % 2) == 1, 0.5 / cols, 0.0)
    xs = (x + x_shift) % 1.0
    col_idx = np.floor(xs * cols).astype(np.int32)

    fy = (y * rows) % 1.0
    fx = (xs * cols) % 1.0

    # Organic mortar edge wobble
    wob = (fbm(SIZE, 16, 3, 0.5, 11) - 0.5) * 0.025
    dy_edge = np.minimum(fy, 1.0 - fy) + wob
    dx_edge = np.minimum(fx, 1.0 - fx) + wob * 0.6
    edge = np.minimum(dy_edge * 1.0, dx_edge * 0.55)
    mortar = np.clip((edge - 0.018) / 0.032, 0.0, 1.0)
    # Bevel crown
    bevel = np.power(mortar, 0.65)

    # Per-block value variation
    rng = np.random.default_rng(101)
    block_tone = rng.uniform(0.84, 1.16, size=(rows, cols)).astype(np.float32)
    bt = block_tone[row_idx % rows, col_idx % cols]

    # Layered slate grain
    n_macro = fbm(SIZE, 8, 5, 0.55, 12)
    n_strata = fbm(SIZE, 32, 4, 0.52, 13)
    # Slight horizontal cleavage feel
    strata = np.sin((y * 48.0 + n_macro * 4.5) * math.pi * 2.0) * 0.5 + 0.5
    grain = n_macro * 0.55 + n_strata * 0.30 + strata * 0.15

    height = bevel * (0.65 + 0.35 * grain) * (0.90 + 0.10 * bt)
    ao = 0.28 + 0.72 * np.power(mortar, 0.55) * (0.78 + 0.22 * n_macro)
    rough = np.where(mortar < 0.3, 0.88, 0.52 + 0.30 * (1.0 - grain) + (bt - 1.0) * 0.25)
    metal = np.full((SIZE, SIZE), 0.02, dtype=np.float32)

    base = np.stack([
        0.24 * bt * (0.76 + 0.38 * grain),
        0.26 * bt * (0.76 + 0.38 * grain),
        0.31 * bt * (0.78 + 0.36 * grain),
    ], axis=-1)
    mortar_col = np.array([0.09, 0.10, 0.12], dtype=np.float32)
    albedo = base * mortar[:, :, None] + mortar_col * (1.0 - mortar[:, :, None])
    save_set("stone_slate", albedo, height, ao, rough, metal, normal_strength=6.5)


def gen_cobble_wet():
    """Weathered gothic bridge cobblestones with damp crevices & worn highlights."""
    d1, edge, cid = voronoi_tileable(SIZE, cells=14, jitter=0.68, seed=201)
    n_micro = fbm(SIZE, 24, 4, 0.52, 202)
    n_macro = fbm(SIZE, 6, 4, 0.55, 203)

    stone_mask = np.clip((edge - 0.045) / 0.095, 0.0, 1.0)
    dome = np.sqrt(np.clip(1.0 - np.power(d1 * 1.15, 2.0), 0.0, 1.0))
    height = stone_mask * (0.50 + 0.38 * dome + 0.12 * n_micro)

    ao = 0.22 + 0.78 * np.power(stone_mask, 0.65)
    # Damp crevices have darker color and lower roughness (wetness!), stone crowns slightly worn sheen
    wet_puddle = np.clip((0.46 - n_macro) * 3.5, 0.0, 1.0)
    rough = np.where(stone_mask < 0.25, 0.24 + 0.38 * (1.0 - wet_puddle), 0.36 + 0.34 * (1.0 - dome) - 0.16 * wet_puddle)
    metal = np.full((SIZE, SIZE), 0.03, dtype=np.float32)

    tone = 0.78 + 0.38 * cid
    albedo = np.stack([
        (0.24 * tone * (0.78 + 0.30 * n_micro)) * stone_mask + 0.07 * (1.0 - stone_mask),
        (0.26 * tone * (0.78 + 0.30 * n_micro)) * stone_mask + 0.085 * (1.0 - stone_mask),
        (0.30 * tone * (0.80 + 0.28 * n_micro)) * stone_mask + 0.10 * (1.0 - stone_mask),
    ], axis=-1)
    albedo *= (1.0 - 0.28 * wet_puddle[:, :, None])
    save_set("cobble_wet", albedo, height, ao, rough, metal, normal_strength=7.2)


def gen_mud_rock():
    """Rain-churned mine clearing earth with embedded slate pebbles & glossy mud tracks."""
    n_macro = fbm(SIZE, 6, 5, 0.55, 301)
    n_mid = fbm(SIZE, 16, 4, 0.54, 302)
    _, edge, cid = voronoi_tileable(SIZE, cells=22, jitter=0.92, seed=303)
    pebbles = np.clip((edge - 0.08) / 0.14, 0.0, 1.0) * (cid > 0.58).astype(np.float32)

    height = n_macro * 0.48 + n_mid * 0.27 + pebbles * 0.25
    ao = 0.42 + 0.58 * np.clip(height * 1.15, 0.0, 1.0)

    # Low areas are glossy rain mud
    wetness = np.clip((0.52 - n_macro) * 3.2, 0.0, 1.0)
    rough = 0.78 - 0.56 * wetness - 0.12 * pebbles
    metal = np.full((SIZE, SIZE), 0.02, dtype=np.float32)

    mud_col = np.stack([
        0.18 + 0.12 * n_mid - 0.05 * wetness,
        0.16 + 0.11 * n_mid - 0.04 * wetness,
        0.15 + 0.10 * n_mid - 0.02 * wetness,
    ], axis=-1)
    rock_col = np.stack([
        0.27 * (0.85 + 0.3 * cid),
        0.28 * (0.85 + 0.3 * cid),
        0.32 * (0.85 + 0.3 * cid),
    ], axis=-1)
    albedo = mud_col * (1.0 - pebbles[:, :, None]) + rock_col * pebbles[:, :, None]
    save_set("mud_rock", albedo, height, ao, rough, metal, normal_strength=6.0)


def gen_dark_marble():
    """Nocturnal indigo-black polished observatory marble with luminous silver-gold veins."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    warp1 = fbm(SIZE, 6, 5, 0.55, 401)
    warp2 = fbm(SIZE, 12, 4, 0.52, 402)
    fine = fbm(SIZE, 32, 3, 0.5, 403)

    # Distorted marble veins
    v1 = np.abs(np.sin((x * 3.0 + y * 2.0 + warp1 * 2.8) * math.pi * 2.0))
    vein_main = np.power(1.0 - np.clip(v1, 0.0, 1.0), 14.0)
    v2 = np.abs(np.sin((x * 5.0 - y * 4.0 + warp2 * 3.4) * math.pi * 2.0))
    vein_fine = np.power(1.0 - np.clip(v2, 0.0, 1.0), 22.0) * 0.65

    # Subtle tile grid seams (4x4 slabs)
    gx = np.minimum((x * 4.0) % 1.0, 1.0 - ((x * 4.0) % 1.0))
    gy = np.minimum((y * 4.0) % 1.0, 1.0 - ((y * 4.0) % 1.0))
    seam = np.clip((np.minimum(gx, gy) - 0.004) / 0.009, 0.0, 1.0)

    height = seam * (0.82 + 0.08 * fine - 0.06 * vein_main)
    ao = 0.50 + 0.50 * seam
    rough = 0.16 + 0.12 * fine + 0.18 * vein_main + (1.0 - seam) * 0.45
    metal = np.clip(0.04 + 0.42 * vein_fine, 0.0, 1.0)

    base = np.stack([
        0.10 + 0.05 * warp1 + 0.36 * vein_main + 0.48 * vein_fine,
        0.11 + 0.06 * warp1 + 0.34 * vein_main + 0.40 * vein_fine,
        0.17 + 0.08 * warp1 + 0.40 * vein_main + 0.24 * vein_fine,
    ], axis=-1) * (0.45 + 0.55 * seam[:, :, None])
    save_set("dark_marble", base, height, ao, rough, metal, normal_strength=3.0)


def gen_obsidian_etched():
    """Volcanic mirror-dark obsidian with precision geometric alchemical micro-etching."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    n1 = fbm(SIZE, 8, 5, 0.52, 501)
    n2 = fbm(SIZE, 24, 3, 0.5, 502)

    # Geometric etched lines (octagonal / grid alchemical traces)
    grid_x = np.abs(((x * 8.0) % 1.0) - 0.5)
    grid_y = np.abs(((y * 8.0) % 1.0) - 0.5)
    diag1 = np.abs((((x + y) * 4.0) % 1.0) - 0.5)
    diag2 = np.abs((((x - y) * 4.0) % 1.0) - 0.5)
    line_g = ((grid_x < 0.012) | (grid_y < 0.012)).astype(np.float32)
    line_d = ((diag1 < 0.008) | (diag2 < 0.008)).astype(np.float32) * (n1 > 0.45).astype(np.float32)
    etch = np.clip(line_g + line_d * 0.75, 0.0, 1.0)

    # Conchoidal glassy fracture sheen
    ripples = np.sin((n1 * 9.0 + x * 2.0) * math.pi * 2.0) * 0.5 + 0.5
    height = 0.75 + 0.15 * ripples + 0.10 * n2 - 0.45 * etch
    ao = 1.0 - 0.55 * etch
    rough = 0.11 + 0.09 * n2 + 0.14 * etch
    metal = 0.08 + 0.78 * etch

    albedo = np.stack([
        0.075 + 0.03 * ripples + 0.42 * etch,
        0.085 + 0.035 * ripples + 0.34 * etch,
        0.125 + 0.05 * ripples + 0.18 * etch,
    ], axis=-1)
    save_set("obsidian_etched", albedo, height, ao, rough, metal, normal_strength=4.2)


def gen_rusted_iron():
    """Riveted iron beams & plates with oxidized rust patches vs worn bare steel."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    n_rust = fbm(SIZE, 8, 5, 0.56, 601)
    n_pit = fbm(SIZE, 32, 4, 0.55, 602)

    # Plate seams (2x4 iron plates)
    px = np.minimum((x * 2.0) % 1.0, 1.0 - ((x * 2.0) % 1.0))
    py = np.minimum((y * 4.0) % 1.0, 1.0 - ((y * 4.0) % 1.0))
    seam = np.clip((np.minimum(px, py * 0.5) - 0.006) / 0.012, 0.0, 1.0)

    # Rivets along edges
    rx = ((x * 16.0) % 1.0) - 0.5
    ry = ((y * 16.0) % 1.0) - 0.5
    rdist = np.sqrt(rx * rx + ry * ry)
    near_edge = ((px > 0.03) & (px < 0.09)) | ((py > 0.05) & (py < 0.14))
    rivet = np.where(near_edge, np.clip(1.0 - rdist / 0.28, 0.0, 1.0), 0.0)

    rust_mask = np.clip((n_rust + n_pit * 0.35 - 0.54) * 4.2, 0.0, 1.0)
    height = seam * (0.55 + 0.18 * n_pit - 0.14 * rust_mask) + rivet * 0.32
    ao = (0.35 + 0.65 * seam) * (1.0 - 0.25 * rust_mask)
    rough = np.clip(0.32 + 0.52 * rust_mask + 0.12 * n_pit - 0.14 * rivet, 0.18, 0.94)
    metal = np.clip(0.88 * (1.0 - rust_mask * 0.85) + 0.08 * rivet, 0.08, 0.96)

    iron_col = np.stack([
        0.24 + 0.10 * n_pit,
        0.25 + 0.10 * n_pit,
        0.28 + 0.11 * n_pit,
    ], axis=-1)
    rust_col = np.stack([
        0.34 + 0.14 * n_pit,
        0.16 + 0.07 * n_pit,
        0.09 + 0.04 * n_pit,
    ], axis=-1)
    albedo = (iron_col * (1.0 - rust_mask[:, :, None]) + rust_col * rust_mask[:, :, None]) * (0.45 + 0.55 * seam[:, :, None])
    save_set("rusted_iron", albedo, height, ao, rough, metal, normal_strength=5.8)


def gen_weathered_wood():
    """Rain-darkened mine timber planks with deep woodgrain fibers & gaps."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    planks = 6
    p_idx = np.floor(x * planks).astype(np.int32)
    fx = (x * planks) % 1.0
    gap = np.clip((np.minimum(fx, 1.0 - fx) - 0.015) / 0.025, 0.0, 1.0)

    rng = np.random.default_rng(701)
    ptone = rng.uniform(0.80, 1.18, size=planks).astype(np.float32)[p_idx % planks]

    # Stretched vertical grain (high freq in X, low freq in Y)
    n_warp = fbm(SIZE, 6, 4, 0.5, 702)
    grain_x = _tileable_value_noise(SIZE, 96, 703)
    grain_y = _tileable_value_noise(SIZE, 12, 704)
    fibers = np.sin((x * 68.0 + n_warp * 5.2 + ptone * 3.0) * math.pi * 2.0) * 0.5 + 0.5
    grain = fibers * 0.45 + grain_x * 0.35 + grain_y * 0.20

    height = gap * (0.55 + 0.45 * grain)
    ao = 0.25 + 0.75 * np.power(gap, 0.6) * (0.75 + 0.25 * grain)
    rough = 0.56 + 0.30 * (1.0 - grain) + (1.0 - gap) * 0.25
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)

    albedo = np.stack([
        0.24 * ptone * (0.70 + 0.42 * grain),
        0.17 * ptone * (0.70 + 0.42 * grain),
        0.12 * ptone * (0.72 + 0.38 * grain),
    ], axis=-1) * (0.25 + 0.75 * gap[:, :, None])
    save_set("weathered_wood", albedo, height, ao, rough, metal, normal_strength=6.2)


def gen_forged_metal():
    """Brushed forged armor steel & gilded brass micro-scratches & subtle hammer peening."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    n_macro = fbm(SIZE, 8, 4, 0.52, 801)
    # Brushed streaks
    streak = _tileable_value_noise(SIZE, 128, 802) * 0.5 + np.sin((y * 140.0 + n_macro * 4.0) * math.pi * 2.0) * 0.25 + 0.25
    d1, _, _ = voronoi_tileable(SIZE, cells=18, jitter=0.85, seed=803)
    peen = 1.0 - np.clip(d1, 0.0, 1.0)

    height = 0.55 + 0.22 * peen + 0.23 * streak
    ao = 0.82 + 0.18 * peen
    rough = np.clip(0.20 + 0.16 * (1.0 - streak) + 0.08 * n_macro, 0.14, 0.46)
    metal = np.full((SIZE, SIZE), 0.94, dtype=np.float32)

    # Neutral bright grey-silver albedo so shader tint multiplies cleanly for steel/silver/gold/bronze
    v = 0.74 + 0.18 * streak + 0.08 * peen
    albedo = np.stack([v, v, v * 1.02], axis=-1)
    save_set("forged_metal", albedo, height, ao, rough, metal, normal_strength=2.6)


def gen_cloth_weave():
    """Heavy dark-fantasy cloak & velvet weave normal + fold variation."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    # Diagonal twill weave
    freq = 96.0
    warp = np.sin((x * freq) * math.pi * 2.0) * 0.5 + 0.5
    weft = np.sin((y * freq) * math.pi * 2.0) * 0.5 + 0.5
    twill = np.sin(((x + y) * freq * 0.5) * math.pi * 2.0) * 0.5 + 0.5
    weave = warp * 0.35 + weft * 0.35 + twill * 0.30

    folds = fbm(SIZE, 6, 4, 0.52, 901)
    height = 0.45 + 0.30 * folds + 0.25 * weave
    ao = 0.65 + 0.35 * (0.5 * folds + 0.5 * weave)
    rough = np.clip(0.76 + 0.14 * (1.0 - weave) + 0.06 * (1.0 - folds), 0.68, 0.95)
    metal = np.zeros((SIZE, SIZE), dtype=np.float32)

    # Neutral light fabric value so character shader albedo tint controls cloak color
    v = 0.78 + 0.14 * weave + 0.08 * folds
    albedo = np.stack([v, v, v], axis=-1)
    save_set("cloth_weave", albedo, height, ao, rough, metal, normal_strength=3.4)


def main():
    print(f"=== Generating 9x 1024px Seamless PBR Texture Sets -> {OUT_DIR} ===")
    gen_stone_slate()
    gen_cobble_wet()
    gen_mud_rock()
    gen_dark_marble()
    gen_obsidian_etched()
    gen_rusted_iron()
    gen_weathered_wood()
    gen_forged_metal()
    gen_cloth_weave()
    print("=== PBR Texture Generation Complete (27 PNG files) ===")


if __name__ == "__main__":
    main()
