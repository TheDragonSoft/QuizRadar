import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai/edge_ai_service.dart';
import '../core/db/app_store.dart';
import '../core/util/async_mutex.dart';
import '../platform/desktop_tray.dart';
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
