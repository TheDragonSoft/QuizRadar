# 07 — V-Model Traceability Matrix (78 Atomic Use Cases)

> **Purpose:** Single verification ledger linking every Subsystem, atomic Use Case (`UC-01.1`–`UC-11.6`), Goal (`G1`–`G6`), owning module (`<=300 LOC/file`), automated test/corpus oracle, and status.
> **Update Rule:** Every AI agent **must** update the affected row(s) before closing a Construction slice (`02-PROCESS.md`).
> **Status Legend:** `Planned` → `In Progress` → `Implemented` (tests pass) → `Verified` (3/3 Specialist Review + goldens approved).

---

## Subsystem Traceability Matrix (78 Atomic Use Cases)

| Subsystem & UC IDs | Count | Goals | Milestone | Target Modules (`<=300 LOC/file`) | Verification Oracles (Unit / Corpus / Widget) | Golden Screenshots | Status (`Verified / Total`) |
|---|---:|---|---|---|---|---|---|
| **01 Onboarding & Semesters**<br>`UC-01.1`, `01.2`, `01.3`, `01.4`, `01.5`, `01.6`, `01.7` | 7 | G1, G2, G5 | M1, M4 | `lib/ui/onboarding/`, `lib/state/semester_notifier.dart`, `lib/core/db/schema_v2.dart`, `lib/core/db/migration_v1_to_v2.dart`, `lib/core/db/semester_dao.dart` | `test/ui/onboarding_flow_test.dart`, `test/core/migration_v1_to_v2_test.dart`, `test/core/semester_crud_test.dart`, `test/core/semester_parity_test.dart`, `test/state/semester_switch_isolation_test.dart` | Onboarding + Semester Settings (Dawn/Night) | `6 / 7 Verified` (`01.2`–`01.7` Verified in M1; `01.1` M4) |
| **02 Courses & Grades**<br>`UC-02.1` .. `UC-02.10` | 10 | G1, G2, G3, G5 | M1, M4 | `lib/ui/courses/`, `lib/state/courses_notifier.dart`, `lib/core/db/course_dao.dart`, `lib/core/db/course_ops_dao.dart`, `lib/core/plan/planner.dart` | `test/core/course_crud_test.dart`, `test/core/course_delete_cascade_test.dart`, `test/core/course_matching_and_merge_test.dart`, `test/core/syllabus_weights_validation_test.dart`, `test/core/m1_review_hardening_test.dart` | Courses Hub + Detail + Grades/What-If (Dawn/Night) | `5 / 10 Verified` (`02.1`–`02.4`, `02.9` Verified in M1; UI/Grades M4) |
| **03 Schedule & Exceptions**<br>`UC-03.1` .. `UC-03.9` | 9 | G1, G2, G5 | M4 | `lib/ui/schedule/` (6 split files), `lib/state/courses_notifier.dart`, `lib/core/db/course_dao.dart` | `test/ui/schedule_*_test.dart`, `test/ui/slot_editor_sheet_test.dart`, `test/core/slot_*_test.dart`, `test/core/schedule_exceptions_test.dart`, `test/core/custom_events_crud_test.dart` | Week + 3-Day + Exception Sheet (Dawn/Night) | `0 / 9 Planned` |
| **04 Assessments & Radar**<br>`UC-04.1` .. `UC-04.10` | 10 | G1, G2, G5 | M2, M4 | `lib/ui/radar/` (6 split files), `lib/ui/detail/`, `lib/state/radar_notifier.dart`, `lib/state/radar_actions.dart`, `lib/state/radar_state.dart`, `lib/core/db/assessment_dao.dart` | `test/core/assessment_override_and_dismiss_test.dart`, `test/core/planner_sort_test.dart`, `test/core/m2_review_hardening_test.dart`, `test/ui/radar_*_test.dart` | Desktop 2-Pane + Mobile Radar + Inspector (Dawn/Night) | `7 / 10 Core Verified` (`04.3`–`04.9` core logic Verified in M2; UI/goldens M4) |
| **05 Moodle Sync**<br>`UC-05.1` .. `UC-05.6` | 6 | G2, G3, G4 | M3 | `lib/connectors/moodle/` (4 split files), `lib/core/diff/diff_engine.dart`, `lib/state/sync_notifier.dart`, `lib/state/auth_notifier.dart` | `test/connectors/moodle_auth_and_errors_test.dart`, `moodle_disconnect_test.dart`, `moodle_sync_pipeline_test.dart`, `moodle_partial_failure_test.dart`, `test/state/sync_recovery_test.dart` | Auth Expired Banner + Sync Card | `0 / 6 Planned` |
| **06 Gmail & ICS**<br>`UC-06.1` .. `UC-06.6` | 6 | G2, G3, G4 | M3 | `lib/connectors/gmail/`, `lib/connectors/ics/`, `lib/core/parse/ics_parser.dart`, `lib/platform/google_oauth.dart` | `test/google_oauth_test.dart`, `test/connectors/gmail_sync_and_filter_test.dart`, `ics_subscription_test.dart`, `test/corpus/email_corpus_benchmark_test.dart`, `ics_corpus_benchmark_test.dart` | Settings Sources Cards | `0 / 6 Planned` |
| **07 Timetable OCR & Intake**<br>`UC-07.1` .. `UC-07.6` | 6 | G2, G3, G4 | M3, M5 | `lib/core/ai/` (split OCR + JSON), `lib/platform/offline_ocr*.dart`, `android_share.dart`, `lib/ui/import/` | `test/corpus/timetable_ocr_benchmark_test.dart`, `test/core/timetable_*_test.dart`, `test/ui/timetable_import_preview_test.dart`, `test/platform/native_intake_routing_test.dart` | Import Preview + Confidence Flags + Quick-Add | `0 / 6 Planned` |
| **08 Resolution & Conflicts**<br>`UC-08.1` .. `UC-08.6` | 6 | G1, G2, G3 | M2, M4 | `lib/core/parse/` (7 split files), `lib/core/reconcile/` (4 split files), `lib/core/plan/conflict_detector.dart` | `test/corpus/announcement_corpus_benchmark_test.dart`, `test/corpus/email_corpus_benchmark_test.dart`, `test/corpus/reconciliation_corpus_test.dart`, `test/core/reconciliation_split_test.dart`, `test/core/conflict_detector_test.dart`, `test/core/m2_review_hardening_test.dart` | Side-by-Side Conflict Resolution UI (M4) | `5 / 6 Verified` (`08.1`, `08.2`, `08.3`, `08.5`, `08.6` Verified in M2; `08.4` core Verified, UI M4) |
| **09 Changes & Notifications**<br>`UC-09.1` .. `UC-09.6` | 6 | G1, G2, G4 | M4, M5 | `lib/ui/radar/radar_changes_strip.dart`, `lib/platform/notifications.dart`, `lib/ui/settings/settings_notifications_card.dart` | `test/ui/change_feed_triage_test.dart`, `test/platform/notifications_scheduling_test.dart`, `notifications_quiet_hours_test.dart`, `notifications_grouping_test.dart`, `notifications_permission_test.dart` | Changes Strip + Notification Settings | `0 / 6 Planned` |
| **10 Native Desktop & Android**<br>`UC-10.1` .. `UC-10.6` | 6 | G1, G4, G5 | M4, M5 | `lib/platform/background_sync.dart`, `desktop_tray.dart`, `android_widget.dart`, `lib/ui/shell/`, `lib/theme/` | `test/platform/background_sync_and_diagnostics_test.dart`, `tray_widget_and_palette_test.dart`, `test/ui/sync_diagnostics_card_test.dart`, `test/theme/theme_tokens_and_motion_test.dart` | Diagnostics + Command Palette + Themes | `0 / 6 Planned` |
| **11 Privacy, Backup & Updates**<br>`UC-11.1` .. `UC-11.6` | 6 | G4, G6 | M5 | `lib/connectors/drive_sync/`, `lib/core/backup/encrypted_archive.dart`, `lib/platform/updater.dart`, `lib/ui/settings/` | `test/connectors/drive_backup*_test.dart`, `test/core/backup_and_security_scrub_test.dart`, `test/platform/updater_semver_test.dart` | Privacy/Backup + Updates Cards | `0 / 6 Planned` |

---

## Cross-Cutting Release Quality Gates

| Gate ID | Goal | Verification Standard | Milestone | Status |
|---|---|---|---|---|
| `QG-LOC` | G6 | Automated CI script verifying 100% of `lib/**/*.dart` `<= 300 LOC` | M1–M5 | `In Progress` (M1–M2: 100% of `models`, `db`, `parse`, `reconcile`, `plan`, `state` `<= 300 LOC`) |
| `QG-CORPUS` | G3 | 55+ Gold Corpus fixtures passing at ≥ 95% accuracy, 0% fabricated fields | M2–M3 | `In Progress` (M2: 45/45 Announcements+Emails+Reconciliation passing at 100%, 0% fabricated; ICS+Timetable in M3) |
| `QG-ICONS` | G5 | Master SVG + deterministic icon build (Windows, Android, Linux, Tray, Web) | M6 | `Planned` |
| `QG-SITE` | G5 | Static `site/` showcase + downloads + docs live-ready & 3/3 Specialist approved | M7 | `Planned` |
| `QG-RELEASE` | G4, G6 | Real Windows PC staging QA + Android APK QA + `v7.0.0` Git tag | M8 | `Planned` |

> **Per-UC Granular Sign-Off Log:** As each slice completes, append verified UC IDs directly beneath the corresponding subsystem or open a per-milestone checklist row so 78/78 atomic UCs are explicitly audited before `M8` (`v7.0.0` Tag).
