# QuizRadar v6

Single-codebase Flutter app (Windows Desktop + Android, iOS/Linux/macOS ready). Zero Web/PWA.

## Core Rules
- **Keep it small & clean:** Target <= 300 lines per file. Split by feature, never create god-files.
- **Honesty Doctrine:** Never fabricate dates, rooms, times, or grades. Unknown values render as `—`. Inferred dates must carry an explicit `provenanceNote`.
- **Privacy:** Local-first SQLite (`sqflite` / `sqflite_common_ffi`). Tokens/secrets stay strictly in OS secure storage (`flutter_secure_storage`), never in plaintext DB or Drive backups.
- **Zero AI slop:** Elevate the Celestial Observatory identity (`Solar Dawn`, `Obsidian Night`, `Pitch Black`). No SaaS KPI card filler, no ALL-CAPS eyebrows, no modal stacks.
- **Git remote:** Push to `origin` (Forgejo) — auto-mirrors to GitHub.

## Verification
```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter analyze
flutter test
```
