import 'package:flutter_test/flutter_test.dart';

import 'suites/connectors/gmail_and_ics_resilience_suite.dart'
    as gmail_and_ics_resilience;
import 'suites/connectors/gmail_history_batch_perf_suite.dart'
    as gmail_history_batch_perf;
import 'suites/connectors/ics_drive_caching_perf_suite.dart'
    as ics_drive_caching_perf;
import 'suites/connectors/moodle_and_sync_bugfixes_suite.dart'
    as moodle_and_sync_bugfixes;
import 'suites/connectors/moodle_incremental_perf_suite.dart'
    as moodle_incremental_perf;
import 'suites/connectors/moodle_live_hardening_suite.dart'
    as moodle_live_hardening;
import 'suites/connectors/moodle_live_smoke_suite.dart' as moodle_live_smoke;
import 'suites/connectors/moodle_resilience_suite.dart' as moodle_resilience;
import 'suites/connectors/moodle_sqlite_e2e_suite.dart' as moodle_sqlite_e2e;
import 'suites/connectors/moodle_units_and_edge_cases_suite.dart'
    as moodle_units_and_edge_cases;
import 'suites/connectors_and_ai_suite.dart' as connectors_and_ai;
import 'suites/corpus/announcement_corpus_benchmark_suite.dart'
    as announcement_corpus_benchmark;
import 'suites/corpus/email_corpus_benchmark_suite.dart'
    as email_corpus_benchmark;
import 'suites/corpus/ics_corpus_benchmark_suite.dart' as ics_corpus_benchmark;
import 'suites/corpus/reconciliation_corpus_suite.dart'
    as reconciliation_corpus;
import 'suites/corpus/timetable_ocr_benchmark_suite.dart'
    as timetable_ocr_benchmark;
import 'suites/google_oauth_suite.dart' as google_oauth;
import 'suites/moodle_client_suite.dart' as moodle_client;
import 'suites/parser_fixtures_suite.dart' as parser_fixtures;

void main() {
  group('connectors/gmail_and_ics_resilience', gmail_and_ics_resilience.main);
  group('connectors/gmail_history_batch_perf', gmail_history_batch_perf.main);
  group('connectors/ics_drive_caching_perf', ics_drive_caching_perf.main);
  group('connectors/moodle_and_sync_bugfixes', moodle_and_sync_bugfixes.main);
  group('connectors/moodle_incremental_perf', moodle_incremental_perf.main);
  group('connectors/moodle_live_hardening', moodle_live_hardening.main);
  group('connectors/moodle_live_smoke', moodle_live_smoke.main);
  group('connectors/moodle_resilience', moodle_resilience.main);
  group('connectors/moodle_sqlite_e2e', moodle_sqlite_e2e.main);
  group('connectors/moodle_units_and_edge_cases', moodle_units_and_edge_cases.main);
  group('connectors_and_ai', connectors_and_ai.main);
  group('corpus/announcement_corpus_benchmark', announcement_corpus_benchmark.main);
  group('corpus/email_corpus_benchmark', email_corpus_benchmark.main);
  group('corpus/ics_corpus_benchmark', ics_corpus_benchmark.main);
  group('corpus/reconciliation_corpus', reconciliation_corpus.main);
  group('corpus/timetable_ocr_benchmark', timetable_ocr_benchmark.main);
  group('google_oauth', google_oauth.main);
  group('moodle_client', moodle_client.main);
  group('parser_fixtures', parser_fixtures.main);
}
