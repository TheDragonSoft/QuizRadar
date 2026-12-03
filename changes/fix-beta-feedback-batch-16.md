---
bump: minor
surfaces: [core, android, web]
agent: antigravity
branch: fix/beta-feedback-batch-16
date: 2026-12-03
---

### Summary

Resolve all 16 Android beta feedback inbox issues: simplify Focus interval switcher and Review exam picker, add concise GradeEditorSheet, fix Calendar Now indicator, 1-Day HorizontalPager, and persisted CalendarViewMode, fix Dashboard badge wrapping and separate generic course announcements, remove Academic Rhythm Preset and Zero-server banner, remove Calendar card divider, unify Solar Dawn chip, gate Test Notification behind BuildConfig.DEBUG, add Share Sync File and QR overflow guidance, and add unregistered course code selector + auto-relinking aliases in Core/CourseEditorSheet.

### Verification

- cargo fmt --all --check
- cargo clippy --offline --workspace --all-targets -- -D warnings
- cargo test --offline --workspace
- node tooling/generate-version.mjs --check
- node apps/web/src/contract/regenerate.mjs --check
- pnpm --dir apps/web build:wasm
- pnpm format:check
- pnpm lint
- pnpm typecheck
- pnpm test
- pnpm test:tooling
- cd apps/mobile-android && ./gradlew ktlintCheck --no-daemon (BLOCKED: local devbox /home/dev/Android/Sdk lacks accepted licenses/install for build-tools
- 35.0.0 and platforms
- android-35 so ./gradlew testDebugUnitTest must run on CI).

### Handoff / Follow-ups

- Run Android testDebugUnitTest & assembleDebug in GitHub Actions ci.yml where SDK 35 is installed.
