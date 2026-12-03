---
bump: none
surfaces: [ci, tooling, core]
agent: antigravity
branch: ci/fix-devbox-forgejo-ci
date: 2026-12-03
---

### Summary

Build WASM bindings before web typecheck/tests in Forgejo devbox-ci.yml, remove Forgejo-incompatible upload-artifact@v4, honor CARGO_TARGET_DIR in tooling/build-wasm.mjs, and sync Cargo.lock with core/Cargo.toml optional lan-server dependencies and v5.22.0.

### Verification

- cargo check --offline --locked -p quizradar-core
- pnpm format:check
- pnpm --dir apps/web build:wasm
- pnpm test:tooling
- node tooling/agent-gate.mjs --ci --base main --head HEAD

### Handoff / Follow-ups

- None
