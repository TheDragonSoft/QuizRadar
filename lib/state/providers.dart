import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/gmail/gmail_client.dart';
import '../connectors/ics/ics_client.dart';
import '../connectors/moodle/moodle_client.dart';
import '../core/ai/edge_ai_service.dart';
import '../core/db/app_store.dart';
import '../core/util/async_mutex.dart';
import '../core/util/http_client_factory.dart';
import '../platform/desktop_tray.dart';
import '../platform/google_oauth.dart';
import '../platform/notifications.dart';
import '../platform/secure_store.dart';

final localStoreProvider = Provider<AppStore>((ref) {
  throw UnimplementedError('AppStore must be overridden in ProviderScope');
});

final secureStoreProvider = Provider<SecureSecretStore>(
  (ref) => SecureSecretStore(),
);

final edgeAiServiceProvider = Provider<EdgeAiService>(
  (ref) => EdgeAiService(),
);

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(),
);

final desktopTrayServiceProvider = Provider<DesktopTrayService>((ref) {
  final service = DesktopTrayService();
  ref.onDispose(service.dispose);
  return service;
});

final syncMutexProvider = Provider<AsyncMutex>((ref) => AsyncMutex());

final moodleClientProvider = Provider<MoodleClient>((ref) {
  final dio = HttpClientFactory.create(
    contentType: Headers.formUrlEncodedContentType,
  );
  ref.onDispose(dio.close);
  return MoodleClient(dio: dio);
});

final gmailClientProvider = Provider<GmailClient>((ref) {
  final dio = HttpClientFactory.create(
    baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me',
  );
  ref.onDispose(dio.close);
  return GmailClient(dio: dio);
});

final icsClientProvider = Provider<IcsFeedClient>((ref) {
  final dio = HttpClientFactory.create(
    responseType: ResponseType.plain,
  );
  ref.onDispose(dio.close);
  return IcsFeedClient(dio: dio);
});

final googleOAuthProvider = Provider<GoogleOAuthClient>((ref) {
  final dio = HttpClientFactory.create(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 25),
    contentType: Headers.formUrlEncodedContentType,
  );
  ref.onDispose(dio.close);
  return GoogleOAuthClient(dio: dio);
});

/// Injectable connectivity check (overridden in tests or platform layer).
/// Connectors also map `SocketException` directly to `ConnectorErrorKind.offline`.
final onlineCheckProvider = Provider<Future<bool> Function()>(
  (ref) => () async => true,
);

/// Per-source timeout guard for `SyncNotifier` (overridable in unit tests).
final syncSourceTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 60),
);
