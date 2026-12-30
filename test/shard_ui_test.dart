import 'package:flutter_test/flutter_test.dart';

import 'suites/ui/local_parser_settings_suite.dart' as local_parser_settings;
import 'suites/ui/m4_golden_screenshots_suite.dart' as m4_golden_screenshots;
import 'suites/ui/m4_onboarding_and_semesters_suite.dart'
    as m4_onboarding_and_semesters;
import 'suites/ui/m4_radar_schedule_courses_suite.dart'
    as m4_radar_schedule_courses;
import 'suites/ui/m5_golden_screenshots_suite.dart' as m5_golden_screenshots;
import 'suites/ui/moodle_signin_error_ux_suite.dart' as moodle_signin_error_ux;
import 'suites/ui/nonblocking_onboarding_and_settings_suite.dart'
    as nonblocking_onboarding_and_settings;
import 'suites/ui/observatory_ui_consistency_suite.dart'
    as observatory_ui_consistency;
import 'suites/ui/timetable_import_preview_suite.dart'
    as timetable_import_preview;
import 'suites/ui/v8_ui_layouts_and_timeless_suite.dart'
    as v8_ui_layouts_and_timeless;
import 'suites/widget_smoke_suite.dart' as widget_smoke;

void main() {
  group('ui/local_parser_settings', local_parser_settings.main);
  group('ui/m4_golden_screenshots', m4_golden_screenshots.main);
  group('ui/m4_onboarding_and_semesters', m4_onboarding_and_semesters.main);
  group('ui/m4_radar_schedule_courses', m4_radar_schedule_courses.main);
  group('ui/m5_golden_screenshots', m5_golden_screenshots.main);
  group('ui/moodle_signin_error_ux', moodle_signin_error_ux.main);
  group('ui/nonblocking_onboarding_and_settings', nonblocking_onboarding_and_settings.main);
  group('ui/observatory_ui_consistency', observatory_ui_consistency.main);
  group('ui/timetable_import_preview', timetable_import_preview.main);
  group('ui/v8_ui_layouts_and_timeless', v8_ui_layouts_and_timeless.main);
  group('widget_smoke', widget_smoke.main);
}
