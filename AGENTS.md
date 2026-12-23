# QuizRadar v6

Single-codebase Flutter app (Windows Desktop + Android, iOS/Linux/macOS ready). Zero Web/PWA.

## Core Rules
- **Keep it small & clean:** Target <= 300 lines per file. Split by feature, never create god-files.
- **Honesty Doctrine:** Never fabricate dates, rooms, times, or grades. Unknown values render as `—`. Inferred dates must carry an explicit `provenanceNote`.
- **Subject Names First:** Display full course/subject names (not raw course codes) as primary UI labels.
- **Privacy:** Local-first SQLite (`sqflite` / `sqflite_common_ffi`). Tokens/secrets stay strictly in OS secure storage (`flutter_secure_storage`), never in plaintext DB, backups, logs, or widgets. Never read, stage, or commit `gemini.key`.
- **Zero AI slop:** Elevate the Celestial Observatory identity (`Solar Dawn`, `Obsidian Night`, `Pitch Black`). No SaaS KPI card filler, no ALL-CAPS eyebrows, no modal stacks.
- **Git remote:** Push to `origin` (Forgejo) — auto-mirrors to GitHub.

## Design Council (Before Any Feature Implementation)
Before writing code for a new feature or redesign, draft a concrete implementation plan and spawn **3 Gemini Neon (Medium)** subagents to debate UI, UX, layout, copy, and backend via peer messaging until all three explicitly agree (`CONSENSUS REACHED`):
1. **UX & Flutter:** Consult `~/.gemini/config/skills/ui-ux-pro-max/SKILL.md` (`--domain ux` and `--stack flutter`) for accessibility, WCAG AA contrast, touch/keyboard ergonomics, responsive layouts, and Flutter lifecycle safety.
2. **Visual & Copy:** Consult `.agents/skills/frontend-design/SKILL.md` and `~/.gemini/config/skills/taste-copywriting/SKILL.md` for Celestial Observatory restraint and plain, honest UI/notification/error copy. *(Skip `design-taste-frontend` — web-only.)*
3. **Backend & Architecture:** Enforce this `AGENTS.md` (`<= 300 LOC/file`, Honesty Doctrine, local-first privacy, Windows + Android parity, and CI/build safety).

Implement only the agreed consensus plan.

## Fresh 3-Specialist Review Loop (After Implementation)
Never self-approve non-trivial changes. After `flutter analyze --fatal-infos` and `flutter test` pass:
1. **Capture Screenshots:** Render real-font PNG screenshots (`PlusJakartaSans`, `JetBrainsMono`, `MaterialIcons`) covering affected desktop/mobile views and themes (`Solar Dawn`, `Obsidian Night`).
2. **Dispatch 3 Fresh Reviewers:** Launch **3 fresh, unbiased read-only specialist reviewers** (`Gemini Neon (Medium)`, zero shared history) using the exact same three roles and skill sets above (**UX & Flutter**, **Visual & Copy**, **Backend & Architecture**), giving them the rendered screenshots and code diff.
3. **Iterate to Unanimous Sign-Off:** Fix every Critical, High, and Medium finding (plus relevant Low polish), re-render screenshots for visual changes, and run fresh sign-off re-checks until **all 3 reviewers return `Verdict: Approve`**.

## Verification & Windows Test Staging
```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter analyze --fatal-infos
flutter test
```
- Whenever a Windows CI build finishes for user testing, stage `quizradar-windows-x64` onto `DESKTOP-4OSJ6UT` at `C:\Users\ANXOMXR\Downloads\quizradar-windows-x64` (stop any running `quizradar.exe`, swap atomically, **do not launch**), then notify the user.
