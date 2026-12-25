# 02 — Software Engineering Process Model (AI-Native RUP-V + XP)

> **Lifecycle Phase:** Phase 1 — Inception
> **Purpose:** Define *how* human (Navigator / Product Owner) and AI agents (Driver / Specialists) execute QuizRadar v7.0 reliably across dozens of sessions without context drift or quality decay.

---

## 1. Why This Hybrid Process Model?

Standard SE models assume human teams sharing informal office memory. AI agents operate in **stateless sessions** with **finite context windows** and **high execution speed**—which amplifies both good specifications and vague ones.

QuizRadar v7.0 adopts **Spec-Driven XP inside a Bounded RUP-V Lifecycle**:

```mermaid
flowchart LR
    subgraph P1["Phase 1: Inception"]
        A1["Charter & Scope Lock"] --> A2["Non-Goals & Exit Gate"]
    end
    subgraph P2["Phase 2: Elaboration"]
        B1["Cockburn Use Cases"] --> B2["Domain & Schema v2"]
        B2 --> B3["Gold Fixture Corpus"]
        B3 --> B4["Design, Icons & Web Spec"]
    end
    subgraph P3["Phase 3: Construction (XP Slices)"]
        C1["Select 1-2 UCs"] --> C2["Design Council Debate"]
        C2 --> C3["TDD: Write Tests & Fixtures"]
        C3 --> C4["Implement (<=300 LOC/file)"]
        C4 --> C5["Golden Screenshots"]
        C5 --> C6["Scoped Fresh Review"]
        C6 -->|"Fix findings"| C4
        C6 -->|"Unanimous Approve"| C7["Update Traceability Matrix"]
        C7 -->|"Next Slice"| C1
    end
    subgraph P4["Phase 4: Transition"]
        D1["V-Model Audit"] --> D2["Windows + Android QA"]
        D2 --> D3["Website & Icons Final"]
        D3 --> D4["Tag v7.0.0 Release"]
    end

    P1 --> P2 --> P3 --> P4
```

### What Each Classical SE Model Contributes

| Source Model | Practice Adopted | Why It Solves an AI Agent Failure Mode |
|---|---|---|
| **RUP** | 4 bounded phases (Inception → Elaboration → Construction → Transition), Use-Case Driven | Gives the project a real **Start** and **End** and anchors every line of code to an explicit user need. |
| **Spiral** | Risk-first ordering in Elaboration & early Construction | Eliminates scary architectural risks (schema migration, cross-source reconciliation, OCR accuracy) before UI polish. |
| **V-Model** | 1:1 traceability from Goal → Use Case → Module → Test/Fixture → Golden Screenshot | Provides an **objective, executable oracle** so AI never declares "done" based on vibes. |
| **Extreme Programming (XP)** | Short vertical slices, TDD, continuous refactoring (`<=300 LOC`), CI on every push, Human Navigator + AI Driver | Keeps every agent session small enough to fit cleanly in context with immediate test feedback. |

---

## 2. Role Division (Human vs. AI Agents)

- **You (Navigator / Architect / Product Owner):**
  - Approves phase gates (`Inception`, `Elaboration`, `Transition`), non-goals, visual/brand direction, and real-world Windows/Android acceptance testing.
  - Supplies real anonymized university samples (emails, timetables, Moodle quirks) to grow the Gold Fixture Corpus.
- **Primary Coding Agent (Driver):**
  - Reads `00-INDEX.md` + the slice's exact 2–3 blueprint docs before touching code.
  - Executes the XP Vertical Slice Loop strictly in order.
  - Updates `07-TRACEABILITY-MATRIX.md` after every merged slice.
- **Tiered Design Council (Before Major Features or Redesigns):**
  - Per [AGENTS.md](../../AGENTS.md): Full 3-specialist peer debate (**UX & Flutter**, **Visual & Copy**, **Backend & Architecture**) for new screens, major redesigns, or cross-cutting architecture; 1–2 relevant specialists for single-domain slices; skipped for trivial bug/config fixes.
- **Fresh Review Panel (After Non-Trivial Implementation):**
  - Round 1 uses fresh, zero-history read-only reviewers scoped to affected domains (receiving code diff, parent test results, and real-font PNG screenshots for UI changes — reviewers never re-run `flutter test`). Round 2+ follows up *only* with reviewer(s) who requested changes until unanimous `Verdict: Approve`.

---

## 3. The Atomic Work Unit: The XP Vertical Slice

Every Construction task implements **1 Use Case (or 1 cohesive refactor milestone)** using this exact 8-step state machine:

```mermaid
stateDiagram-v2
    [*] --> ContextLoad: Read 00-INDEX + UC-XX + Domain/Design doc
    ContextLoad --> Council: Draft slice plan & run Tiered Design Council
    Council --> RedTests: Write failing unit/fixture/widget tests (V-Model right side)
    RedTests --> Build: Implement clean modules (<=300 LOC/file)
    Build --> Verify: flutter analyze --fatal-infos && flutter test --concurrency=4
    Verify --> Build: Failure
    Verify --> Screenshots: Render real-font PNGs (UI slices only)
    Screenshots --> Review: Dispatch scoped fresh read-only reviewers
    Review --> Build: Any Critical/High/Medium finding
    Review --> CloseSlice: Unanimous Verdict Approve
    CloseSlice --> [*]: Update 07-TRACEABILITY-MATRIX.md + commit to origin
```

### Hard Rules Per Slice
1. **No Spec, No Code:** If a behavior or edge case isn't specified in `docs/blueprint/use-cases/UC-XX`, update the spec first, then code.
2. **Test-First for Core Logic:** Parsers, reconciliation, diffing, schema migrations, and planner rules **must** have failing tests/fixtures committed or written before implementation.
3. **Boy Scout Rule for God-Files:** Never add new code to a >300 LOC v6 file. If a slice touches a god-file listed in `04-ARCHITECTURE.md`, extract the clean target module first.
4. **Honesty Audit on Every PR:** Verify no default/placeholder dates, no silent error swallowing, no secrets outside `flutter_secure_storage`, and full subject names rendered first.
5. **Traceability Update Mandatory:** A slice is incomplete until its row in [07-TRACEABILITY-MATRIX.md](07-TRACEABILITY-MATRIX.md) records the exact test files, fixture IDs, and status (`Implemented` / `Verified`).

---

## 4. V-Model Verification Levels

| Left Side (Specification) | Right Side (Verification Oracle) | Automation Tool |
|---|---|---|
| `01-CHARTER.md` Goals & Exit Gate | Release QA Checklist + Real Device Check (Win11 + Android) | Manual + CI Release Artifacts |
| `use-cases/UC-XX-*.md` Flows & Extensions | Widget & Integration Tests + Real-Font Golden Screenshots | `flutter test` + Golden Runner |
| `03-DOMAIN-AND-DATA.md` Schemas & Invariants | SQLite v1→v2 Migration Tests + State Machine Unit Tests | `flutter test` (in-memory FFI) |
| `03-DOMAIN-AND-DATA.md` Gold Fixture Corpus | Automated Corpus Precision/Recall Benchmark Suite | `test/corpus/` benchmark tests |
| `04-ARCHITECTURE.md` Module & LOC Rules | Static Analysis + LOC Guard Script (`<=300 LOC/file`) | `flutter analyze --fatal-infos` + CI script |
| `05-DESIGN-AND-BRAND.md` Visual & A11y Rules | Scoped Specialist Screenshot Review + Contrast/Typography Checks | Scoped Fresh Review Panel |

---

## 5. Context & Compute Hygiene Rules for AI Sessions

To prevent context rot and quota exhaustion over multi-milestone builds:
- Keep every blueprint file **focused and modular** (target <= 300 lines; split by Use Case).
- **1 thread per milestone (or <= 20–25 runs / ~300 items):** Never stack multiple milestones (`M1–M8`) into a single thread. Start a fresh thread or run `/compact` before context grows large.
- Start each new session by reading **only** `00-INDEX.md` and `08-ROADMAP.md` to pick the next slice, then open the slice's specific `UC-XX` file.
- **Model tiering:** Use `Gemini Neon (Medium)` by default; reserve `High` for complex architecture/debugging; use `Low`/`Medium`/`Flash` for mechanical tasks and targeted sign-offs; never fan out parallel `XHigh` subagents.
- **Fast inner loop:** Keep test suites in `test/suites/**/*_suite.dart` registered in the 4 `test/shard_*_test.dart` entrypoints (`python3 tool/check_test_shards.py`). Run targeted `flutter test --no-pub test/suites/<affected>_suite.dart` during iteration and `./tool/fast_check.sh` for the final pre-commit gate. Use `docs/blueprint/09-REVIEW-CHECKLIST.md` for routine scoped reviews and monitor remote CI with a single background `gh run watch <run-id> --exit-status`.
- Store architectural decisions that change during implementation directly in the owning blueprint doc (never leave decisions buried only in chat transcripts).
- Push small, clean, green commits to `origin` (Forgejo) after every verified slice.
