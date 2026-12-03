---
bump: minor
surfaces: [core, desktop, web, android, docs]
agent: antigravity
branch: feat/local-sync-nfc-lan-nsd
date: 2026-12-03
---

### Summary

Add NFC HCE/Reader Mode tap-to-sync, shared pure-Rust ephemeral pinned-TLS LAN HTTPS server + 6-digit PIN client (Android + Desktop), zero-secret NSD (_quizradar._tcp) auto-discovery, Quick Share application/json ingest, and ADR-0005, with subagent security review fixes.

### Verification

- cargo fmt --all --check
- cargo check --offline -p quizradar-core --no-default-features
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
- cd apps/mobile-android && ./gradlew ktlintCheck --no-daemon (BLOCKED locally: /home/dev/Android/Sdk lacks accepted licenses/install for build-tools
- 35.0.0 and platforms
- android-35 so ./gradlew testDebugUnitTest must run on CI).

### Handoff / Follow-ups

- Run Android testDebugUnitTest & assembleDebug in GitHub Actions ci.yml where SDK 35 is installed.
