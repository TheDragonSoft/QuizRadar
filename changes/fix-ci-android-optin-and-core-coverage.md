---
bump: patch
surfaces: [core, android, web]
agent: antigravity
branch: fix/ci-android-optin-and-core-coverage
date: 2026-12-04
---

### Summary

Add missing @OptIn(ExperimentalLayoutApi::class) on Step3Timetable in OnboardingWizardScreen.kt to unblock Android release compilation, add comprehensive security/protocol unit tests in core/src/sync/lan_server.rs, core/src/sync/pair.rs, and core/src/ffi.rs (HTTP/TLS errors, TLS 1.2 signature verification, fingerprint mismatch, session TTL expiry, 16-attempt lockout, duplicate URI parameter smuggling, and DEFLATE payload validation) to restore Rust core coverage above the committed 91%/86% ratchet floors, and refresh rust-structs.json.

### Verification

- cargo fmt --all --check
- cargo clippy --workspace --all-targets -- -D warnings
- cargo clippy -p quizradar-core --all-targets --all-features -- -D warnings
- cargo test -p quizradar-core --all-features (410+ tests)
- cd apps/mobile-android && ANDROID_HOME=/home/dev/Android/Sdk ./gradlew ktlintCheck
- node apps/web/src/contract/regenerate.mjs --check
- pnpm --dir apps/web exec vitest run src/contract/contract.test.ts (45/45)
- pnpm lint
- pnpm format:check
- pnpm test:tooling (45/45)

### Handoff / Follow-ups

- Verify Forgejo devbox-ci and GitHub CI (android + coverage + all blocking gates) go 100% green after merge to main.
