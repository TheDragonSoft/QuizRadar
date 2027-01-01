# QuizRadar v7.0 — Grand Engineering Blueprint (AI Routing Index)

> **Purpose:** Single source of truth for evolving QuizRadar from `v6.0.0` (working prototype) into **`v7.0.0`** (deep, resilient, polished native academic radar for Windows Desktop + Android, plus its static showcase/docs/download website).
>
> **How AI Agents Must Use This Directory:** Never load every blueprint file into one context window. Read this index first, then load **only the 2–3 files** required for your current task.

---

## Document Map

| File | Scope | Read When… |
|---|---|---|
| [01-CHARTER.md](01-CHARTER.md) | Vision, v6→v7 diagnosis, measurable goals, **explicit Non-Goals**, Release Definition of Done (Start & End). | Starting a milestone, evaluating scope creep, or checking release readiness. |
| [02-PROCESS.md](02-PROCESS.md) | **AI-Native SE Model** (Spec-Driven XP inside a Bounded RUP-V Lifecycle), slice workflow, TDD, Design Council & 3-Specialist Review rules. | Planning any feature slice, running reviews, or onboarding a new agent session. |
| [03-DOMAIN-AND-DATA.md](03-DOMAIN-AND-DATA.md) | Entity-Relationship model, SQLite v2 migration & indexes, entity state machines, Honesty & Privacy invariants, **Gold Fixture Corpus**. | Touching `lib/core/models/`, `lib/core/db/`, `lib/core/diff/`, `lib/core/parse/`, or `test/fixtures/`. |
| [04-ARCHITECTURE.md](04-ARCHITECTURE.md) | C4 diagrams, `<= 300 LOC` modularization map (breaking up v6 god-files), Riverpod state architecture, Windows/Android parity matrix. | Refactoring modules, wiring providers/controllers, or working on `lib/platform/`. |
| [05-DESIGN-AND-BRAND.md](05-DESIGN-AND-BRAND.md) | **Celestial Observatory** design system (`Solar Dawn`, `Obsidian Night`, `Pitch Black`), typography, complete **Icon & Brand Asset Kit**, motion, UX copy rules. | Touching `lib/theme/`, `lib/ui/`, `assets/`, app icons, tray icons, or copy. |
| [06-WEBSITE-AND-RELEASE.md](06-WEBSITE-AND-RELEASE.md) | Static showcase + downloads + docs website (`site/` on GitHub Pages — zero Web/PWA app), packaging (Windows MSIX/ZIP, Android APK), release pipeline. | Building `site/`, icons/screenshots for release, or `.github/workflows/`. |
| [07-TRACEABILITY-MATRIX.md](07-TRACEABILITY-MATRIX.md) | Live V-Model matrix: `Goal → Use Case → Modules → Unit/Fixture Tests → Golden Screenshots → Status`. | Starting a slice, finishing a slice (must update status), or auditing v7.0 exit criteria. |
| [08-ROADMAP.md](08-ROADMAP.md) | Bounded **Start-to-End Milestones (`M0` → `M8`)** with explicit entry criteria, deliverables, and exit gates. | Choosing the next slice to execute or tracking overall v7.0 progress. |
| [09-REVIEW-CHECKLIST.md](09-REVIEW-CHECKLIST.md) | Compact specialist review checklist (UX/Flutter, Visual/Copy, Backend/Privacy). | Running routine scoped Round 1/2 reviews without re-reading full skill guides. |
| [use-cases/UC-00-CATALOG.md](use-cases/UC-00-CATALOG.md) | Master catalog of all **78 atomic Use Cases** grouped into 11 modular subsystem files (`01` through `11`) with exact inputs, flows, exceptions, and tests. | Selecting or implementing any user-facing or background capability. |
| [../specs/README.md](../specs/README.md) | **4-Layer Feature Contracts** (`agent-kit spec new` / `agent-kit spec check`): `UR -> SR`, Total State Transition Table, 4-part Loop Closure Gate, and V-Model traceability. | Before coding **any Tier 1+ feature, UX interaction, or stateful/domain change**. |
| [../specs/02-INVARIANTS.md](../specs/02-INVARIANTS.md) | Cross-surface domain & platform invariants (`INV-01`–`INV-12`: untimed/TBA semantics, `slotCount > 0`, sync idempotency, URL/IME errors, R8/OCR, secret isolation). | Locking invariants in any `FEAT-NNN-*.md` contract or auditing cross-screen consistency. |

---

## Quick Task-to-Doc Routing for AI Agents

- **Implementing a Tier 1+ Feature / UX Flow / Use Case (`UC-XX.Y`):** Lock a 4-layer contract first (`agent-kit spec new <slug> --title "<Title>"` in `docs/specs/`), check `docs/specs/02-INVARIANTS.md`, and read `02-PROCESS.md` + owning `use-cases/XX-*.md` + relevant section of `03-DOMAIN-AND-DATA.md` (and `05-DESIGN-AND-BRAND.md` if UI).
- **Fixing a parser / OCR / diff / reconciliation bug:** Read `03-DOMAIN-AND-DATA.md` + `use-cases/07-timetable-ocr-and-intake.md` or `08-resolution-reconciliation-conflicts.md` + inspect `test/fixtures/corpus/`.
- **Breaking down a v6 god-file (>300 LOC):** Read `04-ARCHITECTURE.md` (Section 3: Refactoring Map) + `02-PROCESS.md`.
- **Designing UI, icons, themes, or empty states:** Read `05-DESIGN-AND-BRAND.md` + the owning `UC-XX` file.
- **Working on the static website or CI release:** Read `06-WEBSITE-AND-RELEASE.md` + `08-ROADMAP.md`.
- **Auditing release readiness:** Read `01-CHARTER.md` (Exit Gate) + `07-TRACEABILITY-MATRIX.md`.

---

## Core Governing Doctrines (Inherited from `AGENTS.md`)

1. **Deeper, Not Bigger:** Reject feature bloat; deepen reliability, honesty, edge-case handling, and craft inside the academic radar domain.
2. **Honesty Doctrine:** Never fabricate dates, times, rooms, weights, or grades. Unknown values render as `—`. Every inferred or resolved value carries an explicit `provenanceNote` and confidence tier.
3. **Subject Names First:** Full course/subject names are always the primary label; raw course codes are secondary metadata.
4. **Local-First Privacy:** SQLite on-device; tokens/secrets strictly in OS secure storage (`flutter_secure_storage`), never in DB, logs, exports, or backups. Zero cloud backend.
5. **Small, Clean Modules:** Hard target `<= 300 LOC/file`. Every v6 god-file is explicitly scheduled for decomposition in `04-ARCHITECTURE.md`.
6. **Unanimous Quality Gate & Feature Contracts:** Every Tier 1+ feature/UX change locks a 4-layer Feature Contract (`docs/specs/FEAT-NNN-*.md`, verified via `agent-kit spec check`), ships with boundary/equivalence TDD tests tracing `FR-*`/`INV-*`, real-environment validation, real-font golden screenshots (for UI changes), and unanimous `Approve` from scoped fresh specialist reviewers (including the Spec-Breaker mandate).
