"""Pure Python 3 stdlib analytic SDF rasterizer + PNG/ICO encoder for QuizRadar v7.1.

Zero external pip dependencies. Renders deterministic 4x-supersampled anti-aliased
Calendar-Radar Squircle icons synchronized with `assets/brand/mark_master.svg`.
"""

from __future__ import annotations

import math
import struct
import zlib

# Restored v5 Royal Cobalt Calendar-Radar palette (RGB 0..255)
C_BG_TOP = (30, 58, 138)         # #1E3A8A
C_BG_MID = (29, 78, 216)         # #1D4ED8
C_BG_BOT = (37, 99, 235)         # #2563EB
C_DARK_HALO = (15, 23, 42)       # #0F172A
C_WHITE = (255, 255, 255)        # #FFFFFF
C_SWEEP = (96, 165, 250)         # #60A5FA
C_GOLD = (250, 204, 21)          # #FACC15
C_EMERALD = (52, 211, 153)       # #34D399
C_CORAL = (248, 113, 113)        # #F87171
C_SKY = (147, 197, 253)          # #93C5FD


def _clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def _blend(
    dst: tuple[float, float, float, float],
    rgb: tuple[int, int, int],
    alpha: float,
) -> tuple[float, float, float, float]:
    if alpha <= 0.0:
        return dst
    a = _clamp(alpha)
    sr, sg, sb = rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0
    dr, dg, db, da = dst
    out_a = a + da * (1.0 - a)
    if out_a <= 1e-6:
        return (0.0, 0.0, 0.0, 0.0)
    r = (sr * a + dr * da * (1.0 - a)) / out_a
    g = (sg * a + dg * da * (1.0 - a)) / out_a
    b = (sb * a + db * da * (1.0 - a)) / out_a
    return (r, g, b, out_a)


def _sd_rounded_box(px: float, py: float, bx: float, by: float, r: float) -> float:
    qx = abs(px) - bx + r
    qy = abs(py) - by + r
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


def _sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    h = _clamp((pax * bax + pay * bay) / (bax * bax + bay * bay))
    return math.hypot(pax - bax * h, pay - bay * h)


def _cov(sd: float, px_w: float) -> float:
    return _clamp(0.5 - sd / px_w)


def _gradient_bg(u: float, v: float) -> tuple[float, float, float]:
    t = _clamp((u + v + 2.0) * 0.25)
    if t < 0.5:
        k = t * 2.0
        c0, c1 = C_BG_TOP, C_BG_MID
    else:
        k = (t - 0.5) * 2.0
        c0, c1 = C_BG_MID, C_BG_BOT
    return (
        (c0[0] * (1.0 - k) + c1[0] * k) / 255.0,
        (c0[1] * (1.0 - k) + c1[1] * k) / 255.0,
        (c0[2] * (1.0 - k) + c1[2] * k) / 255.0,
    )


def _paint_radar_artwork(
    col: tuple[float, float, float, float],
    u: float,
    v: float,
    px_w: float,
    mask_alpha: float,
    *,
    is_small: bool,
    variant: str,
) -> tuple[float, float, float, float]:
    """Paints the Calendar-Radar foreground geometry centered at (0, +0.0625)."""
    # Calendar binder tabs at top (normalized from 256px coords: x=86,170 y=41 w=16 h=26)
    tab_y = -0.68
    tab_hx = 0.066 if not is_small else 0.082
    tab_hy = 0.102 if not is_small else 0.112
    for tab_x in (-0.328, 0.328):
        sd_tab = _sd_rounded_box(u - tab_x, v - tab_y, tab_hx, tab_hy, tab_hx)
        col = _blend(col, C_WHITE, _cov(sd_tab, px_w) * 0.92 * mask_alpha)

    # Radar center shifted slightly below binder tabs: (0.0, 0.0625)
    cx, cy = 0.0, 0.0625
    du, dv = u - cx, v - cy
    dist = math.hypot(du, dv)
    angle = math.atan2(dv, du)  # -pi/2 is 12 o'clock, 0 is 3 o'clock

    r_outer = 0.594
    r_mid = 0.391
    r_inner = 0.188

    if variant == "tray_syncing":
        # Distinct non-color silhouette at 16px: opposing twin emerald sync arcs + center ring
        d_ne = abs(((angle + math.pi * 0.25 + math.pi) % (2.0 * math.pi)) - math.pi)
        d_sw = abs(((angle - math.pi * 0.75 + math.pi) % (2.0 * math.pi)) - math.pi)
        gap = 0.56
        hw = 0.088
        if d_ne >= gap and d_sw >= gap:
            ring_sd = abs(dist - r_outer) - hw
        else:
            caps = [
                -math.pi * 0.25 - gap, -math.pi * 0.25 + gap,
                math.pi * 0.75 - gap, math.pi * 0.75 + gap,
            ]
            ring_sd = min(
                math.hypot(du - r_outer * math.cos(a), dv - r_outer * math.sin(a)) - hw
                for a in caps
            )
        col = _blend(col, C_EMERALD, _cov(ring_sd, px_w) * mask_alpha)
        for b_ang in (-math.pi * 0.25, math.pi * 0.75):
            bx, by = r_outer * math.cos(b_ang), r_outer * math.sin(b_ang)
            col = _blend(col, C_WHITE, _cov(math.hypot(du - bx, dv - by) - 0.115, px_w) * mask_alpha)
        col = _blend(col, C_SKY, _cov(abs(dist - 0.22) - 0.065, px_w) * mask_alpha)
        return col

    # Concentric radar rings (simplify dashes at <= 24px for crispness)
    w_outer = 0.022 if not is_small else 0.044
    col = _blend(col, C_WHITE, _cov(abs(dist - r_outer) - w_outer, px_w) * (0.26 if not is_small else 0.38) * mask_alpha)

    if not is_small:
        # Dashed middle ring (~18 dashes around circumference)
        dash_phase = (angle + math.pi) / (2.0 * math.pi) * 18.0
        if (dash_phase - math.floor(dash_phase)) < 0.58:
            col = _blend(col, C_WHITE, _cov(abs(dist - r_mid) - 0.016, px_w) * 0.36 * mask_alpha)
        col = _blend(col, C_WHITE, _cov(abs(dist - r_inner) - 0.016, px_w) * 0.46 * mask_alpha)
    else:
        col = _blend(col, C_WHITE, _cov(abs(dist - r_mid) - 0.032, px_w) * 0.34 * mask_alpha)

    # Sweep sector (-90deg to -24deg)
    if -math.pi * 0.5 <= angle <= -0.40 and dist <= r_outer:
        fade = _clamp(1.0 - (angle + math.pi * 0.5) / (math.pi * 0.5 - 0.40))
        col = _blend(col, C_SWEEP, 0.52 * (0.35 + 0.65 * fade) * mask_alpha)

    # Solar Gold sweep hand (center -> upper right)
    hx, hy = 0.438, -0.344
    hand_hw = 0.026 if not is_small else 0.056
    sd_hand = _sd_segment(u, v, cx, cy, hx, hy) - hand_hw
    col = _blend(col, C_GOLD, _cov(sd_hand, px_w) * mask_alpha)

    # Center hub (white ring + cobalt core)
    hub_r = 0.078 if not is_small else 0.115
    col = _blend(col, C_WHITE, _cov(dist - hub_r, px_w) * mask_alpha)
    if not is_small:
        col = _blend(col, C_BG_MID, _cov(dist - 0.039, px_w) * mask_alpha)

    # Primary gold exam blip + ping halo
    gx, gy = 0.359, -0.273
    blip_r = 0.072 if not is_small else 0.105
    if not is_small:
        col = _blend(col, C_GOLD, _cov(abs(math.hypot(u - gx, v - gy) - 0.117) - 0.012, px_w) * 0.46 * mask_alpha)
    col = _blend(col, C_GOLD, _cov(math.hypot(u - gx, v - gy) - blip_r, px_w) * mask_alpha)

    # Secondary emerald & coral blips (full optical detail >= 32px)
    if not is_small:
        col = _blend(col, C_EMERALD, _cov(math.hypot(u - (-0.281), v - (-0.125)) - 0.052, px_w) * mask_alpha)
        col = _blend(col, C_CORAL, _cov(math.hypot(u - 0.219, v - 0.297) - 0.052, px_w) * mask_alpha)

    return col


def _sample_icon(
    u: float,
    v: float,
    size: int,
    variant: str,
) -> tuple[float, float, float, float]:
    """Evaluates normalized coordinate (u, v) in [-1, 1] for the given variant."""
    px_w = 2.0 / max(size, 16)
    is_tray = variant.startswith("tray_")
    is_small = size <= 24 or is_tray

    if variant == "monochrome":
        # Pure white Calendar-Radar silhouette for Android status bar & monochrome previews
        sd_frame = abs(_sd_rounded_box(u, v, 0.78, 0.78, 0.32)) - 0.068
        sd_t1 = _sd_rounded_box(u + 0.30, v + 0.56, 0.075, 0.10, 0.075)
        sd_t2 = _sd_rounded_box(u - 0.30, v + 0.56, 0.075, 0.10, 0.075)
        cx, cy = 0.0, 0.08
        dist = math.hypot(u - cx, v - cy)
        sd_ring = abs(dist - 0.48) - 0.058
        sd_hand = _sd_segment(u, v, cx, cy, 0.36, -0.26) - 0.062
        sd_hub = dist - 0.10
        sd_blip = math.hypot(u - 0.30, v + 0.21) - 0.095
        a = _cov(min(sd_frame, sd_t1, sd_t2, sd_ring, sd_hand, sd_hub, sd_blip), px_w)
        return (1.0, 1.0, 1.0, a)

    if variant == "adaptive_fg":
        # Borderless Calendar-Radar artwork inside Android 66dp safe zone
        u_s, v_s = u * 1.24, v * 1.24
        return _paint_radar_artwork((0.0, 0.0, 0.0, 0.0), u_s, v_s, px_w * 1.24, 1.0, is_small=False, variant="app")

    # 1. Royal Cobalt Squircle backdrop
    box_half = 0.92 if is_tray else 0.906
    box_rad = 0.42 if is_tray else 0.438
    sd_bg = _sd_rounded_box(u, v, box_half, box_half, box_rad)
    bg_alpha = _cov(sd_bg, px_w)
    if bg_alpha <= 0.0:
        return (0.0, 0.0, 0.0, 0.0)

    r, g, b = _gradient_bg(u, v)
    col: tuple[float, float, float, float] = (r, g, b, bg_alpha)

    # Crisp specular hairline rim
    rim_w = max(0.055, px_w * 1.1) if is_tray else 0.022
    rim_sd = abs(sd_bg + rim_w * 0.7) - rim_w * 0.5
    col = _blend(col, C_WHITE, _cov(rim_sd, px_w) * (0.28 if is_tray else 0.20) * bg_alpha)

    # 2. Calendar-Radar artwork
    col = _paint_radar_artwork(col, u, v, px_w, bg_alpha, is_small=is_small, variant=variant)

    # 3. Attention coral pip at bottom-right with dark halo cutout
    if variant == "tray_attention":
        px_c, py_c = 0.56, 0.56
        pip_d = math.hypot(u - px_c, v - py_c)
        col = _blend(col, C_DARK_HALO, _cov(pip_d - 0.37, px_w) * bg_alpha)
        col = _blend(col, C_CORAL, _cov(pip_d - 0.26, px_w) * bg_alpha)

    return col


def render_rgba(size: int, variant: str = "app") -> bytes:
    """Renders an RGBA byte buffer of `size x size` using adaptive supersampling."""
    ss = 4 if size <= 64 else (2 if size <= 256 else 1)
    out = bytearray(size * size * 4)
    inv_n = 1.0 / (ss * ss)
    idx = 0
    for y in range(size):
        for x in range(size):
            r_sum = g_sum = b_sum = a_sum = 0.0
            for sy in range(ss):
                v = ((y + (sy + 0.5) / ss) / size) * 2.0 - 1.0
                for sx in range(ss):
                    u = ((x + (sx + 0.5) / ss) / size) * 2.0 - 1.0
                    r, g, b, a = _sample_icon(u, v, size, variant)
                    r_sum += r * a
                    g_sum += g * a
                    b_sum += b * a
                    a_sum += a
            a_avg = a_sum * inv_n
            if a_avg > 1e-6:
                r_out = int(_clamp((r_sum * inv_n) / a_avg) * 255.0 + 0.5)
                g_out = int(_clamp((g_sum * inv_n) / a_avg) * 255.0 + 0.5)
                b_out = int(_clamp((b_sum * inv_n) / a_avg) * 255.0 + 0.5)
                a_out = int(_clamp(a_avg) * 255.0 + 0.5)
            else:
                r_out = g_out = b_out = a_out = 0
            out[idx] = r_out
            out[idx + 1] = g_out
            out[idx + 2] = b_out
            out[idx + 3] = a_out
            idx += 4
    return bytes(out)


def encode_png(width: int, height: int, rgba: bytes) -> bytes:
    """Encodes a deterministic 32-bit RGBA PNG (zero metadata timestamps)."""
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def _encode_ico_bmp_dib(size: int, rgba: bytes) -> bytes:
    """Encodes a 32-bit BGRA bottom-up BMP DIB + AND mask for classic Win32 ICO."""
    header = struct.pack(
        "<IiiHHIIiiII",
        40, size, size * 2, 1, 32, 0, size * size * 4, 0, 0, 0, 0,
    )
    bgra = bytearray(size * size * 4)
    dst = 0
    for y in range(size - 1, -1, -1):
        row = y * size * 4
        for x in range(size):
            src = row + x * 4
            bgra[dst] = rgba[src + 2]
            bgra[dst + 1] = rgba[src + 1]
            bgra[dst + 2] = rgba[src]
            bgra[dst + 3] = rgba[src + 3]
            dst += 4
    mask_row_bytes = ((size + 31) // 32) * 4
    and_mask = bytearray(mask_row_bytes * size)
    for row_idx, y in enumerate(range(size - 1, -1, -1)):
        for x in range(size):
            if rgba[(y * size + x) * 4 + 3] == 0:
                and_mask[row_idx * mask_row_bytes + (x >> 3)] |= 0x80 >> (x & 7)
    return header + bytes(bgra) + bytes(and_mask)


def encode_ico(frames: list[tuple[int, bytes]]) -> bytes:
    """Builds a multi-resolution Windows `.ico` (BMP DIB <= 128px, PNG for 256px)."""
    count = len(frames)
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + count * 16
    entries = bytearray()
    payloads = bytearray()

    for size, rgba in frames:
        blob = encode_png(size, size, rgba) if size >= 256 else _encode_ico_bmp_dib(size, rgba)
        dim = 0 if size >= 256 else size
        entries.extend(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(blob), offset))
        payloads.extend(blob)
        offset += len(blob)

    return header + bytes(entries) + bytes(payloads)
