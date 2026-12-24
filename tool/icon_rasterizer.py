"""Pure Python 3 stdlib analytic SDF rasterizer + PNG/ICO encoder for QuizRadar v7.0.

Zero external pip dependencies. Renders deterministic 4x-supersampled anti-aliased
Observatory Astrolabe icons synchronized with `assets/brand/mark_master.svg`.
"""

from __future__ import annotations

import math
import struct
import zlib

# Observatory palette (RGBA tuples in 0..255)
C_BG_TOP = (14, 23, 43)       # #0E172B
C_BG_BOT = (8, 13, 25)        # #080D19
C_TRAY_BG = (10, 16, 30)      # #0A101E
C_TRAY_RIM = (51, 65, 85)     # #334155
C_BLUE = (96, 165, 250)       # #60A5FA
C_BLUE_BRIGHT = (147, 197, 253)  # #93C5FD
C_GOLD = (251, 191, 36)       # #FBBF24
C_EMERALD = (52, 211, 153)    # #34D399
C_CORAL = (251, 113, 133)     # #FB7185


def _clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def _blend(dst: tuple[float, float, float, float], rgb: tuple[int, int, int], alpha: float) -> tuple[float, float, float, float]:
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


def _sd_star4(px: float, py: float, radius: float, pinch: float) -> float:
    """Analytic 4-point concave astrolabe star SDF (normalized coordinates)."""
    ax, ay = abs(px), abs(py)
    if ay > ax:
        ax, ay = ay, ax
    # Concave diagonal edge from (radius, 0) to (pinch, pinch)
    dx, dy = pinch - radius, pinch
    len2 = dx * dx + dy * dy
    t = _clamp(((ax - radius) * dx + ay * dy) / len2)
    cx = radius + t * dx
    cy = t * dy
    dist = math.hypot(ax - cx, ay - cy)
    # Cross product determines inside vs outside
    cross = (ax - radius) * dy - ay * dx
    return -dist if cross < 0.0 else dist


def _cov(sd: float, px_w: float) -> float:
    return _clamp(0.5 - sd / px_w)


def _sample_icon(
    u: float,
    v: float,
    size: int,
    variant: str,
) -> tuple[float, float, float, float]:
    """Evaluates normalized coordinate (u, v) in [-1, 1] for the given variant."""
    px_w = 2.0 / max(size, 16)
    is_small = size <= 24 or variant.startswith("tray_")
    is_tray = variant.startswith("tray_")

    if variant == "monochrome":
        ring_r = 0.68
        ring_half_w = 0.095
        dist = math.hypot(u, v)
        angle = math.atan2(v, u)
        da = abs(((angle + math.pi * 0.25 + math.pi) % (2.0 * math.pi)) - math.pi)
        gap_half = 0.50
        if da >= gap_half:
            ring_sd = abs(dist - ring_r) - ring_half_w
        else:
            a1, a2 = -math.pi * 0.25 - gap_half, -math.pi * 0.25 + gap_half
            ring_sd = min(
                math.hypot(u - ring_r * math.cos(a1), v - ring_r * math.sin(a1)) - ring_half_w,
                math.hypot(u - ring_r * math.cos(a2), v - ring_r * math.sin(a2)) - ring_half_w,
            )
        bx, by = ring_r * math.cos(-math.pi * 0.25), ring_r * math.sin(-math.pi * 0.25)
        dot_sd = math.hypot(u - bx, v - by) - 0.13
        star_sd = _sd_star4(u, v, 0.46, 0.115)
        a = _cov(min(ring_sd, dot_sd, star_sd), px_w)
        return (1.0, 1.0, 1.0, a)

    if variant == "adaptive_fg":
        # Borderless foreground inside 66dp safe circle (for OG watermark & Android adaptive mask preview)
        u_s, v_s = u * 1.15, v * 1.15
        dist = math.hypot(u_s, v_s)
        angle = math.atan2(v_s, u_s)
        col_fg = (0.0, 0.0, 0.0, 0.0)
        col_fg = _blend(col_fg, C_BLUE, _cov(abs(dist - 0.4375) - 0.012, px_w) * 0.22)
        ring_r = 0.625
        if -math.pi * 0.5 <= angle <= 0.0 and dist <= ring_r:
            col_fg = _blend(col_fg, C_BLUE, 0.16 * _clamp(1.0 - (dist / ring_r) * 0.55))
        da = abs(((angle + math.pi * 0.25 + math.pi) % (2.0 * math.pi)) - math.pi)
        gap_half = 0.44
        if da >= gap_half:
            ring_sd = abs(dist - ring_r) - 0.064
        else:
            a1, a2 = -math.pi * 0.25 - gap_half, -math.pi * 0.25 + gap_half
            ring_sd = min(
                math.hypot(u_s - ring_r * math.cos(a1), v_s - ring_r * math.sin(a1)) - 0.064,
                math.hypot(u_s - ring_r * math.cos(a2), v_s - ring_r * math.sin(a2)) - 0.064,
            )
        col_fg = _blend(col_fg, C_BLUE, _cov(ring_sd, px_w))
        bx, by = ring_r * math.cos(-math.pi * 0.25), ring_r * math.sin(-math.pi * 0.25)
        col_fg = _blend(col_fg, C_GOLD, _cov(math.hypot(u_s - bx, v_s - by) - 0.092, px_w))
        col_fg = _blend(col_fg, C_GOLD, _cov(_sd_star4(u_s, v_s, 0.43, 0.095), px_w))
        col_fg = _blend(col_fg, C_TRAY_BG, _cov(dist - 0.066, px_w))
        return col_fg

    # 1. Backdrop squircle / rounded badge
    box_half = 0.94 if is_tray else 0.9375
    box_rad = 0.40 if is_tray else 0.44
    sd_bg = _sd_rounded_box(u, v, box_half, box_half, box_rad)
    bg_alpha = _cov(sd_bg, px_w)
    if bg_alpha <= 0.0:
        return (0.0, 0.0, 0.0, 0.0)

    if is_tray:
        col: tuple[float, float, float, float] = (
            C_TRAY_BG[0] / 255.0,
            C_TRAY_BG[1] / 255.0,
            C_TRAY_BG[2] / 255.0,
            bg_alpha,
        )
        # Crisp 1px-equivalent rim for light & dark Windows taskbars
        rim_w = max(0.065, px_w * 1.15)
        if sd_bg > -rim_w:
            rim_a = _cov(abs(sd_bg + rim_w * 0.5) - rim_w * 0.5, px_w) * bg_alpha
            col = _blend(col, C_TRAY_RIM, rim_a * 0.92)
    else:
        t = _clamp((u + v + 2.0) * 0.25)
        br = int(C_BG_TOP[0] * (1.0 - t) + C_BG_BOT[0] * t)
        bg = int(C_BG_TOP[1] * (1.0 - t) + C_BG_BOT[1] * t)
        bb = int(C_BG_TOP[2] * (1.0 - t) + C_BG_BOT[2] * t)
        col = (br / 255.0, bg / 255.0, bb / 255.0, bg_alpha)
        rim_sd = abs(sd_bg + 0.025) - 0.012
        col = _blend(col, C_BLUE, _cov(rim_sd, px_w) * 0.16 * bg_alpha)

    dist = math.hypot(u, v)
    angle = math.atan2(v, u)  # -pi..pi; NE is -pi/4 (-45 deg)

    # 2. Inner meridian hairline (large tier >= 32px app icons only)
    if not is_small:
        merid_sd = abs(dist - 0.4375) - 0.010
        col = _blend(col, C_BLUE, _cov(merid_sd, px_w) * 0.22 * bg_alpha)

    # 3. Restrained upper-right radar sweep wedge (-pi/2 .. 0)
    ring_r = 0.61 if is_tray else 0.625
    if -math.pi * 0.5 <= angle <= 0.0 and dist <= ring_r:
        sweep_a = 0.26 if variant == "tray_syncing" else 0.16
        fade = _clamp(1.0 - (dist / ring_r) * 0.55)
        sweep_rgb = C_BLUE_BRIGHT if variant == "tray_syncing" else C_BLUE
        col = _blend(col, sweep_rgb, sweep_a * fade * bg_alpha)

    # 4. Primary orbital ring: tray_syncing uses opposing twin active-motion arcs + twin orbital dots
    #    for unmistakable non-color geometric distinction at 16px (WCAG 1.4.1).
    ring_half_w = 0.095 if is_small else 0.0625
    if variant == "tray_syncing":
        # Two opposing 110-degree orbital arcs in Emerald/Sky + hollow center ring (distinct silhouette)
        d_ne = abs(((angle + math.pi * 0.25 + math.pi) % (2.0 * math.pi)) - math.pi)
        d_sw = abs(((angle - math.pi * 0.75 + math.pi) % (2.0 * math.pi)) - math.pi)
        gap_sync = 0.56
        if d_ne >= gap_sync and d_sw >= gap_sync:
            ring_sd = abs(dist - ring_r) - ring_half_w
        else:
            caps = [
                -math.pi * 0.25 - gap_sync, -math.pi * 0.25 + gap_sync,
                math.pi * 0.75 - gap_sync, math.pi * 0.75 + gap_sync,
            ]
            ring_sd = min(
                math.hypot(u - ring_r * math.cos(a), v - ring_r * math.sin(a)) - ring_half_w
                for a in caps
            )
        col = _blend(col, C_EMERALD, _cov(ring_sd, px_w) * bg_alpha)
        for b_ang in (-math.pi * 0.25, math.pi * 0.75):
            bx, by = ring_r * math.cos(b_ang), ring_r * math.sin(b_ang)
            col = _blend(col, C_BLUE_BRIGHT, _cov(math.hypot(u - bx, v - by) - 0.14, px_w) * bg_alpha)
        # Compact center orbital ring (non-star silhouette differentiates syncing from idle/attention)
        col = _blend(col, C_EMERALD, _cov(abs(dist - 0.20) - 0.075, px_w) * bg_alpha)
        return col

    # Distance from NE gap center (-pi/4)
    da = abs(((angle + math.pi * 0.25 + math.pi) % (2.0 * math.pi)) - math.pi)
    gap_half = 0.52 if is_small else 0.44
    if da >= gap_half:
        ring_sd = abs(dist - ring_r) - ring_half_w
    else:
        # Rounded endcaps at the two arc endpoints
        a1 = -math.pi * 0.25 - gap_half
        a2 = -math.pi * 0.25 + gap_half
        d1 = math.hypot(u - ring_r * math.cos(a1), v - ring_r * math.sin(a1)) - ring_half_w
        d2 = math.hypot(u - ring_r * math.cos(a2), v - ring_r * math.sin(a2)) - ring_half_w
        ring_sd = min(d1, d2)

    col = _blend(col, C_BLUE, _cov(ring_sd, px_w) * bg_alpha)

    # 5. NE orbital beacon dot
    beacon_ang = -math.pi * 0.25
    bx, by = ring_r * math.cos(beacon_ang), ring_r * math.sin(beacon_ang)
    beacon_r = 0.125 if is_small else 0.090
    col = _blend(col, C_GOLD, _cov(math.hypot(u - bx, v - by) - beacon_r, px_w) * bg_alpha)

    # 6. Centered 4-point Polaris astrolabe star
    star_r = 0.45 if is_small else 0.43
    star_pinch = 0.12 if is_small else 0.095
    star_sd = _sd_star4(u, v, star_r, star_pinch)
    col = _blend(col, C_GOLD, _cov(star_sd, px_w) * bg_alpha)

    if not is_small:
        col = _blend(col, C_TRAY_BG, _cov(dist - 0.066, px_w) * bg_alpha)

    # 7. Attention coral pip at bottom-right with dark halo cutout (shape + position legible)
    if variant == "tray_attention":
        px_c, py_c = 0.56, 0.56
        pip_d = math.hypot(u - px_c, v - py_c)
        col = _blend(col, C_TRAY_BG, _cov(pip_d - 0.36, px_w) * bg_alpha)
        col = _blend(col, C_CORAL, _cov(pip_d - 0.25, px_w) * bg_alpha)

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
