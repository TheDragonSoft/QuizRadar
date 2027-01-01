# QuizRadar Feature Contracts (`docs/specs/`)

Every **Tier 1+** change (new feature, UI/UX interaction, gesture, sync/domain math, or stateful flow) locks a compact 4-layer **Feature Contract** here *before* coding starts, alongside the owning blueprint Use Case in [`docs/blueprint/`](../blueprint/00-INDEX.md).

| Tier | Scope | Required Artifact |
|---|---|---|
| **Tier 0** | Single-file typo, config tweak, trivial non-stateful fix | Regression test only (no contract file) |
| **Tier 1** | New feature, UX flow, gesture, state/sync/domain rule | `agent-kit spec new <slug> --title "<Title>"` -> `FEAT-NNN-<slug>.md` |
| **Tier 2** | Major architectural milestone or multi-surface overhaul | Update [`02-INVARIANTS.md`](02-INVARIANTS.md) + vertical-slice `FEAT-NNN-*.md` contracts |

## Required 4-Layer Contract Structure

1. **Requirements (`UR -> SR`):** Plain-English User Requirement decomposed into `FR-*`, `NFR-*` (IME/keyboard type, non-blocking UI, touch targets, permissions, timeouts, R8/ProGuard), and `INV-*` (cross-surface single source of truth).
2. **Total State Transition Table:** Every `(State × Event)` cell filled explicitly — **zero empty or `TBD`/`TODO` cells** (use `No-op (reason)` when inapplicable).
3. **Complementary-Half Loop Closure Gate:** All 4 checks answered and checked `[x]` (Interaction Loop, Data Lifecycle CRUD/Sync non-resurrection, Cross-Surface SSOT, Platform & Release Reality).
4. **Verification & Validation Matrix (V-Model):** Every `FR-*` and `INV-*` traced in executable boundary/equivalence tests under `test/suites/`, plus real-environment validation (Android/Windows/live probe) and a fresh **Spec-Breaker** review.

## Enforcement (`agent-kit spec check` / `./tool/fast_check.sh`)

When a contract status is `Active` (or `Verified`), `agent-kit spec check` blocks if:
1. Any cell in the **Total State Transition Table** is blank or `TBD`/`TODO`.
2. Any of the 4 **Loop Closure Gate** items is unchecked.
3. Any declared `FR-*` or `INV-*` ID lacks test traceability in `test/` (unless marked `[trace:manual]`).
