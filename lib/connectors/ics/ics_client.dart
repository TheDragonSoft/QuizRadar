import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/ics_parser.dart';
import '../connector.dart';

class IcsFeedClient {
  IcsFeedClient({Dio? dio, IcsParser? parser})
    : _dio = dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
              responseType: ResponseType.plain,
            ),
          ),
      _parser = parser ?? const IcsParser();

  static const int maxFeeds = 10;

  final Dio _dio;
  final IcsParser _parser;

  Future<SyncPayload> syncFeeds({
    required List<String> feedUrls,
    required ScheduleData schedule,
  }) async {
    final bounded = feedUrls
        .map((u) => u.trim())
        .where((u) => u.startsWith('https://'))
        .take(maxFeeds)
        .toList();

    final assessments = <Assessment>[];
    final errors = <String>[];

    await Future.wait(
      bounded.map((url) async {
        try {
          final res = await _dio.get<String>(url);
          final body = res.data ?? '';
          assessments.addAll(_parser.parse(body, schedule: schedule));
        } catch (e) {
          final safeUri = Uri.tryParse(url)?.replace(query: '', fragment: '').toString() ?? 'feed';
          errors.add('ICS feed ($safeUri): $e');
        }
      }),
    );

    return SyncPayload(assessments: assessments, errors: errors);
  }
}
