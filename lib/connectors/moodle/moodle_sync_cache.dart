import 'dart:convert';

/// Non-secret watermark for a Moodle forum (`mod_forum_get_forums_by_courses`).
class ForumCacheEntry {
  const ForumCacheEntry({
    required this.timeModified,
    required this.numDiscussions,
    required this.courseId,
    required this.postIds,
  });

  final int timeModified;
  final int numDiscussions;
  final String courseId;
  final List<String> postIds;

  bool matches({
    required int timeModified,
    required int numDiscussions,
    required String courseId,
  }) =>
      this.timeModified == timeModified &&
      this.numDiscussions == numDiscussions &&
      this.courseId == courseId;

  Map<String, dynamic> toJson() => {
    'tm': timeModified,
    'nd': numDiscussions,
    'cid': courseId,
    'pids': postIds,
  };

  static ForumCacheEntry? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final tm = (raw['tm'] as num?)?.toInt();
    final nd = (raw['nd'] as num?)?.toInt();
    final cid = raw['cid'] as String?;
    final pids = (raw['pids'] as List<dynamic>?)
        ?.whereType<String>()
        .toList();
    if (tm == null || nd == null || cid == null || pids == null) return null;
    return ForumCacheEntry(
      timeModified: tm,
      numDiscussions: nd,
      courseId: cid,
      postIds: pids,
    );
  }
}

/// Non-secret metadata watermark for a Moodle assignment (`mod_assign_get_assignments`).
class AssignmentCacheEntry {
  const AssignmentCacheEntry({
    required this.timeModified,
    required this.dueEpoch,
    required this.cutoffEpoch,
    this.extensionDueEpoch = 0,
  });

  final int timeModified;
  final int dueEpoch;
  final int cutoffEpoch;
  final int extensionDueEpoch;

  bool matchesMetadata(AssignmentCacheEntry other) =>
      timeModified == other.timeModified &&
      dueEpoch == other.dueEpoch &&
      cutoffEpoch == other.cutoffEpoch;

  AssignmentCacheEntry withExtension(int extEpoch) => AssignmentCacheEntry(
    timeModified: timeModified,
    dueEpoch: dueEpoch,
    cutoffEpoch: cutoffEpoch,
    extensionDueEpoch: extEpoch,
  );

  Map<String, dynamic> toJson() => {
    'tm': timeModified,
    'due': dueEpoch,
    'cut': cutoffEpoch,
    if (extensionDueEpoch > 0) 'ext': extensionDueEpoch,
  };

  static AssignmentCacheEntry? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final tm = (raw['tm'] as num?)?.toInt();
    final due = (raw['due'] as num?)?.toInt();
    final cut = (raw['cut'] as num?)?.toInt();
    if (tm == null || due == null || cut == null) return null;
    return AssignmentCacheEntry(
      timeModified: tm,
      dueEpoch: due,
      cutoffEpoch: cut,
      extensionDueEpoch: (raw['ext'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Non-secret metadata watermark for a Moodle quiz (`mod_quiz_get_quizzes_by_courses`).
class QuizCacheEntry {
  const QuizCacheEntry({
    required this.timeModified,
    required this.closeEpoch,
  });

  final int timeModified;
  final int closeEpoch;

  bool matchesMetadata(QuizCacheEntry other) =>
      timeModified == other.timeModified && closeEpoch == other.closeEpoch;

  bool closedMoreThanDaysAgo(DateTime nowUtc, int days) {
    if (closeEpoch <= 0) return false;
    final closeUtc = DateTime.fromMillisecondsSinceEpoch(
      closeEpoch * 1000,
      isUtc: true,
    );
    return closeUtc.isBefore(nowUtc.toUtc().subtract(Duration(days: days)));
  }

  Map<String, dynamic> toJson() => {'tm': timeModified, 'cls': closeEpoch};

  static QuizCacheEntry? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final tm = (raw['tm'] as num?)?.toInt();
    final cls = (raw['cls'] as num?)?.toInt();
    if (tm == null || cls == null) return null;
    return QuizCacheEntry(timeModified: tm, closeEpoch: cls);
  }
}

/// Non-secret incremental sync watermark & broken-gradebook TTL cache stored in
/// SQLite `kv['moodle_sync_cache']` (`UC-05.4`). Never stores tokens, URLs, or credentials.
class MoodleSyncCache {
  const MoodleSyncCache({
    this.forums = const {},
    this.assignments = const {},
    this.quizzes = const {},
    this.brokenGradebookEpochSec = const {},
  });

  static const int schemaVersion = 1;
  static const String configKey = 'moodle_sync_cache';
  static const Duration brokenGradebookTtl = Duration(hours: 24);
  static const MoodleSyncCache empty = MoodleSyncCache();

  final Map<int, ForumCacheEntry> forums;
  final Map<int, AssignmentCacheEntry> assignments;
  final Map<int, QuizCacheEntry> quizzes;
  final Map<int, int> brokenGradebookEpochSec;

  bool get isEmpty =>
      forums.isEmpty &&
      assignments.isEmpty &&
      quizzes.isEmpty &&
      brokenGradebookEpochSec.isEmpty;

  /// Returns Moodle course IDs whose broken-gradebook circuit breaker is still
  /// within the 24h TTL window at [nowUtc].
  Set<int> activeBrokenGradebookCourses(DateTime nowUtc) {
    if (brokenGradebookEpochSec.isEmpty) return const {};
    final cutoffSec =
        nowUtc.toUtc().subtract(brokenGradebookTtl).millisecondsSinceEpoch ~/
            1000;
    return {
      for (final e in brokenGradebookEpochSec.entries)
        if (e.value >= cutoffSec) e.key,
    };
  }

  /// Merges freshly detected broken courses with unexpired cached timestamps,
  /// preserving original timestamps so entries still expire after 24h.
  static Map<int, int> mergeBrokenGradebookEpochs({
    required MoodleSyncCache? previous,
    required Set<int> brokenCourses,
    required DateTime nowUtc,
  }) {
    final nowSec = nowUtc.toUtc().millisecondsSinceEpoch ~/ 1000;
    final cutoffSec =
        nowUtc.toUtc().subtract(brokenGradebookTtl).millisecondsSinceEpoch ~/
            1000;
    final prevMap = previous?.brokenGradebookEpochSec ?? const <int, int>{};
    final out = <int, int>{};
    for (final cid in brokenCourses) {
      final existing = prevMap[cid];
      out[cid] = (existing != null && existing >= cutoffSec) ? existing : nowSec;
    }
    return out;
  }

  String encode() => jsonEncode({
    'v': schemaVersion,
    'f': {for (final e in forums.entries) '${e.key}': e.value.toJson()},
    'a': {for (final e in assignments.entries) '${e.key}': e.value.toJson()},
    'q': {for (final e in quizzes.entries) '${e.key}': e.value.toJson()},
    'bg': {
      for (final e in brokenGradebookEpochSec.entries) '${e.key}': e.value,
    },
  });

  static MoodleSyncCache decode(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return empty;
    try {
      final root = jsonDecode(rawJson);
      if (root is! Map<String, dynamic>) return empty;
      if ((root['v'] as num?)?.toInt() != schemaVersion) return empty;

      final forums = <int, ForumCacheEntry>{};
      final rawF = root['f'];
      if (rawF is Map<String, dynamic>) {
        for (final e in rawF.entries) {
          final id = int.tryParse(e.key);
          final entry = ForumCacheEntry.fromJson(e.value);
          if (id != null && entry != null) forums[id] = entry;
        }
      }

      final assignments = <int, AssignmentCacheEntry>{};
      final rawA = root['a'];
      if (rawA is Map<String, dynamic>) {
        for (final e in rawA.entries) {
          final id = int.tryParse(e.key);
          final entry = AssignmentCacheEntry.fromJson(e.value);
          if (id != null && entry != null) assignments[id] = entry;
        }
      }

      final quizzes = <int, QuizCacheEntry>{};
      final rawQ = root['q'];
      if (rawQ is Map<String, dynamic>) {
        for (final e in rawQ.entries) {
          final id = int.tryParse(e.key);
          final entry = QuizCacheEntry.fromJson(e.value);
          if (id != null && entry != null) quizzes[id] = entry;
        }
      }

      final broken = <int, int>{};
      final rawBg = root['bg'];
      if (rawBg is Map<String, dynamic>) {
        for (final e in rawBg.entries) {
          final cid = int.tryParse(e.key);
          final ts = (e.value as num?)?.toInt();
          if (cid != null && ts != null) broken[cid] = ts;
        }
      }

      return MoodleSyncCache(
        forums: forums,
        assignments: assignments,
        quizzes: quizzes,
        brokenGradebookEpochSec: broken,
      );
    } catch (_) {
      return empty;
    }
  }
}
