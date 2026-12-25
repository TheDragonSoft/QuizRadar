#!/usr/bin/env python3
"""Deterministic brand & icon asset builder for QuizRadar v7.1 (`QG-ICONS`).

Pure Python 3 stdlib (zero pip dependencies). Generates synchronized Windows ICOs,
3-state Win32 tray icons, Android mipmaps + adaptive/monochrome VectorDrawables,
Linux 512px PNG, and Web favicons from the restored Calendar-Radar geometry.

Usage:
  python3 tool/build_icons.py          # Generate all assets in-place
  python3 tool/build_icons.py --check  # Verify existing assets match deterministically
"""

from __future__ import annotations

import argparse
from concurrent.futures import ProcessPoolExecutor
import os
import sys
from pathlib import Path

from icon_rasterizer import encode_ico, encode_png, render_rgba

ROOT = Path(__file__).resolve().parent.parent

ANDROID_BG_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path android:pathData="M0,0 H108 V108 H0 Z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="0"
                android:startY="0"
                android:endX="108"
                android:endY="108">
                <item android:color="#1E3A8A" android:offset="0" />
                <item android:color="#1D4ED8" android:offset="0.5" />
                <item android:color="#2563EB" android:offset="1" />
            </gradient>
        </aapt:attr>
    </path>
</vector>
"""

# Foreground strictly inside Android's 66dp safe circle (r <= 31dp centered at 54,54)
ANDROID_FG_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <!-- Top calendar binder tabs -->
    <path
        android:pathData="M40.8,29.4 A2.1,2.1 0 0 1 45.0,29.4 L45.0,32.2 A2.1,2.1 0 0 1 40.8,32.2 Z"
        android:fillColor="#FFFFFF"
        android:fillAlpha="0.92" />
    <path
        android:pathData="M63.0,29.4 A2.1,2.1 0 0 1 67.2,29.4 L67.2,32.2 A2.1,2.1 0 0 1 63.0,32.2 Z"
        android:fillColor="#FFFFFF"
        android:fillAlpha="0.92" />
    <!-- Three concentric radar rings -->
    <path
        android:pathData="M54,56.2 m-20.5,0 a20.5,20.5 0 1,1 41.0,0 a20.5,20.5 0 1,1 -41.0,0"
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFF"
        android:strokeAlpha="0.24"
        android:strokeWidth="1.4" />
    <path
        android:pathData="M54,56.2 m-13.5,0 a13.5,13.5 0 1,1 27.0,0 a13.5,13.5 0 1,1 -27.0,0"
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFF"
        android:strokeAlpha="0.34"
        android:strokeWidth="1.1" />
    <path
        android:pathData="M54,56.2 m-6.5,0 a6.5,6.5 0 1,1 13.0,0 a6.5,6.5 0 1,1 -13.0,0"
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFF"
        android:strokeAlpha="0.46"
        android:strokeWidth="1.1" />
    <!-- Luminous sweep sector -->
    <path android:pathData="M54,56.2 L54,35.7 A20.5,20.5 0 0 1 72.9,48.1 Z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="54"
                android:startY="30"
                android:endX="76"
                android:endY="54">
                <item android:color="#8860A5FA" android:offset="0" />
                <item android:color="#0038BDF8" android:offset="1" />
            </gradient>
        </aapt:attr>
    </path>
    <!-- Solar gold sweep needle -->
    <path
        android:pathData="M54,56.2 L69.1,42.2"
        android:fillColor="#00000000"
        android:strokeColor="#FACC15"
        android:strokeWidth="1.8"
        android:strokeLineCap="round" />
    <!-- Center hub -->
    <path
        android:pathData="M54,56.2 m-2.7,0 a2.7,2.7 0 1,1 5.4,0 a2.7,2.7 0 1,1 -5.4,0"
        android:fillColor="#FFFFFF" />
    <path
        android:pathData="M54,56.2 m-1.35,0 a1.35,1.35 0 1,1 2.7,0 a1.35,1.35 0 1,1 -2.7,0"
        android:fillColor="#1D4ED8" />
    <!-- Exam blips -->
    <path
        android:pathData="M66.4,44.6 m-2.4,0 a2.4,2.4 0 1,1 4.8,0 a2.4,2.4 0 1,1 -4.8,0"
        android:fillColor="#FACC15" />
    <path
        android:pathData="M66.4,44.6 m-4.0,0 a4.0,4.0 0 1,1 8.0,0 a4.0,4.0 0 1,1 -8.0,0"
        android:fillColor="#00000000"
        android:strokeColor="#FACC15"
        android:strokeAlpha="0.45"
        android:strokeWidth="0.8" />
    <path
        android:pathData="M44.3,49.8 m-1.8,0 a1.8,1.8 0 1,1 3.6,0 a1.8,1.8 0 1,1 -3.6,0"
        android:fillColor="#34D399" />
    <path
        android:pathData="M61.6,64.3 m-1.8,0 a1.8,1.8 0 1,1 3.6,0 a1.8,1.8 0 1,1 -3.6,0"
        android:fillColor="#F87171" />
</vector>
"""

ANDROID_MONO_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:pathData="M40.8,29.4 A2.1,2.1 0 0 1 45.0,29.4 L45.0,32.2 A2.1,2.1 0 0 1 40.8,32.2 Z"
        android:fillColor="#FFFFFFFF" />
    <path
        android:pathData="M63.0,29.4 A2.1,2.1 0 0 1 67.2,29.4 L67.2,32.2 A2.1,2.1 0 0 1 63.0,32.2 Z"
        android:fillColor="#FFFFFFFF" />
    <path
        android:pathData="M54,56.2 m-20.5,0 a20.5,20.5 0 1,1 41.0,0 a20.5,20.5 0 1,1 -41.0,0"
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="2.0" />
    <path
        android:pathData="M54,56.2 m-12.5,0 a12.5,12.5 0 1,1 25.0,0 a12.5,12.5 0 1,1 -25.0,0"
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeAlpha="0.72"
        android:strokeWidth="1.4" />
    <path
        android:pathData="M54,56.2 L69.1,42.2"
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="2.2"
        android:strokeLineCap="round" />
    <path
        android:pathData="M54,56.2 m-2.8,0 a2.8,2.8 0 1,1 5.6,0 a2.8,2.8 0 1,1 -5.6,0"
        android:fillColor="#FFFFFFFF" />
    <path
        android:pathData="M66.4,44.6 m-2.6,0 a2.6,2.6 0 1,1 5.2,0 a2.6,2.6 0 1,1 -5.2,0"
        android:fillColor="#FFFFFFFF" />
</vector>
"""

ANDROID_ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
"""

ANDROID_STAT_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="1.7"
        android:pathData="M6,4 H18 A2,2 0 0 1 20,6 V18 A2,2 0 0 1 18,20 H6 A2,2 0 0 1 4,18 V6 A2,2 0 0 1 6,4 Z" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M8,2.2 A0.9,0.9 0 0 1 9.8,2.2 V4.6 A0.9,0.9 0 0 1 8,4.6 Z" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M14.2,2.2 A0.9,0.9 0 0 1 16,2.2 V4.6 A0.9,0.9 0 0 1 14.2,4.6 Z" />
    <path
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="1.4"
        android:pathData="M12,12.5 m-4.8,0 a4.8,4.8 0 1,1 9.6,0 a4.8,4.8 0 1,1 -9.6,0" />
    <path
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="1.8"
        android:strokeLineCap="round"
        android:pathData="M12,12.5 L15.8,9.0" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M12,12.5 m-1.4,0 a1.4,1.4 0 1,1 2.8,0 a1.4,1.4 0 1,1 -2.8,0" />
</vector>
"""


def _write_or_check(path: Path, data: bytes, check: bool, diffs: list[str]) -> None:
    if check:
        if not path.exists() or path.read_bytes() != data:
            diffs.append(str(path.relative_to(ROOT)))
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def _render_job(job: tuple[int, str]) -> tuple[tuple[int, str], bytes]:
    size, variant = job
    return job, render_rgba(size, variant)


def _render_all_jobs(jobs: list[tuple[int, str]]) -> dict[tuple[int, str], bytes]:
    # Schedule largest canvases first (LPT) so multi-core workers finish evenly.
    ordered = sorted(jobs, key=lambda item: item[0], reverse=True)
    workers = min(os.cpu_count() or 1, 8, len(ordered))
    if workers > 1:
        try:
            with ProcessPoolExecutor(max_workers=workers) as pool:
                return dict(pool.map(_render_job, ordered))
        except (OSError, PermissionError):
            pass
    return {job: render_rgba(job[0], job[1]) for job in ordered}


def build_all(check: bool = False) -> list[str]:
    diffs: list[str] = []

    app_sizes = [16, 24, 32, 48, 64, 72, 96, 128, 144, 180, 192, 256, 512]
    tray_states = ("idle", "syncing", "attention")
    tray_sizes = (16, 24, 32, 48)
    jobs: list[tuple[int, str]] = [(s, "app") for s in app_sizes]
    for state in tray_states:
        jobs.extend((s, f"tray_{state}") for s in tray_sizes)
    jobs.extend([(24, "monochrome"), (192, "adaptive_fg")])

    rendered = _render_all_jobs(jobs)
    app_rgba = {s: rendered[(s, "app")] for s in app_sizes}

    win_ico = encode_ico([(s, app_rgba[s]) for s in (16, 24, 32, 48, 64, 128, 256)])
    _write_or_check(ROOT / "windows/runner/resources/app_icon.ico", win_ico, check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/windows/app_icon.ico", win_ico, check, diffs)

    for state in tray_states:
        frames = [(s, rendered[(s, f"tray_{state}")]) for s in tray_sizes]
        tray_ico = encode_ico(frames)
        _write_or_check(ROOT / f"assets/brand/tray/tray_{state}.ico", tray_ico, check, diffs)
        _write_or_check(ROOT / f"windows/runner/resources/tray_{state}.ico", tray_ico, check, diffs)
        _write_or_check(ROOT / f"assets/brand/generated/tray/tray_{state}_48.png", encode_png(48, 48, frames[-1][1]), check, diffs)
        _write_or_check(ROOT / f"site/assets/tray/tray_{state}_48.png", encode_png(48, 48, frames[-1][1]), check, diffs)
        _write_or_check(ROOT / f"assets/brand/generated/tray/tray_{state}_16.png", encode_png(16, 16, frames[0][1]), check, diffs)

    android_mipmaps = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    res_root = ROOT / "android/app/src/main/res"
    gen_android = ROOT / "assets/brand/generated/android"
    for folder, sz in android_mipmaps.items():
        png = encode_png(sz, sz, app_rgba[sz])
        _write_or_check(res_root / folder / "ic_launcher.png", png, check, diffs)
        _write_or_check(gen_android / folder / "ic_launcher.png", png, check, diffs)

    xml_files = {
        "drawable/ic_launcher_background.xml": ANDROID_BG_XML,
        "drawable/ic_launcher_foreground.xml": ANDROID_FG_XML,
        "drawable/ic_launcher_monochrome.xml": ANDROID_MONO_XML,
        "drawable/ic_stat_quizradar.xml": ANDROID_STAT_XML,
        "mipmap-anydpi-v26/ic_launcher.xml": ANDROID_ADAPTIVE_XML,
    }
    for rel, content in xml_files.items():
        raw = content.encode("utf-8")
        _write_or_check(res_root / rel, raw, check, diffs)
        _write_or_check(gen_android / rel, raw, check, diffs)

    linux_png = encode_png(512, 512, app_rgba[512])
    _write_or_check(ROOT / "assets/brand/generated/linux/quizradar.png", linux_png, check, diffs)
    for sz in (16, 24, 32, 48, 192):
        _write_or_check(ROOT / f"assets/brand/generated/previews/mark_{sz}.png", encode_png(sz, sz, app_rgba[sz]), check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/previews/stat_24.png", encode_png(24, 24, rendered[(24, "monochrome")]), check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/previews/adaptive_fg_192.png", encode_png(192, 192, rendered[(192, "adaptive_fg")]), check, diffs)

    web_ico = encode_ico([(s, app_rgba[s]) for s in (16, 32, 48)])
    apple_png = encode_png(180, 180, app_rgba[180])
    master_svg = (ROOT / "assets/brand/mark_master.svg").read_bytes()
    _write_or_check(ROOT / "assets/brand/generated/web/favicon.ico", web_ico, check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/web/favicon.svg", master_svg, check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/web/apple-touch-icon.png", apple_png, check, diffs)
    _write_or_check(ROOT / "site/assets/brand/favicon.ico", web_ico, check, diffs)
    _write_or_check(ROOT / "site/assets/brand/favicon.svg", master_svg, check, diffs)
    _write_or_check(ROOT / "site/assets/brand/mark_master.svg", master_svg, check, diffs)
    _write_or_check(ROOT / "site/assets/brand/apple-touch-icon.png", apple_png, check, diffs)
    _write_or_check(ROOT / "site/assets/brand/mark_wordmark_dark.svg", (ROOT / "assets/brand/mark_wordmark_dark.svg").read_bytes(), check, diffs)
    _write_or_check(ROOT / "site/assets/brand/mark_wordmark_light.svg", (ROOT / "assets/brand/mark_wordmark_light.svg").read_bytes(), check, diffs)
    return diffs


def main() -> int:
    parser = argparse.ArgumentParser(description="Build QuizRadar v7.1 icon assets.")
    parser.add_argument("--check", action="store_true", help="Verify generated assets match.")
    args = parser.parse_args()

    diffs = build_all(check=args.check)
    if args.check:
        if diffs:
            print("Out-of-date icon assets:")
            for d in diffs:
                print(f"  - {d}")
            return 1
        print("OK: All QuizRadar icon assets are deterministically up to date.")
        return 0

    print("OK: Generated Windows, 3-state Tray, Android adaptive/monochrome, Linux, and Web icon assets.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
