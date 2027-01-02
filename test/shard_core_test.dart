import 'package:flutter_test/flutter_test.dart';

import 'suites/core/assessment_override_and_dismiss_suite.dart'
    as assessment_override_and_dismiss;
import 'suites/core/backup_and_security_scrub_suite.dart'
    as backup_and_security_scrub;
import 'suites/core/conflict_and_backend_bugfixes_suite.dart'
    as conflict_and_backend_bugfixes;
import 'suites/core/conflict_detector_suite.dart' as conflict_detector;
import 'suites/core/core_perf_optimizations_suite.dart'
    as core_perf_optimizations;
import 'suites/core/course_crud_suite.dart' as course_crud;
import 'suites/core/course_delete_cascade_suite.dart'
    as course_delete_cascade;
import 'suites/core/course_matching_and_merge_suite.dart'
    as course_matching_and_merge;
import 'suites/core/event_time_classifier_suite.dart'
    as event_time_classifier;
import 'suites/core/m1_review_hardening_suite.dart' as m1_review_hardening;
import 'suites/core/m2_review_hardening_suite.dart' as m2_review_hardening;
import 'suites/core/migration_v1_to_v2_suite.dart' as migration_v1_to_v2;
import 'suites/core/planner_sort_suite.dart' as planner_sort;
import 'suites/core/reconcile_and_parse_perf_suite.dart'
    as reconcile_and_parse_perf;
import 'suites/core/reconciliation_split_suite.dart' as reconciliation_split;
import 'suites/core/schedule_resolver_and_url_guard_suite.dart'
    as schedule_resolver_and_url_guard;
import 'suites/core/semester_crud_suite.dart' as semester_crud;
import 'suites/core/semester_parity_suite.dart' as semester_parity;
import 'suites/core/syllabus_weights_validation_suite.dart'
    as syllabus_weights_validation;
import 'suites/core/v71_date_and_lane_suite.dart' as v71_date_and_lane;
import 'suites/diff_and_planner_suite.dart' as diff_and_planner;
import 'suites/local_store_suite.dart' as local_store;

void main() {
  group('core/assessment_override_and_dismiss', assessment_override_and_dismiss.main);
  group('core/backup_and_security_scrub', backup_and_security_scrub.main);
  group('core/conflict_and_backend_bugfixes', conflict_and_backend_bugfixes.main);
  group('core/conflict_detector', conflict_detector.main);
  group('core/core_perf_optimizations', core_perf_optimizations.main);
  group('core/course_crud', course_crud.main);
  group('core/course_delete_cascade', course_delete_cascade.main);
  group('core/course_matching_and_merge', course_matching_and_merge.main);
  group('core/event_time_classifier', event_time_classifier.main);
  group('core/m1_review_hardening', m1_review_hardening.main);
  group('core/m2_review_hardening', m2_review_hardening.main);
  group('core/migration_v1_to_v2', migration_v1_to_v2.main);
  group('core/planner_sort', planner_sort.main);
  group('core/reconcile_and_parse_perf', reconcile_and_parse_perf.main);
  group('core/reconciliation_split', reconciliation_split.main);
  group('core/schedule_resolver_and_url_guard', schedule_resolver_and_url_guard.main);
  group('core/semester_crud', semester_crud.main);
  group('core/semester_parity', semester_parity.main);
  group('core/syllabus_weights_validation', syllabus_weights_validation.main);
  group('core/v71_date_and_lane', v71_date_and_lane.main);
  group('diff_and_planner', diff_and_planner.main);
  group('local_store', local_store.main);
}
