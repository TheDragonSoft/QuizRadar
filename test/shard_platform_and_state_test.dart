import 'package:flutter_test/flutter_test.dart';

import 'suites/android_native_and_release_suite.dart'
    as android_native_and_release;
import 'suites/brand/m6_brand_and_icons_suite.dart' as m6_brand_and_icons;
import 'suites/phase4_features_suite.dart' as phase4_features;
import 'suites/platform/m5_native_and_updater_suite.dart'
    as m5_native_and_updater;
import 'suites/platform/notifications_m5_suite.dart' as notifications_m5;
import 'suites/security_and_updater_suite.dart' as security_and_updater;
import 'suites/state/m3_sync_and_disconnect_suite.dart'
    as m3_sync_and_disconnect;
import 'suites/state/nonblocking_sync_and_queue_suite.dart'
    as nonblocking_sync_and_queue;
import 'suites/state/parallel_sync_pipeline_suite.dart'
    as parallel_sync_pipeline;
import 'suites/state/semester_switch_isolation_suite.dart'
    as semester_switch_isolation;
import 'suites/state/state_patching_and_platform_suite.dart'
    as state_patching_and_platform;
import 'suites/tray_and_background_sync_suite.dart'
    as tray_and_background_sync;

void main() {
  group('android_native_and_release', android_native_and_release.main);
  group('brand/m6_brand_and_icons', m6_brand_and_icons.main);
  group('phase4_features', phase4_features.main);
  group('platform/m5_native_and_updater', m5_native_and_updater.main);
  group('platform/notifications_m5', notifications_m5.main);
  group('security_and_updater', security_and_updater.main);
  group('state/m3_sync_and_disconnect', m3_sync_and_disconnect.main);
  group('state/nonblocking_sync_and_queue', nonblocking_sync_and_queue.main);
  group('state/parallel_sync_pipeline', parallel_sync_pipeline.main);
  group('state/semester_switch_isolation', semester_switch_isolation.main);
  group('state/state_patching_and_platform', state_patching_and_platform.main);
  group('tray_and_background_sync', tray_and_background_sync.main);
}
