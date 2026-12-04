---
bump: patch
surfaces: [android]
agent: antigravity
branch: fix/android-robolectric-sheet-tests
date: 2026-12-04
---

### Summary

Fix 4 Robolectric Compose UI test failures in ComposeUiSmokeTest.kt and FeedbackFixesRegressionTest.kt: scroll to bottom Deep Focus cadence tile before asserting display, match actual CourseEditorSheet field labels, and use performScrollTo() + performSemanticsAction(SemanticsActions.OnClick) + waitUntil inside ModalBottomSheet dialogs matching BetaFeedbackSheetTest.

### Verification

- cd apps/mobile-android && ANDROID_HOME=/home/dev/Android/Sdk ./gradlew ktlintCheck
- pnpm agent:note --validate
- node tooling/agent-gate.mjs --ci --base origin/main --head HEAD

### Handoff / Follow-ups

- Verify GitHub CI (android + android-emulator + all blocking gates) and Forgejo devbox-ci finish 100% green on main.
