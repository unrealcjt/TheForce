"""Generate 4 high-frequency 512x512 RGBA VFX textures for TheForce Next-Gen VFX v4.0:
  1. vfx_fbm_cloud.png       (R=billowy smoke fBM, G=ridged plasma veins, B=crackle erosion, A=soft cloud)
  2. vfx_voronoi_energy.png  (R=fluid caustics, G=cracked scorch fissures, B=electric filaments, A=cell depth)
  3. vfx_slash_brush.png     (R=torn kinetic swipe, G=razor blade-edge line, B=trailing spark flecks, A=smoke wake)
  4. vfx_lightning_sheet.png (R=white-hot jagged core, G=inner plasma arc, B=branching forks + corona, A=alpha)

Run via:
  blender --background --python tools/blender/generate_vfx_textures.py
"""
import os
import math
import numpy as np
import bpy

OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "assets", "textures", "vfx"))
os.makedirs(OUT_DIR, exist_ok=True)
SIZE = 512


def _tile_noise(size: int, period: int, seed: int) -> np.ndarray:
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
    sy = fy * fy * fy * (fy * (fy * 6.0 - 15.0) + 10.0)
    sx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
    c00 = grid[np.ix_(y0, x0)]
    c10 = grid[np.ix_(y0, x1)]
    c01 = grid[np.ix_(y1, x0)]
    c11 = grid[np.ix_(y1, x1)]
    top = c00 * (1.0 - sx[None, :]) + c10 * sx[None, :]
    bot = c01 * (1.0 - sx[None, :]) + c11 * sx[None, :]
    return (top * (1.0 - sy[:, None]) + bot * sy[:, None]).astype(np.float32)


def fbm(size: int, period: int = 6, octaves: int = 5, pers: float = 0.52, seed: int = 11) -> np.ndarray:
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    p = period
    for i in range(octaves):
        acc += amp * _tile_noise(size, min(p, size // 2), seed + i * 73)
        norm += amp
        amp *= pers
        p *= 2
    return acc / max(norm, 1e-6)


def ridged_fbm(size: int, period: int = 6, octaves: int = 5, pers: float = 0.52, seed: int = 51) -> np.ndarray:
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    p = period
    for i in range(octaves):
        n = _tile_noise(size, min(p, size // 2), seed + i * 89)
        ridge = 1.0 - np.abs(n * 2.0 - 1.0)
        acc += amp * (ridge * ridge)
        norm += amp
        amp *= pers
        p *= 2
    return acc / max(norm, 1e-6)


def voronoi(size: int, cells: int = 10, jitter: float = 0.88, seed: int = 101):
    rng = np.random.default_rng(seed)
    pts_x = (np.arange(cells)[None, :] + 0.5 + (rng.random((cells, cells)) - 0.5) * jitter).astype(np.float32)
    pts_y = (np.arange(cells)[:, None] + 0.5 + (rng.random((cells, cells)) - 0.5) * jitter).astype(np.float32)
    gy, gx = np.mgrid[0:size, 0:size].astype(np.float32) * (float(cells) / float(size))
    cy = np.floor(gy).astype(np.int32)
    cx = np.floor(gx).astype(np.int32)
    d1 = np.full((size, size), 1e9, dtype=np.float32)
    d2 = np.full((size, size), 1e9, dtype=np.float32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ny = (cy + dy) % cells
            nx = (cx + dx) % cells
            px = pts_x[ny, nx] + (cx + dx - nx)
            py = pts_y[ny, nx] + (cy + dy - ny)
            dist = np.sqrt((gx - px) ** 2 + (gy - py) ** 2)
            m1 = dist < d1
            d2 = np.where(m1, d1, np.minimum(d2, dist))
            d1 = np.where(m1, dist, d1)
    edge = np.clip(d2 - d1, 0.0, 1.0)
    return np.clip(d1, 0.0, 1.0), edge


def save_rgba(filename: str, rgba: np.ndarray) -> None:
    h, w, _ = rgba.shape
    flipped = np.flipud(np.clip(rgba, 0.0, 1.0).astype(np.float32))
    img = bpy.data.images.new(name=filename, width=w, height=h, alpha=True, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(flipped.ravel())
    out_p = os.path.join(OUT_DIR, filename)
    img.filepath_raw = out_p
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    print(f"  [VFX TEX] Saved {filename} ({w}x{h} RGBA)")


def gen_fbm_cloud():
    billow = fbm(SIZE, 6, 5, 0.54, 11)
    # Domain-warped ridged plasma veins
    w_x = (fbm(SIZE, 8, 3, 0.5, 19) - 0.5) * 42.0
    w_y = (fbm(SIZE, 8, 3, 0.5, 23) - 0.5) * 42.0
    ridge = ridged_fbm(SIZE, 6, 5, 0.52, 29)
    yy, xx = np.mgrid[0:SIZE, 0:SIZE]
    wy = (yy + w_y.astype(np.int32)) % SIZE
    wx = (xx + w_x.astype(np.int32)) % SIZE
    warped_ridge = ridge[wy, wx]

    crackle = fbm(SIZE, 24, 4, 0.58, 37)
    # Radial soft puff alpha in A for volumetric smoke billboards
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE) * 2.0 - 1.0
    r = np.sqrt(x * x + y * y)
    puff = np.clip((1.0 - np.clip(r, 0.0, 1.0)) * (0.45 + 0.85 * billow), 0.0, 1.0)
    puff = np.power(puff, 1.15) * np.clip((0.96 - r) / 0.35, 0.0, 1.0)

    rgba = np.stack([billow, warped_ridge, crackle, puff], axis=-1)
    save_rgba("vfx_fbm_cloud.png", rgba)


def gen_voronoi_energy():
    d1_a, edge_a = voronoi(SIZE, cells=9, jitter=0.86, seed=101)
    d1_b, edge_b = voronoi(SIZE, cells=18, jitter=0.90, seed=109)
    n_warp = fbm(SIZE, 8, 4, 0.52, 113)

    # R: luminous fluid caustics web
    caustics = np.power(1.0 - np.clip(edge_a * 2.2, 0.0, 1.0), 3.0) * 0.72 + np.power(1.0 - np.clip(edge_b * 2.6, 0.0, 1.0), 3.5) * 0.38
    caustics = np.clip(caustics, 0.0, 1.0)

    # G: sharp jagged scorched-earth ground fissures (for heavy slams / magic circles!)
    fissure_main = np.exp(-edge_a * 26.0)
    fissure_sub = np.exp(-edge_b * 34.0) * (0.35 + 0.65 * n_warp)
    fissures = np.clip(fissure_main + fissure_sub * 0.68, 0.0, 1.0)

    # B: fine electric filament web
    filaments = np.clip(np.exp(-edge_b * 42.0) * 1.15 + np.exp(-edge_a * 16.0) * 0.45, 0.0, 1.0)

    # A: smooth cell depth variation
    depth = np.clip(1.0 - d1_a * 0.85, 0.0, 1.0) * 0.7 + n_warp * 0.3

    rgba = np.stack([caustics, fissures, filaments, depth], axis=-1)
    save_rgba("vfx_voronoi_energy.png", rgba)


def gen_slash_brush():
    """Painterly-realistic kinetic torn blade wake texture (U = along arc 0..1, V = inner->outer edge 0..1)."""
    v_grid, u_grid = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    # Stretched horizontal kinetic wind fibers (low freq in U, high freq in V)
    n_fib1 = _tile_noise(SIZE, 8, 201)
    n_fib2 = _tile_noise(SIZE, 48, 202)
    n_fine = fbm(SIZE, 16, 4, 0.55, 203)
    # Create directional speed-streaks by warping along V
    streak_wave = np.sin((v_grid * 38.0 + n_fib1 * 4.2 + u_grid * 2.5) * math.pi * 2.0) * 0.5 + 0.5
    streaks = streak_wave * 0.55 + n_fib2 * 0.25 + n_fine * 0.20

    # Taper envelope along U (0 = tail, 1 = leading blade head)
    u_env = np.clip(u_grid / 0.22, 0.0, 1.0) * np.clip((1.0 - u_grid) / 0.08, 0.0, 1.0)
    # Organic torn trailing decay along V (strongest near outer blade v ~ 0.82, feathery inner tail toward v=0.1)
    v_peak = 0.82 + (n_fib1 - 0.5) * 0.08
    v_outer_cut = np.clip((0.97 - v_grid) / 0.14, 0.0, 1.0)
    v_inner_tail = np.clip((v_grid - (0.14 + (1.0 - u_grid) * 0.30 + (1.0 - streaks) * 0.28)) / 0.42, 0.0, 1.0)

    # R: torn kinetic plasma swipe body
    swipe = np.clip(v_outer_cut * v_inner_tail * (0.45 + 0.85 * streaks) * u_env, 0.0, 1.0)

    # G: razor-sharp leading incandescent blade edge
    edge_dist = np.abs(v_grid - (0.85 + (n_fib1 - 0.5) * 0.035))
    razor = np.exp(-edge_dist * edge_dist * 420.0) * np.clip((u_grid - 0.18) / 0.45, 0.0, 1.0) * np.clip((1.0 - u_grid) / 0.06, 0.0, 1.0)
    razor = np.clip(razor * (0.75 + 0.45 * streaks), 0.0, 1.0)

    # B: scattered trailing ember/spark flecks
    fleck_n = _tile_noise(SIZE, 96, 209)
    flecks = np.clip((fleck_n - 0.80) / 0.16, 0.0, 1.0) * np.clip(v_outer_cut * np.clip(v_grid / 0.35, 0.0, 1.0) * u_env, 0.0, 1.0)

    # A: wispy dark smoke wake backing (broader & softer than bright plasma)
    smoke_v = np.clip((0.99 - v_grid) / 0.12, 0.0, 1.0) * np.clip((v_grid - 0.06) / 0.48, 0.0, 1.0)
    smoke_wake = np.clip(smoke_v * (0.35 + 0.75 * n_fine) * np.clip(u_grid / 0.16, 0.0, 1.0) * np.clip((1.0 - u_grid) / 0.05, 0.0, 1.0), 0.0, 1.0)

    rgba = np.stack([swipe, razor, flecks, smoke_wake], axis=-1)
    save_rgba("vfx_slash_brush.png", rgba)


def _draw_bolt_segments(dist_field: np.ndarray, pts, weight: float = 1.0):
    """Updates minimum weighted distance to polyline segments on 512x512 grid."""
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    for i in range(len(pts) - 1):
        x0, y0 = pts[i]
        x1, y1 = pts[i + 1]
        dx, dy = x1 - x0, y1 - y0
        l2 = dx * dx + dy * dy + 1e-8
        t = np.clip(((xx - x0) * dx + (yy - y0) * dy) / l2, 0.0, 1.0)
        px = x0 + t * dx
        py = y0 + t * dy
        d = np.sqrt((xx - px) ** 2 + (yy - py) ** 2) / weight
        np.minimum(dist_field, d, out=dist_field)


def _jagged_polyline(p0, p1, steps: int, jitter: float, rng):
    pts = [p0]
    for i in range(1, steps):
        t = float(i) / float(steps)
        env = math.sin(t * math.pi)
        jx = rng.uniform(-jitter, jitter) * env
        jy = rng.uniform(-jitter * 0.25, jitter * 0.25) * env
        pts.append((p0[0] + (p1[0] - p0[0]) * t + jx, p0[1] + (p1[1] - p0[1]) * t + jy))
    pts.append(p1)
    return pts


def gen_lightning_sheet():
    """High-voltage branching forked lightning plasma sheet (U=width 0..1, V=top->ground 0..1)."""
    rng = np.random.default_rng(307)
    d_main = np.full((SIZE, SIZE), 10.0, dtype=np.float32)
    d_fork = np.full((SIZE, SIZE), 10.0, dtype=np.float32)

    # Main jagged plasma trunk from top (0.5, 0.02) to ground (0.5, 0.98)
    trunk = _jagged_polyline((0.50, 0.01), (0.50, 0.99), steps=22, jitter=0.075, rng=rng)
    _draw_bolt_segments(d_main, trunk, weight=1.0)

    # Secondary interwoven arc around trunk
    arc2 = _jagged_polyline((0.49, 0.04), (0.51, 0.96), steps=18, jitter=0.095, rng=rng)
    _draw_bolt_segments(d_fork, arc2, weight=0.62)

    # 7 crooked branching forks splitting off trunk
    for idx in (4, 6, 9, 11, 14, 16, 18):
        bx, by = trunk[idx]
        side = -1.0 if idx % 2 == 0 else 1.0
        end_x = np.clip(bx + side * rng.uniform(0.14, 0.34), 0.04, 0.96)
        end_y = np.clip(by + rng.uniform(0.10, 0.24), 0.04, 0.96)
        branch = _jagged_polyline((bx, by), (float(end_x), float(end_y)), steps=9, jitter=0.042, rng=rng)
        _draw_bolt_segments(d_fork, branch, weight=0.58)
        # Sub-twig off branch
        mx, my = branch[4]
        sub_end = (float(np.clip(mx + side * rng.uniform(0.06, 0.14), 0.03, 0.97)), float(np.clip(my + rng.uniform(0.06, 0.12), 0.03, 0.97)))
        twig = _jagged_polyline((mx, my), sub_end, steps=5, jitter=0.022, rng=rng)
        _draw_bolt_segments(d_fork, twig, weight=0.38)

    # Crisp HDR plasma layers
    core = np.clip(np.exp(-d_main * 115.0) + np.exp(-d_fork * 140.0) * 0.72, 0.0, 1.0)
    inner = np.clip(np.exp(-d_main * 34.0) + np.exp(-d_fork * 48.0) * 0.78, 0.0, 1.0)
    corona = np.clip(np.exp(-d_main * 11.0) * 0.85 + np.exp(-d_fork * 16.0) * 0.55, 0.0, 1.0)
    # Soft fade at horizontal borders u=0/1 so quads never show hard vertical edges
    _, u_grid = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE)
    u_fade = np.clip(u_grid / 0.08, 0.0, 1.0) * np.clip((1.0 - u_grid) / 0.08, 0.0, 1.0)
    alpha = np.clip((core + inner * 0.85 + corona * 0.45) * u_fade, 0.0, 1.0)

    rgba = np.stack([core * u_fade, inner * u_fade, corona * u_fade, alpha], axis=-1)
    save_rgba("vfx_lightning_sheet.png", rgba)


def main():
    print(f"=== Generating 4x 512px Multi-Channel VFX Textures -> {OUT_DIR} ===")
    gen_fbm_cloud()
    gen_voronoi_energy()
    gen_slash_brush()
    gen_lightning_sheet()
    print("=== VFX Texture Suite Complete ===")


if __name__ == "__main__":
    main()
