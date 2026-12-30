import 'package:flutter_test/flutter_test.dart';

import 'suites/perf/perf_algorithms_suite.dart' as perf_algorithms;
import 'suites/perf/perf_db_suite.dart' as perf_db;
import 'suites/perf/perf_monitor_suite.dart' as perf_monitor;
import 'suites/perf/perf_startup_platform_suite.dart' as perf_startup_platform;
import 'suites/perf/perf_sync_connectors_suite.dart' as perf_sync_connectors;
import 'suites/perf/perf_ui_rendering_suite.dart' as perf_ui_rendering;

void main() {
  group('perf/perf_monitor', perf_monitor.main);
  group('perf/perf_db', perf_db.main);
  group('perf/perf_algorithms', perf_algorithms.main);
  group('perf/perf_sync_connectors', perf_sync_connectors.main);
  group('perf/perf_startup_platform', perf_startup_platform.main);
  group('perf/perf_ui_rendering', perf_ui_rendering.main);
}
