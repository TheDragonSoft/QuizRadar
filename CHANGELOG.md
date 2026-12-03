# Changelog

All notable changes to QuizRadar will be documented in this file.

## [5.22.0] — 2026-12-03

### 🤝 Agent & Contributor Summaries

- **[web]** Stage 2 PR 4: Day-1 onboarding progressive disclosure (collapsing advanced Moodle portal/iCal URLs under a disclosure section) and post-enrollment 1-tap Course Pack viral share prompt in Onboarding Step 3.

- **[core, desktop, web, android]** Stage 2 PR 3: WhatsApp/Telegram/Discord screenshot, PDF, and forwarded-text announcement ingest across Rust core, Desktop Tauri, Web/PWA (QuickCaptureModal + Ctrl+V paste), and Android Share Sheet (ACTION_SEND text/plain, image/*, application/pdf).

### 🚀 New Features

- `2fa228f` feat(stage2): WhatsApp/Telegram/Discord screenshot & forwarded-text ingest (#59)
- `891db42` feat(stage2): onboarding progressive disclosure & 1-tap classmate share prompt (#58)

### 🔧 Maintenance, Docs & Tests

- `acbda85` Merge remote-tracking branch 'github/main' into chore/sync-forgejo-main-20261203

## [5.21.0] — 2026-11-24

### 🤝 Agent & Contributor Summaries

- **[desktop, android, web, docs, ci]** Rotate bundled Google OAuth client IDs to project quizradar-511922 across Desktop, Android, Web/PWA, and docs/OAUTH-VERIFICATION.md, and move the Desktop Google client secret out of git into build-time injection from GitHub Actions secret QUIZRADAR_GOOGLE_CLIENT_SECRET.

- **[core, desktop, web, android, docs, ci]** Stage 1 PR 3: OAuth Verification & First-Party Client Readiness — hosts same-domain /privacy/ (with verbatim Google API Services User Data Policy Limited Use disclosure & scope justification table) and /terms/ pages on apps/landing/, updates PRIVACY.md, adds CASA Tier 2 & Microsoft Entra multi-tenant submission runbook (docs/OAUTH-VERIFICATION.md), adds cross-platform Microsoft Entra GUID validation & build-time multi-tenant injection across Core, Desktop, Android (BuildConfig + OAuthManager + EngineFfiTokens + BackgroundScanWorker), Web/PWA (subpath-safe SPA redirect URI), and CI release/pages workflows.

- **[core, desktop, web, android, docs]** Stage 1 PR 1: Multi-Syllabus PDF/Photo Importer (1-6 docs) and 1-Tap Shareable Course Pack links (#course= HTTPS URL, quizradar://course?d= deep link, QR code) across Rust core, Desktop Tauri, Web/PWA, and Android native; recorded 2026-11-21 Trial AI Relay maintainer override in AGENTS.md.

- **[core, desktop, web, android, tooling, docs]** Stage 1 PR 2: Stateless Zero-Key Trial AI Relay Cloudflare Worker and opt-in starter AI routing across Rust core, Desktop Tauri, Web/PWA, and Android native (BYOK always wins, verbatim 05 §5.1 consent preserved).

- **[web, tooling, docs]** Stage 2 PR 2: First-party zero-PII diagnostics Cloudflare Worker (workers/diagnostics-relay), opt-out client funnel + sanitized crash reporter (apps/web/src/lib/diagnostics.ts), Settings toggle, 2026-11-22 AGENTS.md override, and PRIVACY.md disclosure.

- **[ci]** Fix the Windows desktop release leg: the v5.20.0 tag build failed the 'require updater signing credentials' guard with a PowerShell ParserError because the step is written in bash (if [ -z ...]) but release.yml's desktop job declares no default shell, so windows-latest ran it under pwsh. The TAURI_SIGNING_PRIVATE_KEY secret is present and masked in the run log - the guard never got to evaluate it. Set defaults.run.shell=bash for the whole desktop job (macOS/Linux were already bash by default; the one pwsh step, Stage Windows Portable ZIP, keeps its explicit shell: pwsh override).

- **[ci, docs]** Make the version-bump rollup self-healing: when the direct push to main is rejected by branch protection (GH006, every post-merge rollup since required checks landed), push the rollup commit to chore/release-rollup-v<next> and open a release PR instead of failing the run - the reviewed release-PR path is already proven (v5.19.2 via #47, v5.20.0 via #49). No tag is created in that path (the rollup commit is not on main yet); the following post-merge run tags it. Also record the Node 22 toolchain floor in AGENTS.md §5 (Astro 7 requires >= 22.23.4; enforced by engines and CI pins since #45).

- **[ci]** Fix the tag-only rollup path in version-bump.yml: the 'Tag unreleased version' step creates an annotated tag without configuring a git identity, so any push to main that needs tagging but carries no pending fragment work (exactly the state after merging a release PR) fails with git exit 128 'empty ident name' - observed on the post-#49 run 44840466884. Configure the github-actions[bot] identity in that step. Note: v5.20.0 was tagged manually at e6e0f65 to unblock the release pipeline, so this fix prevents recurrence only. Separate open question for the maintainer: the direct-push rollup path ('Commit, tag & push release rollup to main') is rejected by branch protection (GH006) on every run - either allow a github-actions[bot] bypass or change the step to open a release PR.

- **[web, tooling]** Complete the vitest 4.1.11 migration on top of the dependabot bump: vitest 4 removed coverage.all (untested files are now always included, which is what all: true asked for) and pool/poolOptions (defaults are the equivalent worker-thread, per-file-isolated, parallel configuration) - both blocks replaced in apps/web/vite.config.ts with explanatory comments. Verified locally under vitest 4: apps/web suite 49 files / 458 tests green, tooling meta-tests 5 files / 45 tests green, landing 8 tests green, web typecheck (app + node configs) clean, prettier clean.

### 🚀 New Features

- `fb0eada` feat(stage2): privacy-first zero-PII diagnostics worker & opt-out client funnel (#60)
- `628f16c` feat(stage1): OAuth verification compliance pages & multi-tenant Microsoft client plumbing (#56)
- `a604e51` feat(stage1): zero-key trial AI relay worker & opt-in starter AI routing (#55)
- `e3d1070` feat(stage1): multi-syllabus PDF/photo importer & 1-tap shareable course packs (#54)

### 🔧 Maintenance, Docs & Tests

- `37ea252` chore(auth): update Google OAuth clients to quizradar-511922 & build-time desktop secret (#57)

## [5.20.0] — 2026-11-20

### 🤝 Agent & Contributor Summaries

- **[tooling, ci]** Astro 7 requires Node >=22.23.4; bump every setup-node pin (ci, pages, performance, pr-ui-screenshots, release, version-bump) from 20 to 22 and root engines to >=22.23.4 so the dependabot astro 5.18.2 -> 7.4.7 upgrade passes typecheck. Landing verified locally on astro 7: astro sync + tsc clean, 8/8 vitest, static build complete.

- **[web, desktop, android, tooling, docs]** Harden performance CI harnesses: retry Android ADB device-offline transients and time desktop native IPC as an in-page median of five round trips to remove automation jitter; document both measurement details.

- **[core, desktop, web, android, docs]** Add ephemeral on-demand Desktop LAN HTTPS device pairing (`quizradar://lan?...`) and consolidate peer sync & QR encoding into pure Rust `core/`:

  - **Core (`core/src/sync/`)**: Implement ISO/IEC 18004 QR matrix encoding, typed two-stage `BackupPayload` compaction, raw-DEFLATE `quizradar://pair` codec (`miniz_oxide = "0.8"`, already in `Cargo.lock`), and SSRF-safe private-IPv4 `quizradar://lan` URI validation once in pure Rust, exported via both UniFFI (Android) and WASM (Web/PWA).
  - **Desktop (`apps/desktop/src-tauri/src/lan_pair.rs`)**: Add on-demand ephemeral TLS pairing (`start_lan_pair_session` / `stop_lan_pair_session`) using per-session self-signed X.509 certificates (`rcgen = "0.13"` with `rustls`/`tokio-rustls` already in `Cargo.lock`) whose SHA-256 fingerprint is pinned in the QR code plus a single-use 256-bit bearer token; merges bidirectionally in one scan with no 2.9 KB cap and auto-closes after 1 sync or 5 minutes. Record the 2026-11-20 maintainer override in `AGENTS.md`.
  - **Android (`apps/mobile-android/`)**: Add `LanPairClient.kt` (pinned SHA-256 `X509TrustManager` over `HttpsURLConnection`, preserving `usesCleartextTraffic="false"`), `quizradar://lan` deep-link intent filter and `MainActivity` routing, thin UniFFI facades for `QrCodeEncoder.kt` and `PairSyncCodec.kt` (removing ~700 LOC of duplicated Kotlin logic), and tap-to-enlarge full-width QR dialog with temporary screen brightness boost in `SettingsScreen.kt`.
  - **Web / Desktop UI (`apps/web/`)**: Add Instant Local Wi-Fi Sync panel in `CloudSyncModal.tsx` with live countdown and Tauri event listeners, live webcam QR scanner (`getUserMedia`) + pure-JS `jsqr` (`1.4.0`) fallback decoder so Android-to-Desktop/Firefox scanning works without `BarcodeDetector`, tap-to-enlarge QR lightbox, and end-to-end `jsQR` + Rust WASM bit-for-bit decode verification tests.

- **[core, web]** Gate the new sync module (QR matrix, pair codec, LAN URI parse) plus its miniz_oxide dependency behind a cargo feature: core gains default=[sync,uniffi] with sync=[dep:miniz_oxide], lib.rs and the six UniFFI exports are cfg(feature=sync)-gated, and the wasm bindings crate explicitly opts in. Rationale: the performance sampler builds quizradar-core with default-features=false, and with sync compiled in unconditionally the Linux release codegen for store/planner hot paths shifted +13-22% (reproduced on two CI runners with zero-overlap sample distributions; not reproducible on Windows). Gating returns the sampler's codegen to exact-main while every product shell keeps the feature.

### 🚀 New Features

- `01ba896` feat(sync): add ephemeral Desktop LAN HTTPS pairing and unify QR/pair sync in Rust core (#46)

### 🔧 Maintenance, Docs & Tests

- `7e07343` chore(deps): bump astro from 5.18.2 to 7.4.7 (#45)

## [5.19.2] — 2026-11-20

### 🤝 Agent & Contributor Summaries

- **[core, web, desktop, android, tooling, docs, ci]** Add tested four-surface performance regression gate (core/web/Android staging/Windows desktop), retire live Gemini timing test while preserving the 54-case eval, add academic property and CI validator tests, make Android emulator smoke real, enforce release signing/tag/ABI validation, and document the durable testing rework handoff. Bend was evaluated and not adopted.

### 🔧 Maintenance, Docs & Tests

- `ebedc3b` test(ci): add cross-platform performance regression gates (#42)

## [5.19.1] — 2026-11-20

### 🤝 Agent & Contributor Summaries

- **[web, android]** Harden serverless `quizradar://pair` QR code pairing across Web/Desktop and Android: resolve the `PairSyncCodec.kt` conflict with `main` (fixing a JSON-corruption bug in `main`'s truncation helper), upgrade compaction on both Web and Android to a two-stage strategy targeting real `BackupPayload` fields (lossless removal of `null` and derived `google_cal_url`/`conflict_warning`/`display_time` fields first, then verbose `ai_study_plan`/`raw_text` stripping and UTF-16/escape-safe truncation of `ai_inference_note`/`snippet`/`notes` across assessments and custom events), drain Web `CompressionStream`/`DecompressionStream` concurrently to prevent Chromium >64KB backpressure deadlocks, close scanned `ImageBitmap` handles in `CloudSyncModal`, move Android deflate/QR matrix encoding off the main thread without double-encoding, render the Android pairing QR card inline with integer-snapped Canvas modules and non-clipping compact row buttons, and expand unit/UI-capture regression coverage.

### 🐛 Fixes & Performance

- `45d67dc` fix(web,android): harden QR code pairing compaction, stream drain, and inline Android UI (#40)

## [5.19.0] — 2026-11-20

### 🤝 Agent & Contributor Summaries

- **[android, docs]** Improve Android shake-to-feedback capture, privacy redaction, sensor fusion, and dictation: capture screenshots via API 26+ PixelCopy (with software fallback) and off-main-thread PNG encoding; decode preview and inbox thumbnails asynchronously off the main thread; add an interactive finger-drag screenshot redaction dialog that permanently burns opaque black marks into screenshot.png before sharing; prefer hardware-fused TYPE_LINEAR_ACCELERATION with TYPE_ACCELEROMETER fallback; add opt-in speech-to-text dictation into the report text box with honest unavailable fallback; and fix rounded-rectangle clipping (extraSmall 12dp) on screenshot previews, inbox thumbnails, and banners.

### 🚀 New Features

- `7935f96` feat(android): add PixelCopy capture, screenshot redaction, linear-accel shake, and dictation (#44)

## [5.18.0] — 2026-11-20

### 🤝 Agent & Contributor Summaries

- **[android, docs, ci]** Add native shake-to-feedback for debug, staging, and GitHub release APKs with a persistent multi-issue inbox. Each report keeps its own ID, screenshot, written note, and optional voice recording; save multiple issues, review/play/delete them in Settings, then export all as one ZIP with batch-index.md, batch-manifest.json, and isolated issue directories. Preserve single-issue sharing, privacy review, no automatic upload, release inclusion, Help/FAQ, short PR Authoring Model field, and dialog-aware Robolectric UI captures. Hardened in PR review: ViewModel-backed rotation survival, ModalBottomSheet discard-cancel recovery, separate save/share progress states, cold-start deep link layout deferral, accurate screen reporting, sliding-window/rate-independent shake detection, synchronized inbox store that clears damaged entries and preserves per-issue build info, subsampled thumbnails, inbox voice playback, 3-minute recording cap, stale cache pruning, and tightened FileProvider package-only path.

### 🚀 New Features

- `a4bcc77` feat(android): add shake-to-feedback reports (#43)

## [5.17.1] — 2026-11-18

### 🤝 Agent & Contributor Summaries

- **[core, web, android]** Correct rescheduled announcement dates, require timely timed study blocks before suppressing conflicts, retain explicit ICS venues, and emit exclusive all-day Google Calendar end dates; align conflict fixtures with the corrected semantics and make Android QR compaction linear instead of regex-backtracking.

### 🐛 Fixes & Performance

- `0f3517d` fix(core): harden assessment scheduling correctness (#41)

## [5.17.0] — 2026-11-18

### 🚀 New Features

- `5fd904c` feat(web,android): add ISO/IEC 18004 QR code device pairing for quizradar://pair [skip-note]

### 🔧 Maintenance, Docs & Tests

- `c335b44` docs(repo): refresh README, architecture docs, landing copy, and ktlint for v5.16.0 [skip-note]

## [5.16.0] — 2026-11-18

### 🤝 Agent & Contributor Summaries

- **[core, desktop, web, android]** Add multiple course codes/aliases per course and assessment course reassignment with optional alias recording.

- **[core, web, desktop, android, docs]** Clear technical backlog in STATUS.md, implement serverless two-way peer sync (quizradar://pair?d=...) across Core/Desktop/PWA/Android, and add docs/ROADMAP-COMMERCIAL.md for future E2EE sync-server and commercial plans

- **[ci]** Fix android-emulator CI job in .github/workflows/ci.yml so gradlew runs from apps/mobile-android instead of failing with ./gradlew: not found across per-line sh -c invocations.

- **[ci, web]** Refresh stale Playwright visual baselines in apps/web/e2e-baselines/ and upload visual diff artifacts on failure in .github/workflows/ci.yml.

- **[android]** Keep Android scan completion toast concise (counts and per-source status only) by omitting verbose diagnostic notes that already live in lastScanReport.

- **[core, web]** Prioritize gemini-3.8-flash first in the Flash model ladder (core and PWA browser adapter) and preserve earlier 503 congestion errors instead of letting a trailing retired-model 404 (gemini-2.5-flash) overwrite them.

### 🚀 New Features

- `d37c053` feat(core,web,desktop,android): support multiple course codes/aliases and assessment course reassignment
- `318d066` feat(sync): clear technical backlog, add serverless quizradar://pair sync, and add commercial roadmap

### 🐛 Fixes & Performance

- `57cbc96` fix(android): keep scan completion toast concise without diagnostic notes
- `8b1bafb` fix(web): fix assessment_id in rpcAdapter and add Android peer sync UI capture
- `c86d128` fix(ai): prioritize gemini-3.8-flash and preserve 503 errors over retired-model 404s
- `214cbcb` fix(ci,web): fix pnpm action version conflict and saveGrade argument in merge_sync_payload

### 🔧 Maintenance, Docs & Tests

- `e7499f2` Merge pull request #34 from TheDragonSoft/feat/serverless-sync-and-backlog-cleanup
- `eb7ea69` chore(merge): resolve conflicts between PR #34 and PR #35
- `8e3b1c0` Merge remote-tracking branch 'origin/feat/course-aliases-and-reassignment' into chore/verify-merges
- `dbd7e89` Merge remote-tracking branch 'origin/fix/gemini-model-ladder' into chore/verify-merges
- `94b571c` Merge remote-tracking branch 'origin/fix/concise-sync-toast' into chore/verify-merges
- `8d1d475` Merge remote-tracking branch 'origin/fix/ci-visual-baselines' into chore/verify-merges
- `9641b3e` chore(web): update Playwright visual baselines from ubuntu-latest CI
- `ac08e36` ci(web): upload visual baseline diffs on failure and refresh baselines
- `175dc9a` ci(android): invoke gradlew with -p apps/mobile-android in emulator runner
- `f760f68` test(android): capture new course aliases and assessment reassignment sheets
- `521b5e9` docs(ci): require embedded UI screenshots in PR template
- `7a8d436` ci(screenshots): render Desktop and no-emulator Android UI screenshots on UI PRs

## [5.15.3] — 2026-11-15

### 🤝 Agent & Contributor Summaries

- **[core, web, android]** Add 54-case deterministic + live Gemini/hybrid email parser eval benchmark, 12 new golden fixtures (13-24), p5-p7 property suites, mocked Gemini/sync-cache/FFI-cache tests, live Gemini #[ignore] harnesses, Android BackgroundScanWorkerTest, deterministic parser fixes in core/src/parse/email.rs (54-case faults 33->13->0), and live Gemini schema/prompt fixes in core/src/ai/tasks.rs (accept null JSON arrays on is_assessment=false replies, clarify LMS /mod/quiz/ & combined grade/appeal + remake extraction, and normalize typographic punctuation in clean_ai_topics, reducing live 54-case Gemini/hybrid false negatives 3->0 and topic defects 2->0 while cutting live calls 59.3% via deterministic pre-filtering).

### 🐛 Fixes & Performance

- `8ada8f4` fix(ai): accept null arrays and refine live Gemini extraction prompt

### 🔧 Maintenance, Docs & Tests

- `61b78a7` Merge pull request #32 from TheDragonSoft/test/email-parser-eval-and-coverage
- `5fc0af9` test(core): add email parser eval benchmark, fixtures, AI/cache and worker tests, and fix uncovered bugs

## [5.15.2] — 2026-11-15

### 🤝 Agent & Contributor Summaries

- **[core]** Follow-up to the email hardening branch: rescue real assessment emails from the new survey/grade/org-event filters. Survey-phrase and bare-word survey hits now honor a subject_has_core_assessment escape; subject result/results/grades/marks notices reject only when no remake is announced AND no scheduling language coexists with a core assessment word (combined 'Quiz 3 grades - Quiz 4 moved to Sunday' emails stay candidates, 'Midterm Exam grades posted' stays rejected); org-event branding matches sender/subject only so a body-only 'cc: student affairs' footer can no longer drop a course quiz. Adds a_core_assessment_subject_survives_survey_grade_and_org_filters covering all three rescues plus preserved rejections.

### 🐛 Fixes & Performance

- `9d6dd84` fix(core): rescue core-assessment subjects from over-eager email filters
- `a1068f7` fix(core): harden email parser, Gemini cache, and dashboard UI

### 🔧 Maintenance, Docs & Tests

- `84371eb` Merge pull request #31 from TheDragonSoft/fix/email-parser-and-dashboard

## [5.15.1] — 2026-11-14

### 🤝 Agent & Contributor Summaries

- **[core, desktop, android, web]** Fix post-sign-in OAuth connection state, profile hydration, and toast visibility across Android, core FFI, and Desktop. On Android, SettingsScreen, AppScaffold, SetupChecklistCard, and DashboardScreen subscribe reactively to StateFlow connection flags instead of non-reactive point-in-time reads; OAuthManager.handleRedirect persists expires_in and hydrates signed-in Google/Microsoft profile metadata; EncryptedTokenStore commits refresh tokens synchronously; QuizRadarViewModel.refreshState reloads profile and OAuth client ID state; and OnboardingWizardScreen and SettingsScreen mount SnackbarHost so OAuth feedback displays in place. Core FFI exchange_oauth_code formats provider errors via explain_oauth_error (with FFI OAuth, planner, and NativeStore unit tests lifting core coverage above the ratchet floor), and Desktop loopback listeners ignore empty preconnects and non-OAuth GET probes and hydrate Google userinfo on the fallback retry branch.

### 🐛 Fixes & Performance

- `c452dcb` fix(oauth): persist and reactively display post-signin connection state

### 🔧 Maintenance, Docs & Tests

- `ef17447` Merge pull request #30 from TheDragonSoft/fix/google-oauth-connection-state
- `3db479a` test(core): cover FFI OAuth and helper exports for coverage ratchet

## [5.15.0] — 2026-11-14

### 🤝 Agent & Contributor Summaries

- **[web, android, tooling, docs]** Remediate cross-platform UX audit findings across Android Compose and Web, add dynamic empty-day calendar column filtering on both platforms, tune dynamic Android period grid lines, redesign Focus timer and Web TimelineHorizon cards, and add AuditRenderHarness plus Web component/capture test coverage.

### 🚀 New Features

- `9367853` feat(ui): remediate UX audit findings and add dynamic empty-day calendar layout

### 🔧 Maintenance, Docs & Tests

- `1a599f0` Merge pull request #29 from TheDragonSoft/fix/ux-audit-remediation

## [5.14.0] — 2026-11-14

### 🤝 Agent & Contributor Summaries

- **[web, android, tooling]** Workbench polish + the before/after UI-change workflow. (1) tooling/capture-workbench.mjs: committed capture tool (was a throwaway) - discovers every story from Ladle's generated module, captures desktop + full theme matrix on the views + 390x844 phone pass, writes <dir>/manifest.json; usage: node tooling/capture-workbench.mjs target/ui-before (before a UI change) and target/ui-after (after). (2) tooling/ui-compare.mjs: generates target/ui-compare/index.html pairing before/after shots side by side with synced scrolling, amber borders on shared screens, NEW/REMOVED badges. (3) AGENTS.md (web + android): the workflow is now documented so every agent produces a before/after diff for the maintainer around any UI change (android flow: copy public/android-ui to target/ui-before, re-run AndroidUiCaptureTest, compare). (4) Slug polish: Views/Study Roadmap (Tasks) and Views/Week Calendar renamed to Views/Tasks and Views/Calendar (the parenthesized titles produced ugly --- slugs). Capture verified live: 99 stories, 161 shots, 0 page errors; compare page generated 161 pairs.

### 🚀 New Features

- `4a83cc5` feat(tooling): before/after UI capture and compare workflow for agents

### 🔧 Maintenance, Docs & Tests

- `58ab8a0` Merge pull request #28 from TheDragonSoft/chore/workbench-polish

## [5.13.0] — 2026-11-14

### 🤝 Agent & Contributor Summaries

- **[android, web]** Real Android phone UI in the web workbench, rendered from code on the JVM (no emulator): AndroidUiCaptureTest renders the production Compose screens (Dashboard dark+light, Tasks, Calendar, Grades, Focus, Settings) with Robolectric native graphics over the REAL Rust-backed QuizRadarViewModel on an in-memory engine (QuizRadarEngine.createInMemory) seeded with relative dates - the same evergreen honesty contract as the web fixtures. Two Robolectric pitfalls solved and documented in the test: waitForIdle never settles under infinite animations (hero starfield) so the main clock is paused and data readiness is awaited via bounded waitUntil on visible text; compose-test captureToImage's forceRedraw handshake times out under Robolectric so the PNG is produced by drawing the window decor onto a canvas. Captures are written to apps/web/public/android-ui (gitignored, machine-local - AGENTS 3.8; CI never runs the capture test so release builds ship no PNGs) and the workbench Phone (Android app)/ section displays them in a device bezel; the web Phone section is renamed Phone (PWA web tier) so the two phone tiers are never confused.

### 🚀 New Features

- `3a96525` feat(workbench): render production Compose screens on the JVM into the workbench

### 🔧 Maintenance, Docs & Tests

- `812754b` Merge pull request #27 from TheDragonSoft/feat/android-ui-captures
- `5fdd762` docs(changes): record the Android UI capture handoff

## [5.12.0] — 2026-11-14

### 🤝 Agent & Contributor Summaries

- **[docs]** Audit Android reliability, missing workflows and usability; document 15 evidence-backed findings and phased improvement roadmap without application source changes.

- **[web, android, tooling]** Web UI workbench final (Ladle 5): 92 stories covering every surface in every state. (1) Modal state matrix: all 13 registered modals x their meaningful states (assessment detail with-room/no-room/graded/with-warnings, onboarding fresh/populated, practice quiz ready-via-mocked-rpc/generating/error/no-assessment, pomodoro idle/running/paused/short-break, scan progress syncing/success/error, cloud sync never/last-backup, account profile signed-in/out, search palette matches/none/empty, app confirm destructive/non-destructive, create-edit assessment+event new/editing, add course populated/empty-schedule, schedule preview clean/dropped). Backend-bound states use the blessed setRpcMockHandler seam. (2) Phone section: views render inside PhoneAppShell (mirrored line-for-line from App.tsx: TopBar, self-hiding Sidebar, PullToRefresh main with px-4, MobileNav) - bare views overflow horizontally and read as desktop fragments, the shell absorbs the -mx-4 hero bleed; Phone/* stories mount them in live 390x844 iframes (real nested viewport, real breakpoints), verified 0 horizontal overflow at 390px. (3) Theme system fixed: Ladle banner button drives the story (theme-bridge.css teaches ladle.css the app's dark ids; observer only syncs Tailwind .dark, never rewrites the attribute; applyThemeToDocument must never run inside an observer - View Transitions wedge). (4) Assessment-detail stories render through the real ModalStack. (5) Per-surface AGENTS.md guides + housekeeping (audit docs committed, scratch deleted). Verified: tsc/eslint/prettier clean, pnpm -r test 472 passed, capture 118 shots 0 page errors, preflight version check.

### 🚀 New Features

- `06eef26` feat(web): render phone stories inside the real app phone shell
- `19c4a06` feat(web): per-state modal matrix and live phone-frame section in the workbench
- `a36804b` feat(web): expand workbench to all modals, chrome, cards, full theme surface and phone passes
- `4e3462d` feat(web): add Ladle UI workbench seeded from real core fixtures

### 🐛 Fixes & Performance

- `2c3bf08` fix(web): make Ladle's theme button drive the workbench story
- `fddf85e` fix(web): render assessment-detail stories through the real ModalStack

### 🔧 Maintenance, Docs & Tests

- `9d8b991` Merge pull request #26 from TheDragonSoft/feat/ui-workbench
- `52649c6` docs(changes): record the final workbench handoff and gate results
- `490312c` docs: record repo and android audit handoffs from the review swarm
- `f968c8e` docs(agents): add per-surface AGENTS.md guides for web, desktop and android

## [5.11.2] — 2026-11-13

### 🤝 Agent & Contributor Summaries

- **[core]** Gmail scan no longer discards search-phase notes: a second shadowing notes declaration silently dropped per-query truncation warnings and the partial-query-failure warning; the partial-failure note now names every failed query with its error instead of only the first. Email cache ordering and CACHED_REFRESH_LIMIT selection no longer treat Gmail ids as a chronological contract (per-query newest-first concatenation is not globally newest-first); both rank by internalDate with id as deterministic tiebreak. Four regression tests added; GmailRunStats fields unchanged so no UniFFI/WASM contract regen.

### 🐛 Fixes & Performance

- `9050a21` fix(core): preserve gmail search warnings and order email cache by internal date

### 🔧 Maintenance, Docs & Tests

- `ff8ab67` Merge pull request #24 from TheDragonSoft/fix/gmail-scan-notes-ordering

## [5.11.1] — 2026-11-13

### 🤝 Agent & Contributor Summaries

- **[web, tooling]** Authenticated UX sweep harness: the app is now served from http://localhost:4317, the one origin both OAuth providers accept, so the signed-in run needs no Azure app registration and no secret. The harness binds Vite to the IPv4 loopback literal and maps the Chromium localhost name to it, so the origin the providers validate stays http://localhost:4317 while the socket reaches the bound address, and it records that origin in the evidence bundle. The public Google and Microsoft client ids are written through the app own Settings form before sign-in. Measured live against the real endpoints: Google GIS accepts the bundled client id at http://127.0.0.1:4317 only and answers Error 400: origin_mismatch at localhost, while an older public client id accepts both; the Microsoft v2 endpoint accepts the desktop shell bundled public Graph CLI client id at http://localhost:PORT/ exactly and rejects 127.0.0.1 (AADSTS50011) and any sub-path. Sign-in failure details now name where the popup had reached, reduced to its origin and path, so a dismissed or stalled popup is diagnosable from the evidence bundle without leaking an OAuth code, a token or a session identifier. Also corrects two false Settings and copy promises about a bundled Microsoft client that the browser tier does not have, plus the stale origin comment in browserSources.ts. Merged main into the branch and repaired two release-pipeline defects the merge exposed: the version rollup wrote a CHANGELOG whose fragment bullets were not Prettier clean, so the release bot broke the repo own format gate, and the tracked service worker was left stamped 5.10.0 by the v5.11.0 bump, which failed the PWA precache test.

### 🐛 Fixes & Performance

- `11fbde4` fix(tooling): restamp the tracked service worker during the version rollup
- `ba08dbb` fix(web): restamp the tracked service worker for v5.11.0
- `ee2d0c0` fix(tooling): keep the generated CHANGELOG Prettier-clean
- `3dfb393` fix(web): name where a sign-in popup reached when the sweep fails
- `c74372e` fix(web): run the authenticated UX sweep from an origin both OAuth providers accept

### 🔧 Maintenance, Docs & Tests

- `8a8d722` Merge pull request #25 from TheDragonSoft/test/authenticated-ux-audit
- `12902de` docs(changes): record the merged gate results and the release-pipeline repairs
- `2ebd0c9` Merge remote-tracking branch 'origin/main' into test/authenticated-ux-audit
- `47ed7c2` test(web): add the authenticated UX sweep harness (manual, real accounts)

## [5.11.0] — 2026-11-13

### 🤝 Agent & Contributor Summaries

- **[web, tooling, docs]** Speed up the web test loop and purge disposable tooling: WASM staleness now accounts for tooling/version.json, apps/web test scripts no longer build WASM/SW, Vitest runs on the threads pool with per-file isolation (330 tests in ~19s vs the previous ~85s with 15 failures), and the redundant view/store wrapper modules plus the one-off ui-sweep/build-ui-review harnesses are removed.
- **[core, android, web]** Android quality overhaul: repaired event date_iso write contract, OAuth client resolution + token lifetime + persisted PKCE transactions, exposed canonical store ops (feeds, attendance, study sessions, quiz attempts, reset_all) through UniFFI, honest persisted Focus analytics and attendance, real reminder countdowns with stale-notification cleanup, weighted grade-target sharing the GPA weighting with parity tests, labeled practice-quiz provider fallback, native scan cancellation before the transactional reset, six-step onboarding with the verbatim AI free-tier disclosure and consent-before-import, manual assessment creation, Grade Center with honest unknowns, compact dashboard with persistent Settings entry and Grades destination, calendar pager affordance with re-anchoring and time/room on class blocks, and split theme_mode/preferred_dark_theme so AMOLED survives mode switches. All implementation by GLM 5.3 Flash subagents; parent performed independent review, fresh-install emulator acceptance and routed repairs.

  Round 2 (design-system overhaul, "Quiet instrument"): new docs/ANDROID-DESIGN-SYSTEM.md; theme token layer (typography scale, radius slots, StatusColors with measured WCAG ratios) in ui/theme/QuizRadarTheme.kt plus reusable control styles in ui/theme/ComponentStyles.kt (filledPill/tonalPill/destructivePill, quietChipColors+ChipLeadingCheck, quietCard trio, quietTextFieldColors); calendar chrome rebuilt per researched calendar-UI patterns into one title row (tappable range -> M3 DatePickerDialog, Today pill, Day/3-Day/Week segments, week arrows) + a single day strip that IS the pager (M3 SingleChoiceSegmentedButton replaced by a hand-built selectable row because material3 1.3.1's SegmentedButton swallows synthetic taps in this app; labels content-sized so "3-Day" never ellipsizes); viewModel.today exposed from the injected clock so Today marks match the core; every remaining screen group (dashboard, tasks/focus, settings, onboarding, sheets, grades, app shell) swept onto one system - zero hardcoded fontSize literals left in polished files, one filled pill per flow, destructive pills only for destructive actions, tnum on all data, 8/12/16/24/32 spacing, 20dp screen padding; honest strings, test-pinned labels and the verbatim AI disclosure byte-preserved.

- **[core, web, desktop, ci, tooling]** Integration + interface-polish pass over the web-desktop-deslop batches (persistence/timer, core-derived GPA/cushion, CI gates), then the reviewer-correction round. Integration: removed the inert analytics tier end-to-end (lib/analytics.ts was a 100% no-op; deleted lib+test, 11 call sites, main.tsx init, VITE_POSTHOG_* env types, the never-rendering RemoteAnnouncementBanner and the misleading settings section; /posthog is now a CI-enforced banned pattern). Fixed a real core divergence: coursePalette.ts hashCourseId now byte-matches core preset_course_colors (UTF-8 bytes + unsigned wrap; ~37% of ids picked a different accent before). browserAiCoreParity.test.ts pins the browser TIMETABLE_INSTRUCTION, Flash ladder and palette against the Rust sources at test time. 16px mobile input floor + htmlFor/id pairs on the two OAuth overrides; audit/settingsIntegrations.test.tsx pins both.Reviewer corrections (all applied, none documented-away):

  1. Backup export time fabrication REMOVED (rpcAdapter): no `?? "09:00"`/`?? "10:30"` anywhere; slots without WELL-FORMED HH:MM times (missing/empty/malformed like "25:99") are partitioned into explicit non-domain `unscheduled_slots` metadata (raw values preserved, never invented) and the legacy `invented_slot_times` flag has no producer anymore (importer keeps reading it for old v5.10 files and SKIPS those slots with a warning — core too, via `ImportReport.warnings`). Web import now runs in two phases: ALL normalization/validation (incl. per-entry study sanitization, topic-key migration, feed-id and grade checks) completes BEFORE the first destructive write, so a structurally invalid file (e.g. corrupt grade) is rejected with live data untouched.
  2. Cross-tier backup/import/reset lifecycle CLOSED: core `V4BackupFile` now carries `flashcards`/`quiz_attempts`/`mistake_bank`/`study_sessions` (typed core records) plus non-domain `study_stats` and `unscheduled_slots` passthroughs; core import REPLACES a present section (restore semantics; absent section = v4 file → local collection untouched) inside the existing all-or-nothing transaction, preserves the passthroughs in `config_kv`, and the core exporter re-emits them. Desktop command is a thin web wrapper: `export_backup_file(studyPayload)` merges the webview's ACTUAL browser-IDB study collections over the core payload before the native write; `import_backup_file` returns `{...ImportReport, studyImport, studyStats}` and store.ts mirrors the sections into webview IDB/localStorage (sanitize accepts snake_case core records; missing `percentage` derived from score/total). Round-trip contract tests on both sides: core `pwa_backup_shape_imports…` + `v4_backup_export_import_round_trips_study_collections`, web `PWA→desktop export contract`, `desktop→PWA import contract`, `backup import REPLACES study collections`, and the store-level desktop-wrapper mirror test.
  3. `compute_extraction_cache_key(email, schedule)` now hashes email identity + FlashLite ladder + `ai::tasks::extract_assessment_task_identity()` (SHA-256 digest of the full EXTRACT_INSTRUCTION + the RawExtraction schema field list — digest only, prompt text never leaves core; a test pins the schema list against the struct) + canonical JSON of the schedule snapshot. Same key computed at the desktop pre-scan hydration over the SAME snapshot the scan receives. Tests: changed-timetable re-key, prompt/schema-identity re-key, identical-context stability (core sources::sync 13 passed).
  4. `purgeLocalStudyData` is honest: per-store clear failures are each reported AND rejected (resetDatabase shows "Reset incomplete — the schedule database was wiped, but …" and returns false instead of claiming a clean wipe). A monotonic purge epoch invalidates in-flight study writes: pre- and post-write epoch checks delete anything that commits after the wipe (race regression with a gated put included).
  5. First reset confirmation copy states the full wipe scope (`copy.ts resetDatabaseWarn` + new shared `resetDatabaseWarnFinal`; both dialogs now come from the same copy source; audit test asserts the FIRST dialog names every surface).
  6. Secret-scan exemption for desktop `state.rs` is LINE-scoped now (only lines referencing DEFAULT_GOOGLE_CLIENT_ID/SECRET are stripped; the rest of the file is scanned — regression proves a second secret literal in that file fails the gate). Fragment-ownership gained an explicit `--base/--head` range test (fails without a fragment, passes with it, empty range requires nothing) — the gate's rule is "a valid fragment exists", NOT per-branch matching (test documents that honestly).
  7. Playwright split: every snapshot assertion tagged `@visual`; `browser` job is a BLOCKING behavioral smoke (`--grep-invert @visual`, DOM assertions only) and the new `browser-visual` job runs the pixel comparison non-blocking (`continue-on-error`) — an optional failure is never a gate. TESTING-PLAYBOOK §5 updated to match. Baselines NOT regenerated (parent reviews renders first).
  8. sw.js verified build-consistent: rebuilt via tooling/build-sw.mjs, output byte-identical to the committed dirty state (only the 5.10.0 version stamp vs HEAD). Also fixed: quiz-attempt id collision under the IDB keyPath (`attempt-${Date.now()}` → random suffix; same-ms regression added); `idbReplaceAll` is now the live import path (was dead code); contract rust-structs.json regenerated (repo.rs source-hash only).

  Browser-acceptance round (parent-directed, after the reviewer corrections): 9. Widescreen dashboard honesty restored (DashboardView.tsx): at ≥1200px the recommendations pane now renders the same `FirstRunEmpty` card (`empty-dashboard-no-courses`, "Add your first course…" + Add Course / Connect Account CTAs) when there are ZERO courses, instead of the dishonest "No active study plans matching your filters." (which implies filters hid pending plans — §3.1). The "matching your filters" empty stays for the has-courses-no-plans case. dashboard.spec.ts hero assertion is now breakpoint-aware: at ≥1200px the VISIBLE hero is `dashboard-next-up-hero-top`; the plain `dashboard-next-up-hero` testid belongs to the sr-only scroll anchor (its content is invisible to `getByRole`). All emptiness checks kept. 10. Showcase capture scripts separated from acceptance: `playwright.config.ts` now `testIgnore`s `capture-*.spec.ts`, so `pnpm e2e` can NEVER rewrite `docs/screenshots/`. New opt-in `playwright.showcase.config.ts` (`pnpm --dir apps/web e2e:showcase`) runs only the capture specs on the light project; both capture specs write to the untracked `e2e-results/showcase/` staging dir unless `QUIZRADAR_SHOWCASE_DIR` explicitly points elsewhere. capture-non-ai-suite stale seeds fixed to the current schema (Course.color, ScheduleSlot.dayIndex/displayTime, Assessment urgencyLevel/priorityScore/warnings/source/topics:string[], Flashcard front/back/boxLevel, new MistakeItem shape, and the `quizradar_local_study_stats_v1` localStorage ledger replacing the removed `studyStreakDays`/`studyMinutesByCourse` store keys) — the stale objects crashed the app and were the cause of the topbar Calendar-tab 180s timeout. vite.config.ts now `server.watch.ignored: ["**/e2e-results/**"]` (a Playwright download artifact inside the watched dir killed Vite with EBUSY mid-suite, cascading ERR_CONNECTION_REFUSED). 11. Parent-run artifacts in docs/screenshots/redesign resolved: the 7 modified PNGs restored to HEAD and the 3 new generated captures (after-desktop-timeline-horizon, after-desktop-widescreen-mission-control{,-scrolled}) deleted — the 10 files mapped 1:1 to capture-showcase's output set; `git status docs/screenshots/` is now clean. 12. Authorized baseline refresh executed for dashboard-light/dark + settings-page-light ONLY (week-calendar baselines byte-untouched; verified via git status). Diffs inspected by hand before refreshing: settings baseline showed v5.0.0 + the obsolete 4-card theme picker vs the current mode/preferences+AMOLED picker; the dashboard baselines predated the Timeline-Horizon/widescreen layout entirely. Thresholds unchanged (maxDiffPixelRatio 0.01, threshold 0.2); frozen clock/UTC/light projects untouched. The widescreen FirstRunEmpty render was verified visually with a fresh-context Playwright screenshot before refreshing. 13. Default acceptance now covers real functional paths (no demo seeding): new e2e/study-persistence.spec.ts — Add Course via the real modal → real page.reload() (IndexedDB persistence) → settings "Export Backup (JSON)" (real browser download, asserts the course is in the file) → "Reset All Local Data" double-confirm → re-import of the downloaded file (waits for the honest "Imported 1 courses…" toast) → reload → course restored. week-calendar.spec.ts gained a real week-navigation test (topbar Previous/Next week + Jump to Today vs the shared `currentWeekStart`, asserted on `sidebar-week-exam-range`). bootApp's app-shell wait raised to 30s (cold WASM mount exceeded the 10s expect default once — observed blank-page flake). 14. store.test.ts typecheck repairs (batch debt): `importBackupFile(null, null)` → `(undefined, undefined)`; removed non-standard message args on two `toEqual/toBe` calls. Assertions unchanged.

  Final-correctness round (parent rejected the remaining original-scope gaps; all closed here):

  15. Pomodoro completion is now fully navigation-independent. The single tick driver moved OUT of FocusView into an app-level controller (`state/pomodoroTicker.ts`, mounted once in App.tsx's mount-only effect): ONE `setInterval` for the whole shell plus immediate `tickPomodoro()` on `visibilitychange`/`focus`, so an overdue deadline completes on the return transition instead of waiting for the next (throttled) interval fire. Elapsed time stays deadline-based (`pomodoroEndsAt` wall-clock; the store-owned exactly-once completion transition is unchanged). FocusView and PomodoroModal are pure presentation over `pomodoroSecondsLeft`. The chime's AudioContext is now CLOSED after the tone (`osc.onended → ctx.close()` — each completion used to leak one context until browsers cap them). Tests: `state/pomodoroTicker.test.ts` (fake-time completion exactly once with NO view and NO modal mounted; visibilitychange-tick completion; disposer; chime context closed); `views.test.tsx` FocusView completion test re-driven through the app-level ticker; real-browser regression `e2e/pomodoro-navigation.spec.ts` (start via the real Focus button → shorten the deadline via the existing DEV `__QUIZRADAR_STORE__` boundary only → navigate to Tasks → completion toast arrives while Focus is unmounted → return → readout reset + Start state; both light+dark projects pass). No production test hook added.
  16. Desktop study writes now reach the AUTHORITATIVE core SQLite store. New desktop commands `apps/desktop/src-tauri/src/commands/study.rs` (`study_list/upsert_card/review_card/delete_card/save_quiz_attempt/delete_quiz_attempt/upsert_mistake/delete_mistake/resolve_mistake/migrate/purge`) — thin camelCase DTO twins over the EXISTING core repos (no parallel schema; the Leitner review runs in core `plan::study::apply_leitner_review` and the webview adopts the canonical card). Core gained `repo::ops::{replace_study_collections, purge_study_collections, save_mistake, delete_mistake, list_quiz_attempts, delete_quiz_attempt}` + `Store` facade (one transaction each) + `StudyCollectionsReport`. Web side: `pwadapters/studyBridge.ts` selects the backend per call — Tauri → `study_*` commands, browser → the existing IDB adapters (PWA behavior unchanged; store.test.ts IDB paths all still pass). One-time IDB→native migration: memoized, marker `quizradar_desktop_study_native_v1` stamped ONLY after `study_migrate` resolves (core side is one all-or-nothing transaction — core test proves a failing record rolls the whole replace back), then the browser mirrors are cleared. Guard: EMPTY browser data stamps the marker WITHOUT issuing the replace — a cleared webview profile over an intact native store must never wipe it (regression included). Stats ledger lifecycle: the focus-minutes ledger migrates into the core passthrough (`config_kv`), stays the live UI source in webview localStorage, and the desktop export override shrinks to `{study_stats}` only (or null) so the core's own collection sections are never overridden with cleared mirrors; backup import mirrors are skipped once native is authoritative (hydration re-reads native). Reset: desktop `reset_database` already wipes the native study tables; the web purge clears the memo, keeps the marker. Export/import/reset flows preserved; no split-brain snapshot: exactly one authoritative store per tier at any time.
  17. Agent gate fragment requirement is now branch-relative: `checkBranchRange` requires a VALID `changes/<slug>.md` ADDED or MODIFIED inside the committed range (`git diff --diff-filter=AM mergeBase...head -- changes/`), not merely any fragment in the working tree (the old `fragments.length === 0` accepted a free-rider). New regression: a valid UNRELATED fragment committed on the base side does NOT satisfy the branch (fails with the range wording); `[skip-note]`, `dependabot[bot]`/`github-actions[bot]` and release-commit-only exceptions still pass; committing the branch's own fragment satisfies the same range. The empty-range-needs-nothing behavior is unchanged and still tested.
  18. Backup-mapping review (after the ownership change) found and fixed one real data-loss hole — the empty-browser migration guard in item 16. Reviewed and accepted, with documented narrowings: core `QuizAttempt` has no `assessmentTitle`/`percentage` columns (percentage is honestly re-derived from score/total on read — `storage.ts` sanitize; `assessmentTitle` has no UI consumer); `MistakeItem.topic` and `Flashcard.reviewCount` are web-only optionals with no UI consumer and no core column, so a desktop→PWA round-trip drops them (narrow minimal mapping, documented here, not invented into core). Optional-field parity re-verified: all core study-record optionals carry `#[serde(default)]`; the exporter always ships the four study sections (present-empty restores as a clear, not a merge); the stats/unscheduled-slots passthroughs are shape-gated (malformed ledger skipped, never fatal). Migration atomicity: one transaction per replace/purge, marker post-success, import mirror + export override gated on the marker. `rust-structs.json` regenerated for the new repo.rs hash (ffi.rs/types.rs untouched, no UniFFI regeneration needed).

### 🚀 New Features

- `9b6cb68` feat(android): quality overhaul, calendar redesign and Quiet-instrument design system
- `6e7794b` feat(web): deslop and polish pass

### 🔧 Maintenance, Docs & Tests

- `2fd2545` Merge branch 'feat/android-quality-overhaul'
- `8978d87` Merge branch 'chore/web-desktop-deslop' into main
- `60a8543` chore(web): accelerate vitest loop, fix wasm staleness, and purge dead review tooling

## [5.10.0] — 2026-11-10

### 🤝 Agent & Contributor Summaries

- **[android]** fix(android): resolve Google OAuth 400 invalid_request error by using RFC 3986 package-path custom scheme (com.quizradar.app:/oauth/google)

### 🐛 Fixes & Performance

- `e7f1cc3` fix(android): resolve Google OAuth 400 invalid_request error with single-slash package scheme

## [5.9.0] — 2026-11-10

### 🤝 Agent & Contributor Summaries

- **[docs]** Prune the stale multi-agent fleet: verified all 7 non-active worktrees are clean and content-merged (safety-net-ci 4a7b856, privacy-parity fdaa40c, backlog-trio d927202, sync-criticals 7ed0a63, improvement-plan-v5 e72354e, two detached e72354e scratch trees), removed them (dangling dirs force-deleted after registration), pruned, gc'd (62.18 MiB loose -> 46.22 MiB packed) and cleared the .git garbage-ref warning. Active fleet is now exactly 2 trees: main (here) and design/landing-student-clarity (peer in progress).
- **[web, docs]** Purge verified binary screenshot duplicates, disposable debug artifacts, and archive stale audit roadmaps:
  - Removed duplicate screenshot directory `apps/web/docs/screenshots/` (18 files mirror, now writing directly to `docs/screenshots/` without drift).
  - Purged 11 ephemeral debug/verify screenshots from `docs/screenshots/` (`debug-*.png`, `test-screen.png`, `verify-*.png`).
  - Fixed hardcoded ephemeral agent brain directory in `apps/web/e2e/capture-showcase.spec.ts` and updated `capture-non-ai-suite.spec.ts` to write directly to `docs/screenshots/`.
  - Archived completed audit documents `CORE-AUDIT-PLAN.md`, `UI-UX-AUDIT-AND-REDESIGN-PLAN.md`, and `website-improvement-review.md` into `docs/archive/` with explicit historical status banners.
- **[ci, tooling]** Automate GitHub Releases on version changes: wire version-bump.yml to automatically tag and invoke release.yml reusable pipeline whenever SemVer bumps occur or untagged versions exist on main, add workflow_call support and ref checkout to release.yml, and add --tag flag to version-rollup.mjs
- **[docs]** Polish README.md with live website links, web companion launch URL, download center links, refreshed screenshots from the UI redesign, and updated feature showcase
- **[tooling, web, ci]** Move the meta-tests (agentCoordination.test.ts, versionPipeline.test.ts) out of apps/web/src into tooling/**tests** with a dedicated node-env vitest config wired as root pnpm test:tooling plus a CI web-job step; versionPipeline no longer imports the web app and asserts the generated version.ts file directly. Fixes the recurring 70s vitest-worker timeout that failed every full pnpm test run; web suite drops to ~34s. No behavior or application code changed.
- **[web]** De-monolithize pps/web/src/views/DashboardView.tsx (reduced from 1,503 lines to 472 lines):
  - Created pps/web/src/views/dashboard/ directory with dedicated modular components:
    - ormatters.ts: Date, schedule string, and emoji-stripping helpers (ormatShortDate, ormatCompactCardSchedule, stripRoomPrefix, stripLeadingEmoji, weekRangeLabels)
    - NextUpHero.tsx: Dynamic parallax sky banner with day/night stars and solar glow animations (NextUpHero, NextUpHeroStars)
    - StudyRecommendationCard.tsx: Interactive topic readiness card with collapsible checklist and inline Pomodoro / practice launcher
    - TimelineRow.tsx: Timeline list item with assessment badges, grading chips, and rules display (TimelineRow, SourceIcon)
    - DashboardEmptyStates.tsx: First-run, search empty, and all-clear states
    - RemoteAnnouncementBanner.tsx: Remote announcement banner component wired to feature flags
    - index.ts: Barrel exports
  - Updated pps/web/src/audit/antipatterns.test.ts allow-list to track coursePalette references in the new modular files.
  - Preserved backward compatibility for TasksView.tsx by re-exporting TimelineRow and TimelineRowProps.
- **[web]** De-monolithize pps/web/src/views/SettingsView.tsx (reduced from 1,738 lines to 151 lines):
  - Created pps/web/src/views/settings/ directory with dedicated modules:
    - constants.ts: Shared section ID map (ccount, courses, integrations)
    - SettingsAccountSection.tsx: Profile banner, theme suite (Solar, Obsidian, AMOLED variants), academic rhythm preset selector, OAuth hub cards (Google, Microsoft), and BYOK Gemini configuration
    - SettingsCoursesSection.tsx: Timetable vision import and course enrollment management grid
    - SettingsIntegrationsSection.tsx: Google Calendar sync, University sources (Teams, Classroom), LMS setup guides (Moodle, Canvas, Blackboard), external ICS feeds, JSON backup/restore/reset, anonymous telemetry toggle, software updates, and custom OAuth override settings
    - index.ts: Clean barrel exports
  - Refactored SettingsView.tsx into a lightweight, readable coordinator shell managing layout and section anchor-scrolling.
- **[web]** De-monolithize pps/web/src/state/store.ts:
  - Extracted calendar-date arithmetic and OAuth error classification into pps/web/src/state/dateUtils.ts (ddDaysToIsoDate, getWeekStart, isClientIdSetupError).
  - Extracted local-storage persistence and theme transitions into pps/web/src/state/storage.ts (THEME_STORAGE_KEY, SIDEBAR_STORAGE_KEY, GRADING_SCALE_STORAGE_KEY, FLASHCARDS_STORAGE_KEY, QUIZ_HISTORY_STORAGE_KEY, MISTAKES_STORAGE_KEY, storage helpers, pplyThemeToDocument, isDarkTheme).
  - Extracted initial state payload into pps/web/src/state/initialState.ts (initialFullState).
  - Re-exported all extracted utilities and constants from pps/web/src/state/store.ts for backward compatibility across all consumers.

### 🚀 New Features

- `c778f5c` feat(ci): automate github releases on new version changes

### 🐛 Fixes & Performance

- `5444586` fix(tooling): move meta-tests out of web suite into isolated vitest lane

### 🔧 Maintenance, Docs & Tests

- `a062529` Merge branch 'feat/readme-release-polish' into main
- `0c26b93` docs(readme): polish with live links, refreshed screenshots, and feature guide
- `8017255` Merge branch 'feat/automated-version-releases' into main
- `971bf19` refactor(web): extract dateUtils, storage, and initialState from store (#deslop)
- `4090d11` refactor(web): extract dateUtils, storage, and initialState from store monolith
- `972e819` refactor(web): decompose DashboardView into modular components (#deslop)
- `ac4b443` refactor(web): decompose DashboardView monolith into modular components
- `af31736` refactor(web): slice SettingsView into modular domain sections (#deslop)
- `77aad2f` refactor(web): slice SettingsView monolith into focused domain sections
- `8daef43` Merge branch 'chore/purge-verified-slop' into main
- `b387a67` chore(repo): purge duplicate screenshots, debug captures, and archive audit plans
- `c877e52` Merge branch 'chore/purge-stale-fleet' into main
- `3952780` chore(repo): prune 7 stale worktrees and compact git store
- `81d138c` Merge remote-tracking branch 'origin/main' (release bump v5.8.0)
- `01f21cd` Merge branch 'fix/meta-test-eviction' into main

## [5.8.0] — 2026-11-10

### 🤝 Agent & Contributor Summaries

- **[core, desktop, web, android]** Resolved Phase 1 backlog trio: wired Android deriveStudyTasks academic track passthrough, built manual standalone assessment creation/edit modal UI across desktop/web, and eliminated first-boot SWR cache flicker for legacy positional keys.
- **[core, desktop, web]** Implement DB encryption key management and non-destructive migration, prune/rotate Gemini AI cache per semester, add desktop system tray countdown and notification window, and demote Moodle REST tokens in favor of iCal.
- **[core, web, ci]** Phase 3 Safety Net & CI: SQLite and IndexedDB dual-store migration parity lock contract test and headless Android emulator CI workflow

### 🚀 New Features

- `a6ef6f5` feat(desktop): system tray countdown and notification window
- `341f022` feat(web): prioritize moodle ical over rest tokens in settings
- `d927202` feat: backlog trio - android track passthrough, manual assessment UI, swr cache flicker fix
- `f5e1f70` feat(core): prune and rotate gemini ai cache per semester
- `8de8e54` feat(core): scaffold db encryption key management and non-destructive migration

### 🐛 Fixes & Performance

- `25c44fd` fix(contract): refresh repo.rs source hash after rustfmt
- `a36454a` fix(contract): regenerate wire map after backlog trio merge

### 🔧 Maintenance, Docs & Tests

- `82e7635` Merge remote-tracking branch 'origin/main' (release bump v5.7.0)
- `156ec2a` style(core): rustfmt after privacy-parity merge
- `ef4176c` Merge branch 'feat/privacy-parity' into main
- `fdaa40c` docs: record privacy parity change fragment for multi-agent coordination
- `41f2e75` style(core): clippy clean slice fill and test annotations
- `0c4f930` style(web): prettier formatting on moodle settings and tests
- `9575e33` Merge branch 'feat/backlog-trio' into main
- `e2f72d2` Merge branch 'feat/safety-net-ci' into main
- `4a7b856` docs(changes): add safety-net-ci handoff note
- `3306adb` ci(android): headless emulator job
- `199e6c4` test(contract): lock SQLite and IndexedDB migration parity

## [5.7.0] — 2026-11-10

### 🚀 New Features

- `281a9f4` feat(landing): device notch, highlight swipe, and faq help card polish

## [5.6.0] — 2026-11-09

### 🤝 Agent & Contributor Summaries

- **[core, web, android]** Remove external telemetry across Web & Android to uphold local-first privacy doctrine; implement interval union cushion merging and 0-min untimed honesty doctrine; dynamic GPA scale ceilings and mixed weighting non-drop behavior; Android bi-weekly timetable parity and case-insensitive What-If calculation.

### 🐛 Fixes & Performance

- `8452c44` fix(core): cushion interval union, GPA scale ceilings, and zero telemetry

### 🔧 Maintenance, Docs & Tests

- `ed716ff` Merge branch 'fix/telemetry-p0' into main

## [5.5.0] — 2026-11-09

### 🤝 Agent & Contributor Summaries

- **[core, desktop, android, web, tooling, docs]** Complete audit plan batches 1-6: sync hardening (S1, S2, S3, S6, S12, S14, S19), store safety & migrations (P3, P4, P25, S35, S40, P19, P20, P22), AI honesty & local timezone alignment (P5, P30, P1, S42, S8, P2), announcement email cache with SQLite schema v5 (S37, S39), timetable-derived week start & regional parity anchoring, shared pure study algorithms (streak & Leitner in core::plan::study for Store and WASM parity), contract spec M1 sync, and clippy/ktlint/vitest hardening.

### 🚀 New Features

- `18bdf87` feat(landing): convert FAQ to 2-column balanced layout with sidebar guarantees
- `7ed0a63` feat(core): complete audit batches 1-6 across sync, store, ai honesty, and wasm parity
- `dbe20c0` feat(landing): restore android section with qr phone screen, replace slop copy, and 2-column faq
- `a723c51` feat(landing): platform-specific companion card with qr code & clean workflow cards

### 🐛 Fixes & Performance

- `1916675` fix(core): harden sync security parallelize AI email extraction and optimize selectors
- `e87a36f` revert(landing): restore standard layout with jargon removed and 10/10 typography craft
- `cad1808` fix(sync): resolve critical sync pagination, backoff, and token races

### 🔧 Maintenance, Docs & Tests

- `69eb1c8` Merge branch 'fix/sync-criticals-and-hardening' into main
- `7b881f8` Merge branch 'design/landing-student-clarity' into main
- `8244d33` style(landing): achieve 10/10 critique with contrast, a11y, and responsive polish
- `378939c` style(landing): refine typography and remove AI template tells
- `745f162` style(landing): clarify student copy and replace developer jargon

## [5.4.0] — 2026-11-08

### 🤝 Agent & Contributor Summaries

- **[core, web, desktop]** Intelligent hybrid email extraction: deterministic course-code/name matching in core to avoid Gemini token waste, Gemini for fuzzy dates/times, AI extraction cache table, and UI transparency in assessment detail

### 🚀 New Features

- `9f9d066` feat(email-pipeline): merge hybrid Gemini extraction
- `7dfc54d` feat(email-pipeline): intelligent hybrid email extraction with Gemini transparency

### 🔧 Maintenance, Docs & Tests

- `6b59a07` style(core): format, fix clippy push, update schema v5 tests
- `ec1ed8b` ci(landing): add dedicated GitHub Pages deploy workflow

## [5.3.0] — 2026-11-08

### 🤝 Agent & Contributor Summaries

- **[web, tooling, ci, docs]** - Add an Astro marketing & downloads site (`apps/landing`) with a product tour, per-platform download
  matrix, FAQ, and honest product copy sourced from `tooling/version.json`.
  - Add `tooling/build-site.mjs`, a unified public build that emits the marketing site and mounts the
    Web Companion PWA at `/app/` inside it.
  - Wire the landing package into the pnpm workspace, eslint/prettier ignores, CI (static build step),
    and the GitHub Pages release workflow (now deploying `apps/landing/dist`).
  - Regenerate the desktop Tauri icon set to match the current brand artwork.

### 🚀 New Features

- `4c4fd89` feat(landing): add Astro marketing site and unified public build
- `3c45337` feat(landing): add Astro marketing site and unified public build

## [5.2.0] — 2026-11-08

### 🤝 Agent & Contributor Summaries

- **[web, tooling, docs]** Unify NextUp and TimelineHorizon upcoming pipelines, implement adaptive parallax canopy collapse, widescreen study deck de-duplication, academic timeline jargon calibration, and toast concurrency cap with auto-dismiss

### 🚀 New Features

- `82128aa` feat(dashboard): refine parallax canopy, soften horizon jargon, and cap toast notifications
- `9c775e1` feat(observatory): position hero at top of canopy and implement proactive balanced conflict scheduler

### 🔧 Maintenance, Docs & Tests

- `a8357f8` phase(dogfood): verify live Android emulator and Desktop test suite

## [5.1.0] — 2026-11-08

### 🤝 Agent & Contributor Summaries

- **[tooling, ci, docs, web]** Add conflict-free multi-agent handoff fragments (changes/*.md), worktree conflict-radar preflight CLI, local git hooks + CI hygiene gates, tag-aware changelog generation, slimmed STATUS.md (with 2,088-line v5.0 log archived), and automatic GitHub Actions SemVer rollup on merge to main

### 🚀 New Features

- `03b57d7` feat(tooling): add multi-agent versioning, preflight radar, and changelog rollup
- `1a8d607` feat(suite): implement full non-ai feature suite for web, desktop and android
- `a836beb` feat(observatory): implement astronomical timeline horizon and widescreen mission control
- `1a8e170` feat(redesign): execute cross-platform UI/UX redesign and non-ai suite integration
- `db1048d` feat(oauth): bake the maintainer Google client into desktop and android

### 🐛 Fixes & Performance

- `be9ae0b` fix(rust): complete the academic-track refactor; land the settings-page migration (green tree)
- `cdf0728` fix(android): oauth client ids auto-save + inline in onboarding; regenerate stale uniffi bindings

### 🔧 Maintenance, Docs & Tests

- `e174ff1` chore(web): harden testids, add defensive null checks to FocusView, and update non-ai suite showcase captures
- `374877e` chore(test): add testid to sidebar navigation buttons
- `54acaa0` chore: setup feature/non-ai-suite branch and initial PROJECT.md
- `d1e5aec` chore: preserve uncommitted observatory and theme updates as baseline
- `8446a16` chore: format the swept impeccable critique notes
- `abfd939` chore: remove a stray shell-artifact file
- `08d208d` docs: STATUS round 13 - content-addressed topic keys, rhythm wiring, settings-page redesign
- `93f736f` docs: STATUS round 12 - v5.0.0 released, artifacts and updater manifest verified

## [5.0.0] — 2026-11-03

**QuizRadar** is a local-first, zero-server academic radar and calendar for university students.
It automatically detects quizzes, exams, and homework deadlines from university sources
(Gmail, Microsoft Teams, Moodle, and Google Classroom) and cross-references them against
your weekly timetable without requiring any central backend server or cloud relay.

### 🏗 Rebuild Milestones (Phases)

- `c2f3eeb` phase(20): impeccable native audit fixes - dark TODAY chip contrast (onError), 48dp touch targets, nav rail at >=600dp, predictive back flag, 11sp labels
- `0fbf602` phase(20): android now ships the desktop radar squircle as its logo, plus the onboarding flag bug found while verifying
- `f71a909` phase(20): readiness sweep - the native core ships in the APK, no launch ANR, honesty fixes on every tier
- `4cab0e3` phase(19): mock-data UI sweep + reviewer fixes - course names not raw ids, honest empty states, palette arrow nav, >=11px fonts, >=24px targets, tier-honest account copy, confirmed sign-out, scan overlay auto-close, onboarding dismiss fix
- `b3b78ce` phase(18): full testing stack + v4 dashboard port + live UI sweep fixes
- `54d5cec` phase(17): finish post-ship audit - honest scan overlay, real cancel, sync stamps, Gemini ladder
- `fd28c3f` phase(16): migration UX + docs honesty pass + v1.0 cut
- `5fcda6d` phase(15): release pipeline (signed tauri updater, release apk, pwa deploy, notes)
- `022e49b` phase(14): android native edge (pkce custom-scheme oauth, glance widget, share ingest, notifications)
- `f838369` phase(13): android compose UI parity (views + detail/pomodoro/practice)
- `d784963` phase(12): android scaffold + uniFFI core bindings + compose skeleton
- `586a2df` phase(11): pwa tier (wasm core + adapters + service worker + help parity page)
- `fcf92dc` phase(10): web flows (onboarding, settings, AI, search, backup, updater, practice)
- `c587a3a` phase(9): web dashboard/tasks/calendar views + assessment detail
- `2f5d14b` phase(8): web UI foundation (tokens, chrome, modal stack, state layer)
- `9c89662` phase(7): desktop tauri shell + full IPC surface over core
- `a7d7e74` phase(6): core calendar push/ICS + BYOK AI provider layer
- `2053048` phase(5): core source fetchers + honest sync orchestrator
- `01807f6` phase(4): core store + migrations + v4 importer + data-only Drive backup
- `fad67b5` phase(3): core plan/derive (dashboard, tasks, conflicts, study blocks)
- `4ad5b41` phase(2): core types + email/ics parsing with golden fixtures
- `ee966be` phase(1): scaffold monorepo (core/tauri/web/android/tooling)

### 🚀 New Features

- `0d6b585` feat(v5): agents.md, prompt pack (16 phases), status tracker, clean gitignore

### 📚 Documentation & Parity

- `f1a66f7` docs: cite phase(4) commit in parity checklist
- `81c50b2` docs: cite phase(3) commit in parity checklist

### 🔒 Privacy, Secrets & Honesty Doctrine

- **100% Local Processing**: Tokens, cached announcements, grades, and custom events stay strictly on the device.
- **Zero Backend Server**: Direct HTTPS requests via PKCE OAuth to Google and Microsoft APIs; no relay, no tracking.
- **Honesty First**: Missing rooms display as `"—"` rather than invented hall numbers. Undated announcements stay in drafts.
- **BYOK Gemini Option**: AI features use the user's Google AI Studio key via `x-goog-api-key` header with explicit consent.

### 📦 Available Artifacts & Downloads

- 🪟 **Desktop (Windows)**: `QuizRadar_5.0.0_x64-setup.exe` (NSIS setup) & `QuizRadar-Portable-win-x64.zip`
- 📱 **Mobile (Android)**: `QuizRadar-v5.0.0.apk` (Signed release APK with Glance 2x1 widget & notifications)
- 🌐 **Web PWA Companion**: Hosted on GitHub Pages at [https://thedragonsoft.github.io/QuizRadar/](https://thedragonsoft.github.io/QuizRadar/)
- 🔐 **Checksums & Signatures**: Verified against `SHA256SUMS.txt` and updater `latest.json`

### 👨‍💻 Maintainer Notes

- Release built automatically from tag `v5.0.0` via GitHub Actions.
- Desktop updates verified with minisign public key configured in `tauri.conf.json`.
- Android release signed with release keystore and verified with `apksigner`.

## [5.0.0] — 2026-10-25

**QuizRadar** is a local-first, zero-server academic radar and calendar for university students.
It automatically detects quizzes, exams, and homework deadlines from university sources
(Gmail, Microsoft Teams, Moodle, and Google Classroom) and cross-references them against
your weekly timetable without requiring any central backend server or cloud relay.

### 🏗 Rebuild Milestones (Phases)

- `5fcda6d` phase(15): release pipeline (signed tauri updater, release apk, pwa deploy, notes)
- `022e49b` phase(14): android native edge (pkce custom-scheme oauth, glance widget, share ingest, notifications)
- `f838369` phase(13): android compose UI parity (views + detail/pomodoro/practice)
- `d784963` phase(12): android scaffold + uniFFI core bindings + compose skeleton
- `586a2df` phase(11): pwa tier (wasm core + adapters + service worker + help parity page)
- `fcf92dc` phase(10): web flows (onboarding, settings, AI, search, backup, updater, practice)
- `c587a3a` phase(9): web dashboard/tasks/calendar views + assessment detail
- `2f5d14b` phase(8): web UI foundation (tokens, chrome, modal stack, state layer)
- `9c89662` phase(7): desktop tauri shell + full IPC surface over core
- `a7d7e74` phase(6): core calendar push/ICS + BYOK AI provider layer
- `2053048` phase(5): core source fetchers + honest sync orchestrator
- `01807f6` phase(4): core store + migrations + v4 importer + data-only Drive backup
- `fad67b5` phase(3): core plan/derive (dashboard, tasks, conflicts, study blocks)
- `4ad5b41` phase(2): core types + email/ics parsing with golden fixtures
- `ee966be` phase(1): scaffold monorepo (core/tauri/web/android/tooling)

### 🚀 New Features

- `0d6b585` feat(v5): agents.md, prompt pack (16 phases), status tracker, clean gitignore

### 📚 Documentation & Parity

- `f1a66f7` docs: cite phase(4) commit in parity checklist
- `81c50b2` docs: cite phase(3) commit in parity checklist

### 🔒 Privacy, Secrets & Honesty Doctrine

- **100% Local Processing**: Tokens, cached announcements, grades, and custom events stay strictly on the device.
- **Zero Backend Server**: Direct HTTPS requests via PKCE OAuth to Google and Microsoft APIs; no relay, no tracking.
- **Honesty First**: Missing rooms display as `"—"` rather than invented hall numbers. Undated announcements stay in drafts.
- **BYOK Gemini Option**: AI features use the user's Google AI Studio key via `x-goog-api-key` header with explicit consent.

### 📦 Available Artifacts & Downloads

- 🪟 **Desktop (Windows)**: `QuizRadar_5.0.0_x64-setup.exe` (NSIS setup) & `QuizRadar-Portable-win-x64.zip`
- 📱 **Mobile (Android)**: `QuizRadar-v5.0.0.apk` (Signed release APK with Glance 2x1 widget & notifications)
- 🌐 **Web PWA Companion**: Hosted on GitHub Pages at [https://thedragonsoft.github.io/QuizRadar/](https://thedragonsoft.github.io/QuizRadar/)
- 🔐 **Checksums & Signatures**: Verified against `SHA256SUMS.txt` and updater `latest.json`

### 👨‍💻 Maintainer Notes

- Release built automatically from tag `v5.0.0` via GitHub Actions.
- Desktop updates verified with minisign public key configured in `tauri.conf.json`.
- Android release signed with release keystore and verified with `apksigner`.

## [5.0.0-alpha.1] — 2026-10-25

**QuizRadar** is a local-first, zero-server academic radar and calendar for university students.
It automatically detects quizzes, exams, and homework deadlines from university sources
(Gmail, Microsoft Teams, Moodle, and Google Classroom) and cross-references them against
your weekly timetable without requiring any central backend server or cloud relay.

### 🏗 Rebuild Milestones (Phases)

- `022e49b` phase(14): android native edge (pkce custom-scheme oauth, glance widget, share ingest, notifications)
- `f838369` phase(13): android compose UI parity (views + detail/pomodoro/practice)
- `d784963` phase(12): android scaffold + uniFFI core bindings + compose skeleton
- `586a2df` phase(11): pwa tier (wasm core + adapters + service worker + help parity page)
- `fcf92dc` phase(10): web flows (onboarding, settings, AI, search, backup, updater, practice)
- `c587a3a` phase(9): web dashboard/tasks/calendar views + assessment detail
- `2f5d14b` phase(8): web UI foundation (tokens, chrome, modal stack, state layer)
- `9c89662` phase(7): desktop tauri shell + full IPC surface over core
- `a7d7e74` phase(6): core calendar push/ICS + BYOK AI provider layer
- `2053048` phase(5): core source fetchers + honest sync orchestrator
- `01807f6` phase(4): core store + migrations + v4 importer + data-only Drive backup
- `fad67b5` phase(3): core plan/derive (dashboard, tasks, conflicts, study blocks)
- `4ad5b41` phase(2): core types + email/ics parsing with golden fixtures
- `ee966be` phase(1): scaffold monorepo (core/tauri/web/android/tooling)

### 🚀 New Features

- `0d6b585` feat(v5): agents.md, prompt pack (16 phases), status tracker, clean gitignore

### 📚 Documentation & Parity

- `f1a66f7` docs: cite phase(4) commit in parity checklist
- `81c50b2` docs: cite phase(3) commit in parity checklist

### 🔒 Privacy, Secrets & Honesty Doctrine

- **100% Local Processing**: Tokens, cached announcements, grades, and custom events stay strictly on the device.
- **Zero Backend Server**: Direct HTTPS requests via PKCE OAuth to Google and Microsoft APIs; no relay, no tracking.
- **Honesty First**: Missing rooms display as `"—"` rather than invented hall numbers. Undated announcements stay in drafts.
- **BYOK Gemini Option**: AI features use the user's Google AI Studio key via `x-goog-api-key` header with explicit consent.

### 📦 Available Artifacts & Downloads

- 🪟 **Desktop (Windows)**: `QuizRadar_5.0.0-alpha.1_x64-setup.exe` (NSIS setup) & `QuizRadar-Portable-win-x64.zip`
- 📱 **Mobile (Android)**: `QuizRadar-v5.0.0-alpha.1.apk` (Signed release APK with Glance 2x1 widget & notifications)
- 🌐 **Web PWA Companion**: Hosted on GitHub Pages at [https://thedragonsoft.github.io/QuizRadar/](https://thedragonsoft.github.io/QuizRadar/)
- 🔐 **Checksums & Signatures**: Verified against `SHA256SUMS.txt` and updater `latest.json`

### 👨‍💻 Maintainer Notes

- Release built automatically from tag `v5.0.0-alpha.1` via GitHub Actions.
- Desktop updates verified with minisign public key configured in `tauri.conf.json`.
- Android release signed with release keystore and verified with `apksigner`.
