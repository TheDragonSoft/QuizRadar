---
bump: patch
surfaces: [android]
agent: antigravity
branch: fix/android-lint-collect-as-state
date: 2026-12-04
---

### Summary

Use viewModel.uiState.collectAsState() inside composeTestRule.setContent in FeedbackFixesRegressionTest.kt to satisfy Android lintRelease's StateFlowValueCalledInComposition check.

### Verification

- cd apps/mobile-android && ANDROID_HOME=/home/dev/Android/Sdk ./gradlew ktlintCheck
- pnpm agent:note --validate
- node tooling/agent-gate.mjs --ci --base origin/main --head HEAD

### Handoff / Follow-ups

- Verify GitHub CI (android + android-emulator + coverage + all blocking gates) and Forgejo devbox-ci finish 100% green on main.
