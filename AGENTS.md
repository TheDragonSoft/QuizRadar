# QuizRadar v7.0

Single-codebase Flutter app (Windows Desktop + Android, iOS/Linux/macOS ready). Zero Web/PWA app (the separate static showcase/docs/download site in `site/` is strictly static).

## Grand Blueprint & SE Process (Read First)
QuizRadar v7.0 follows **Spec-Driven XP inside a Bounded RUP-V Lifecycle** documented in `docs/blueprint/`:
- **Always start at `docs/blueprint/00-INDEX.md`** — load only the 2–3 docs needed for your current slice (never dump the entire blueprint into one context).
- Pick work from `docs/blueprint/08-ROADMAP.md` (`M0` → `M8`) and read the owning Use Case spec in `docs/blueprint/use-cases/UC-XX-*.md` plus `03-DOMAIN-AND-DATA.md` / `04-ARCHITECTURE.md` / `05-DESIGN-AND-BRAND.md`.
- **No Spec, No Code:** Update the Use Case spec before implementing new behavior; write failing TDD tests/fixtures first; update `docs/blueprint/07-TRACEABILITY-MATRIX.md` before closing every slice.

## Feature Contracts (Tier 1+ — Mandatory Before Coding)
For any **Tier 1+** change (new feature, UI/UX interaction, gesture, sync/domain math, or stateful flow — skip only for Tier 0 single-file typos/config tweaks), load the `feature-contract` skill and lock a compact 4-layer contract in `docs/specs/` ([README](docs/specs/README.md), [Invariants](docs/specs/02-INVARIANTS.md)) via `agent-kit spec new <slug> --title "<Title>"` *before* writing code:
1. **UR → SR Decomposition:** Explicit `FR-*`, `NFR-*` (IME/keyboard type, non-blocking UI, `>= 48dp` targets, timeouts, R8/ProGuard), and cross-surface `INV-*` invariants.
2. **Total State Transition Table:** Every `(State × Event)` pair filled explicitly — zero blank or `TBD` cells (`No-op (reason)` when inapplicable).
3. **4-Part Loop Closure Gate:** Verify & check `[x]` all 4 halves (Interaction Loop, CRUD/Sync non-resurrection, Cross-Surface SSOT, Platform/Release Reality).
4. **V-Model Traceability & Real Validation:** Switch contract to `Status: Active`, reference every `FR-*`/`INV-*` in executable boundary/equivalence tests under `test/suites/` (`agent-kit spec check`), and validate real runtime behavior (Android device/ARTEMIS, Windows build, or live probe — green mocks alone are not validation).

## Core Rules
- **Keep it small & clean:** Target <= 300 lines per file. Split by feature, never create god-files.
- **Honesty Doctrine:** Never fabricate dates, rooms, times, or grades. Unknown values render as `—`. Inferred dates must carry an explicit `provenanceNote`.
- **Subject Names First:** Display full course/subject names (not raw course codes) as primary UI labels.
- **Privacy:** Local-first SQLite (`sqflite` / `sqflite_common_ffi`). Tokens/secrets stay strictly in OS secure storage (`flutter_secure_storage`), never in plaintext DB, backups, logs, or widgets. Never read, stage, or commit `gemini.key`.
- **Zero AI slop:** Elevate the Celestial Observatory identity (`Solar Dawn`, `Obsidian Night`, `Pitch Black`). No SaaS KPI card filler, no ALL-CAPS eyebrows, no modal stacks.
- **Git remote:** Push to `origin` (Forgejo) — auto-mirrors to GitHub.

## Tiered Design Council (Before Major Features or Redesigns)
Right-size pre-implementation planning to match scope instead of running a full 3-agent debate on every minor edit:
- **New screens, major redesigns, or cross-cutting architecture:** Draft a concrete plan and spawn **3 Gemini Neon (Medium)** specialists to debate via peer messaging until `CONSENSUS REACHED`:
  1. **UX & Flutter:** Consult `~/.gemini/config/skills/ui-ux-pro-max/SKILL.md` (`--domain ux` and `--stack flutter`) for accessibility, WCAG AA contrast, touch/keyboard ergonomics, responsive layouts, and Flutter lifecycle safety.
  2. **Visual & Copy:** Consult `.agents/skills/frontend-design/SKILL.md` and `~/.gemini/config/skills/taste-copywriting/SKILL.md` for Celestial Observatory restraint and plain, honest UI/notification/error copy. *(Skip `design-taste-frontend` — web-only.)*
  3. **Backend & Architecture:** Enforce this `AGENTS.md` (`<= 300 LOC/file`, Honesty Doctrine, local-first privacy, Windows + Android parity, and CI/build safety).
- **Single-domain slices:** Consult **only the relevant 1–2 specialists** (skip Visual & Copy on pure DB/parser/CI slices; skip Backend & Architecture on pure copy/theme tweaks).
- **Trivial bug fixes, copy edits, or workflow/config updates:** Skip the council and implement directly.

Implement only the agreed plan.

## Fresh Review Loop (After Non-Trivial Implementation)
Never self-approve non-trivial code changes. After `flutter analyze --fatal-infos` and `flutter test --concurrency=4` pass:
1. **Capture Screenshots (UI changes only):** Render real-font PNG screenshots (`PlusJakartaSans`, `JetBrainsMono`, `MaterialIcons`) covering affected desktop/mobile views and themes (`Solar Dawn`, `Obsidian Night`).
2. **Round 1 — Scoped Fresh Reviewers (with Spec-Breaker Mandate):** Launch fresh, unbiased read-only specialist reviewers (`Gemini Neon (Medium)`, zero shared history) **matching the affected domains** (1–3 roles from above), giving them the **Feature Contract** (if Tier 1+), diff, rendered screenshots (if UI), `docs/blueprint/09-REVIEW-CHECKLIST.md`, and the parent's exact `flutter analyze` / `flutter test` results + commit SHA. For Tier 1+ changes, include the **Spec-Breaker Mandate**: hunt for unhandled `(State × Event)` cells, missing complementary halves, cross-surface invariant drift, and mocked-away device/release gaps. **Read-only reviewers must not re-run `flutter test`**, and should use `09-REVIEW-CHECKLIST.md` instead of re-reading full `SKILL.md` guides on routine slices.
3. **Round 2+ — Targeted Sign-Off:** Fix every Critical, High, and Medium finding (plus relevant Low polish) and re-render affected screenshots. **Do not spawn 3 brand-new zero-history reviewers to confirm small fixes** — follow up *only* with the reviewer(s) who requested changes (or use 1 lightweight diff verifier on `Low`/`Flash`) until all active reviewers return `Verdict: Approve`.

## Compute & Context Hygiene
- **Model Tiering:** Run the main driver on `Gemini Neon (Medium)` by default; escalate to `High` only for complex architecture or deep debugging. Use `Low`/`Medium`/`Flash` for mechanical tasks (release bumps, changelogs, test boilerplate, sign-off re-checks). **Never fan out parallel `XHigh` subagents**, and do not fail over mechanical release/push turns onto tight third-party quota buckets.
- **Thread Context Cap:** Keep each thread scoped to **1 milestone (or <= 20–25 runs / ~300 items)**; start a fresh thread or run `/compact` before continuing long sessions.
- **Fast Inner Test Loop:** All test suites live under `test/suites/**/*_suite.dart` and run via 4 balanced shard entrypoints (`test/shard_*_test.dart`, verified by `python3 tool/check_test_shards.py`). Run targeted suites (`flutter test --no-pub test/suites/<affected>_suite.dart`) while iterating, and run `./tool/fast_check.sh` for the full parallel pre-commit gate. Capture UI screenshots in the same pass (`CAPTURE_M4_SCREENSHOTS=1 flutter test --no-pub test/shard_ui_test.dart`) instead of running tests twice.
- **Zero-Poll CI Monitoring:** Never wake an LLM thread repeatedly on timers just to poll `gh run view`. Wait on CI with a single background `gh run watch <run-id> --exit-status`.

## Verification & Windows Test Staging
```bash
./tool/fast_check.sh   # parallel quality gates + analyze + sharded `flutter test --no-pub --concurrency=4`
agent-kit perf run     # base-vs-head core benchmarks (parser, reconciliation, conflicts)
```
- **Performance Gate (`perf-gate`):** Thresholds live in `performance/thresholds.json` and `main` baselines in `performance/history.jsonl`; CI blocks PRs on median (`p50`) regression and posts a sticky report.
- Release binaries (`build-windows`, `build-android`) run in parallel with `test` on `v*` tags (with `publish-release` gated on all three) and on demand via `gh workflow run ci-release.yml`.
- Whenever a Windows CI build finishes for user testing, stage `quizradar-windows-x64` onto `DESKTOP-4OSJ6UT` at `C:\Users\ANXOMXR\Downloads\quizradar-windows-x64` (stop any running `quizradar.exe`, swap atomically, **do not launch**), then notify the user.
