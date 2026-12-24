# QuizRadar v7.0

A calm, local-first academic radar for university students — built with Flutter for **Windows Desktop** and **Android** (iOS/Linux/macOS ready), paired with a static showcase & documentation site in [`site/`](site/).

## Highlights
- **Multi-semester lifecycle & lossless upgrade:** Local SQLite v2 with automatic pre-migration backup (`quizradar_v6.bak.db`), Week A/B parity anchors, read-only archived terms, and atomic course merge/delete cascades.
- **Cross-source reconciliation & Honesty Doctrine:** Corroborates Moodle activities/grades/forums, English & Arabic professor emails (Gmail read-only OAuth PKCE), and RFC 5545 `.ics` feeds with side-by-side conflict resolution. Unknown fields stay `—` and manual edits are never overwritten by sync.
- **Weekly schedule & offline timetable OCR:** Per-date class exceptions, custom events, confidence-scored offline Windows OCR / Android ML Kit timetable import (plus optional on-device vision, local server, or BYOK Gemini), desktop paste (`Ctrl+V`), and Android Share Sheet intake.
- **Quiet Hours, native surfaces & encrypted backups:** Deterministic 48h/24h/2h reminders, overnight Quiet Hours + Morning Digest, 3-state Win32 system tray, `Ctrl+K` Command Palette, Android home-screen widget, AES-256-GCM `.qradar` local backups, cross-device Google Drive `appDataFolder` merge, and SHA-256 verified GitHub Releases updates.
- **Celestial Observatory identity:** `Solar Dawn`, `Obsidian Night`, and `Pitch Black` themes with self-hosted `PlusJakartaSans` & `JetBrainsMono` and the custom Observatory Astrolabe icon suite (`assets/brand/`).

## Verification & Quality Gates
```bash
export PATH="$HOME/flutter/bin:$PATH"
./tool/check_loc.sh --strict          # 100% of lib/**/*.dart <= 300 LOC
python3 tool/build_icons.py --check   # Deterministic Windows/Android/Linux/Web icon kit
python3 tool/verify_site.py           # Static website links, CSP & a11y validation
flutter analyze --fatal-infos
flutter test
```

## Documentation & Blueprint
- Static showcase, downloads, and user guides: [`site/`](site/) (deployed via GitHub Pages).
- Engineering blueprint & 78-Use-Case V-Model traceability matrix: [`docs/blueprint/00-INDEX.md`](docs/blueprint/00-INDEX.md).
