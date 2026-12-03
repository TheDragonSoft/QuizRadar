---
bump: minor
surfaces: [web, android, docs]
agent: antigravity
branch: feat/landing-academic-editorial
date: 2026-12-03
---

### Summary

Redesign QuizRadar marketing website and /download/ hub (apps/landing) in the Academic Editorial Observatory aesthetic with device-aware phone-native view (18 tightly cropped Android spotlights + flipped Desktop Companion section), upgrade desktop Android showcase with a brushed-titanium flagship hardware phone frame and atomic 3-theme switching, and rename the user-facing AMOLED theme label to Pitch Black across web, Android, landing, and evergreen docs while preserving existing visual tokens and storage IDs.

### Verification

- node tooling/generate-version.mjs --check
- pnpm --dir apps/web build:wasm
- pnpm --dir apps/web typecheck
- pnpm --dir apps/web test (54/54 files, 483/483)
- pnpm --dir apps/landing typecheck
- pnpm --dir apps/landing test (10/10)
- pnpm --dir apps/landing build (root & ASTRO_BASE=/QuizRadar)
- cd apps/mobile-android && ANDROID_HOME=/home/dev/Android/Sdk ./gradlew ktlintCheck
- pnpm lint
- pnpm format:check
- pnpm test:tooling (45/45)
- Playwright 2x Retina audit across Obsidian, Solar, Pitch Black & 390px mobile

### Handoff / Follow-ups

- Android Gradle unit/compile checks (testDebugUnitTest) require SDK Platform 35 licenses absent on local devbox and will run via GitHub Actions ci.yml
- Kotlin edits are limited to two UI text literals and passed ktlintCheck.
