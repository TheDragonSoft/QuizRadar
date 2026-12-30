import '../core/models/models.dart';

/// Typed error categories returned by resilient connectors (`04-ARCHITECTURE.md`).
enum ConnectorErrorKind {
  none,
  offline,
  invalidToken,
  authExpired,
  htmlOrCaptivePortal,
  tlsOrNetwork,
  moduleDisabled,
  serverError,
  rateLimited,
  invalidFormat,
  transient,
}

/// Typed result envelope returned by connectors so callers never crash on raw
/// `DioException`s and can cleanly log `SyncRunStatus`.
class ConnectorResult<T> {
  const ConnectorResult({
    this.data,
    required this.status,
    this.errorKind = ConnectorErrorKind.none,
    this.errorMessage,
    this.warnings = const [],
  });

  final T? data;
  final SyncRunStatus status;
  final ConnectorErrorKind errorKind;
  final String? errorMessage;
  final List<String> warnings;

  bool get isOk => status == SyncRunStatus.succeeded;
  bool get isPartial => status == SyncRunStatus.partialSuccess;
  bool get isAuthExpired =>
      status == SyncRunStatus.authExpired ||
      errorKind == ConnectorErrorKind.authExpired ||
      errorKind == ConnectorErrorKind.invalidToken;
}

class SyncPayload {
  const SyncPayload({
    this.courses = const [],
    this.assessments = const [],
    this.grades = const [],
    this.forumPosts = const [],
    this.errors = const [],
    this.notes = const [],
    this.errorKind = ConnectorErrorKind.none,
    this.cancelledExternalIds = const [],
    this.syncCacheJson,
  });

  final List<Course> courses;
  final List<Assessment> assessments;
  final List<GradeItem> grades;
  final List<ForumPost> forumPosts;
  final List<String> errors;
  final List<String> notes;
  final ConnectorErrorKind errorKind;
  final List<String> cancelledExternalIds;
  final String? syncCacheJson;

  bool get hasErrors => errors.isNotEmpty;
  bool get isAuthExpired =>
      errorKind == ConnectorErrorKind.authExpired ||
      errorKind == ConnectorErrorKind.invalidToken;
}

abstract class SourceConnector {
  String get id;
  String get displayName;

  Future<SyncPayload> sync({
    required ScheduleData schedule,
    required DateTime nowUtc,
  });
}
