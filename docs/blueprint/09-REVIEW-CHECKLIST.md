# QuizRadar — Compact Review Checklist

Use this checklist for scoped Round 1/2 reviews instead of re-reading full skill guides unless a deep audit is specifically requested.

## 1. UX & Flutter
- **Contrast & Typography:** WCAG AA (`>= 4.5:1` body, `>= 3:1` large/icons) in both `Solar Dawn` and `Obsidian Night`; tabular numerals (`JetBrainsMono`) for times, countdowns, and scores; `PlusJakartaSans` for prose/headers.
- **Ergonomics & Layout:** `>= 48dp` mobile tap targets; zero `RenderFlex` overflow at `360x800` (mobile) and `1280x800` (desktop); keyboard focus traversal & Escape-to-dismiss on desktop dialogs/sheets.
- **Flutter Lifecycle Safety:** Check `mounted` before `setState` / `Navigator` / `ScaffoldMessenger` across async gaps; dispose controllers/timers/listeners; avoid heavy work inside `build()`.

## 2. Visual & Copy
- **Celestial Observatory Identity:** Calm, disciplined hierarchy across `Solar Dawn` and pure-black `Obsidian Night`. Zero SaaS KPI card filler, zero ALL-CAPS eyebrows, zero stacked modals.
- **Subject Names First:** Full course/subject names are primary labels (raw course codes secondary/muted only).
- **Plain, Honest Copy:** Short ordinary phrasing for buttons, empty states, notifications, and errors. Errors explain what happened and the next concrete action — never raw stack traces or generic "Something went wrong".

## 3. Backend, Privacy & Architecture
- **File Size (`QG-LOC`):** Every production file under `lib/` is `<= 300 LOC`; split cleanly by feature.
- **Honesty Doctrine:** Never fabricate dates, rooms, times, or grades. Unknown values render as `—`; inferred dates carry an explicit `provenanceNote`.
- **Local-First Privacy:** SQLite stays local; OAuth/Moodle/API secrets stay strictly in `flutter_secure_storage` (never DB, `.qradar` backups, logs, or widgets). Never stage or read `gemini.key`.
- **Cross-Platform & Test Hygiene:** Preserve Windows + Android parity; keep tests sharded under `test/suites/` and registered in `test/shard_*_test.dart`; never re-run `flutter test` from read-only review subagents.
