import '../models/models.dart';

/// Pure-Dart storage contract implemented by [LocalStore] (SQLite) in production
/// and [InMemoryStore] in fast Flutter widget tests (avoids FakeAsync/Isolate deadlocks).
abstract class AppStore {
  Future<void> close();

  Future<String?> getConfig(String key);
  Future<void> setConfig(String key, String value);
  Future<void> deleteConfig(String key);

  Future<List<Course>> loadCourses();
  Future<void> saveCourse(Course course);
  Future<void> saveCourses(List<Course> courses);
  Future<void> deleteCourse(String id);

  Future<List<ScheduleSlot>> loadSlots();
  Future<void> saveSlot(ScheduleSlot slot);
  Future<void> replaceAllSlots(List<ScheduleSlot> slots);
  Future<void> deleteSlot(String id);

  Future<List<Assessment>> loadAssessments();
  Future<void> upsertAssessments(List<Assessment> list);
  Future<void> deleteAssessment(String id);

  Future<List<GradeItem>> loadGradeItems();
  Future<void> upsertGradeItems(List<GradeItem> items);

  Future<List<ForumPost>> loadForumPosts();
  Future<void> upsertForumPosts(List<ForumPost> posts);

  Future<List<ChangeEvent>> loadChangeEvents({int limit = 60});
  Future<void> addChangeEvents(List<ChangeEvent> events);
  Future<void> markAllChangesSeen();
  Future<void> markChangeSeen(String id);

  Future<Set<String>> loadCompletedTopics();
  Future<void> setTopicDone(String key, bool done);

  Future<List<CustomCalendarEvent>> loadCustomEvents();
  Future<void> saveCustomEvent(CustomCalendarEvent event);
  Future<void> deleteCustomEvent(String id);
}

class InMemoryStore implements AppStore {
  final _kv = <String, String>{};
  final _courses = <String, Course>{};
  final _slots = <String, ScheduleSlot>{};
  final _assessments = <String, Assessment>{};
  final _grades = <String, GradeItem>{};
  final _posts = <String, ForumPost>{};
  final _changes = <String, ChangeEvent>{};
  final _topics = <String>{};
  final _events = <String, CustomCalendarEvent>{};

  @override
  Future<void> close() async {}

  @override
  Future<String?> getConfig(String key) async => _kv[key];
  @override
  Future<void> setConfig(String key, String value) async => _kv[key] = value;
  @override
  Future<void> deleteConfig(String key) async => _kv.remove(key);

  @override
  Future<List<Course>> loadCourses() async =>
      _courses.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  @override
  Future<void> saveCourse(Course course) async => _courses[course.id] = course;
  @override
  Future<void> saveCourses(List<Course> courses) async {
    for (final c in courses) {
      _courses[c.id] = c;
    }
  }

  @override
  Future<void> deleteCourse(String id) async {
    _courses.remove(id);
    _slots.removeWhere((_, s) => s.courseId == id);
  }

  @override
  Future<List<ScheduleSlot>> loadSlots() async => _slots.values.toList();
  @override
  Future<void> saveSlot(ScheduleSlot slot) async => _slots[slot.id] = slot;
  @override
  Future<void> replaceAllSlots(List<ScheduleSlot> slots) async {
    _slots
      ..clear()
      ..addEntries(slots.map((s) => MapEntry(s.id, s)));
  }

  @override
  Future<void> deleteSlot(String id) async => _slots.remove(id);

  @override
  Future<List<Assessment>> loadAssessments() async =>
      _assessments.values.toList();
  @override
  Future<void> upsertAssessments(List<Assessment> list) async {
    for (final a in list) {
      _assessments[a.id] = a;
    }
  }

  @override
  Future<void> deleteAssessment(String id) async => _assessments.remove(id);

  @override
  Future<List<GradeItem>> loadGradeItems() async => _grades.values.toList();
  @override
  Future<void> upsertGradeItems(List<GradeItem> items) async {
    for (final g in items) {
      _grades[g.id] = g;
    }
  }

  @override
  Future<List<ForumPost>> loadForumPosts() async => _posts.values.toList()
    ..sort((a, b) => b.modifiedEpoch.compareTo(a.modifiedEpoch));
  @override
  Future<void> upsertForumPosts(List<ForumPost> posts) async {
    for (final p in posts) {
      _posts[p.id] = p;
    }
  }

  @override
  Future<List<ChangeEvent>> loadChangeEvents({int limit = 60}) async {
    final list = _changes.values.toList()
      ..sort((a, b) => b.detectedAtIso.compareTo(a.detectedAtIso));
    return list.take(limit).toList();
  }

  @override
  Future<void> addChangeEvents(List<ChangeEvent> events) async {
    for (final e in events) {
      _changes[e.id] = e;
    }
  }

  @override
  Future<void> markAllChangesSeen() async {
    for (final k in _changes.keys.toList()) {
      _changes[k] = _changes[k]!.copyWith(seen: true);
    }
  }

  @override
  Future<void> markChangeSeen(String id) async {
    if (_changes.containsKey(id)) {
      _changes[id] = _changes[id]!.copyWith(seen: true);
    }
  }

  @override
  Future<Set<String>> loadCompletedTopics() async => Set.from(_topics);
  @override
  Future<void> setTopicDone(String key, bool done) async {
    if (done) {
      _topics.add(key);
    } else {
      _topics.remove(key);
    }
  }

  @override
  Future<List<CustomCalendarEvent>> loadCustomEvents() async =>
      _events.values.toList();
  @override
  Future<void> saveCustomEvent(CustomCalendarEvent event) async =>
      _events[event.id] = event;
  @override
  Future<void> deleteCustomEvent(String id) async => _events.remove(id);
}
