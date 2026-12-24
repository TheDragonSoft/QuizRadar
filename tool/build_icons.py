#!/usr/bin/env python3
"""Deterministic brand & icon asset builder for QuizRadar v7.0 (`QG-ICONS`).

Pure Python 3 stdlib (zero pip dependencies). Generates synchronized Windows ICOs,
3-state Win32 tray icons, Android mipmaps + adaptive/monochrome VectorDrawables,
Linux 512px PNG, and Web favicons from the Observatory Astrolabe geometry.

Usage:
  python3 tool/build_icons.py          # Generate all assets in-place
  python3 tool/build_icons.py --check  # Verify existing assets match deterministically
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from icon_rasterizer import encode_ico, encode_png, render_rgba

ROOT = Path(__file__).resolve().parent.parent

ANDROID_BG_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#0A101E"
        android:pathData="M0,0h108v108h-108z" />
</vector>
"""

# Foreground & monochrome strictly inside the 66dp safe circle (r <= 31dp centered at 54,54)
ANDROID_FG_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#00000000"
        android:strokeColor="#3860A5FA"
        android:strokeWidth="1.2"
        android:pathData="M54,36 A18,18 0 1,1 53.99,36 Z" />
    <path
        android:fillColor="#2860A5FA"
        android:pathData="M54,54 L54,28 A26,26 0 0,1 80,54 Z" />
    <path
        android:fillColor="#00000000"
        android:strokeColor="#60A5FA"
        android:strokeWidth="5.2"
        android:strokeLineCap="round"
        android:pathData="M76.5,41.0 A26,26 0 1,1 67.0,31.5" />
    <path
        android:fillColor="#FBBF24"
        android:pathData="M72.4,35.6 m-3.8,0 a3.8,3.8 0 1,0 7.6,0 a3.8,3.8 0 1,0 -7.6,0" />
    <path
        android:fillColor="#FBBF24"
        android:pathData="M54,35.5 Q56.2,51.8 72.5,54 Q56.2,56.2 54,72.5 Q51.8,56.2 35.5,54 Q51.8,51.8 54,35.5 Z" />
    <path
        android:fillColor="#0A101E"
        android:pathData="M54,54 m-2.8,0 a2.8,2.8 0 1,0 5.6,0 a2.8,2.8 0 1,0 -5.6,0" />
</vector>
"""

ANDROID_MONO_XML = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="6.0"
        android:strokeLineCap="round"
        android:pathData="M76.5,41.0 A26,26 0 1,1 67.0,31.5" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M72.4,35.6 m-4.2,0 a4.2,4.2 0 1,0 8.4,0 a4.2,4.2 0 1,0 -8.4,0" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M54,35.5 Q56.5,51.5 72.5,54 Q56.5,56.5 54,72.5 Q51.5,56.5 35.5,54 Q51.5,51.5 54,35.5 Z" />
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
        android:strokeWidth="2.2"
        android:strokeLineCap="round"
        android:pathData="M18.9,8.0 A8.0,8.0 0 1,1 16.0,5.1" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M17.7,6.3 m-1.5,0 a1.5,1.5 0 1,0 3.0,0 a1.5,1.5 0 1,0 -3.0,0" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M12,6.5 Q12.9,11.1 17.5,12 Q12.9,12.9 12,17.5 Q11.1,12.9 6.5,12 Q11.1,11.1 12,6.5 Z" />
</vector>
"""


def _write_or_check(path: Path, data: bytes, check: bool, diffs: list[str]) -> None:
    if check:
        if not path.exists() or path.read_bytes() != data:
            diffs.append(str(path.relative_to(ROOT)))
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def build_all(check: bool = False) -> list[str]:
    diffs: list[str] = []

    # 1. Render shared master app icon sizes
    app_sizes = [16, 24, 32, 48, 64, 72, 96, 128, 144, 180, 192, 256, 512]
    app_rgba = {s: render_rgba(s, "app") for s in app_sizes}

    # 2. Windows app_icon.ico (16..256)
    win_ico = encode_ico([(s, app_rgba[s]) for s in (16, 24, 32, 48, 64, 128, 256)])
    _write_or_check(ROOT / "windows/runner/resources/app_icon.ico", win_ico, check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/windows/app_icon.ico", win_ico, check, diffs)

    # 3. 3-State Win32 Tray Icons (16, 24, 32, 48)
    for state in ("idle", "syncing", "attention"):
        frames = [(s, render_rgba(s, f"tray_{state}")) for s in (16, 24, 32, 48)]
        tray_ico = encode_ico(frames)
        _write_or_check(ROOT / f"assets/brand/tray/tray_{state}.ico", tray_ico, check, diffs)
        _write_or_check(ROOT / f"windows/runner/resources/tray_{state}.ico", tray_ico, check, diffs)
        # Also emit 48px PNG previews for M6 review contact sheets
        _write_or_check(ROOT / f"assets/brand/generated/tray/tray_{state}_48.png", encode_png(48, 48, frames[-1][1]), check, diffs)
        _write_or_check(ROOT / f"assets/brand/generated/tray/tray_{state}_16.png", encode_png(16, 16, frames[0][1]), check, diffs)

    # 4. Android legacy mipmaps + adaptive icon XMLs + monochrome notification icon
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

    # 5. Linux 512px PNG & preview PNGs for contact sheets
    linux_png = encode_png(512, 512, app_rgba[512])
    _write_or_check(ROOT / "assets/brand/generated/linux/quizradar.png", linux_png, check, diffs)
    for sz in (16, 24, 32, 48, 192):
        _write_or_check(ROOT / f"assets/brand/generated/previews/mark_{sz}.png", encode_png(sz, sz, app_rgba[sz]), check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/previews/stat_24.png", encode_png(24, 24, render_rgba(24, "monochrome")), check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/previews/adaptive_fg_192.png", encode_png(192, 192, render_rgba(192, "adaptive_fg")), check, diffs)

    # 6. Web favicon suite (OG card rendered with real PlusJakartaSans via Flutter golden tool)
    web_ico = encode_ico([(s, app_rgba[s]) for s in (16, 32, 48)])
    apple_png = encode_png(180, 180, app_rgba[180])
    master_svg = (ROOT / "assets/brand/mark_master.svg").read_bytes()
    _write_or_check(ROOT / "assets/brand/generated/web/favicon.ico", web_ico, check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/web/favicon.svg", master_svg, check, diffs)
    _write_or_check(ROOT / "assets/brand/generated/web/apple-touch-icon.png", apple_png, check, diffs)
    return diffs


def main() -> int:
    parser = argparse.ArgumentParser(description="Build QuizRadar v7.0 icon assets.")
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
