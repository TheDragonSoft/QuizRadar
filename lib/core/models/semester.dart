import '../util/iso_date_fast.dart';
import 'domain_operations.dart';
import 'schedule_slot.dart';

const String kDefaultSemesterId = 'sem_default';
const String kDefaultSemesterName = 'Current Semester';

class Semester {
  const Semester({
    required this.id,
    required this.name,
    this.startDateIso,
    this.endDateIso,
    this.weekAAnchorIso,
    this.isActive = false,
    this.isArchived = false,
    this.createdAtIso,
  });

  final String id;
  final String name;
  final String? startDateIso;
  final String? endDateIso;
  final String? weekAAnchorIso;
  final bool isActive;
  final bool isArchived;
  final String? createdAtIso;

  /// Deterministic Week A/B calculation for [date], anchored to [weekAAnchorIso]
  /// if configured, otherwise falling back to ISO-8601 week parity.
  WeekParity parityFor(DateTime date) =>
      weekParityForSemesterDate(date, weekAAnchorIso: weekAAnchorIso);

  bool get usesIsoParityFallback =>
      weekAAnchorIso == null || weekAAnchorIso!.trim().isEmpty;

  Semester copyWith({
    String? name,
    String? startDateIso,
    String? endDateIso,
    String? weekAAnchorIso,
    bool clearStartDate = false,
    bool clearEndDate = false,
    bool clearWeekAAnchor = false,
    bool? isActive,
    bool? isArchived,
    String? createdAtIso,
  }) => Semester(
    id: id,
    name: name ?? this.name,
    startDateIso: clearStartDate ? null : (startDateIso ?? this.startDateIso),
    endDateIso: clearEndDate ? null : (endDateIso ?? this.endDateIso),
    weekAAnchorIso: clearWeekAAnchor
        ? null
        : (weekAAnchorIso ?? this.weekAAnchorIso),
    isActive: isActive ?? this.isActive,
    isArchived: isArchived ?? this.isArchived,
    createdAtIso: createdAtIso ?? this.createdAtIso,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (startDateIso != null) 'startDateIso': startDateIso,
    if (endDateIso != null) 'endDateIso': endDateIso,
    if (weekAAnchorIso != null) 'weekAAnchorIso': weekAAnchorIso,
    'isActive': isActive,
    'isArchived': isArchived,
    if (createdAtIso != null) 'createdAtIso': createdAtIso,
  };

  factory Semester.fromJson(Map<String, dynamic> json) => Semester(
    id: (json['id'] as String).trim(),
    name: (json['name'] as String? ?? kDefaultSemesterName).trim(),
    startDateIso: _cleanIso(json['startDateIso'] as String?),
    endDateIso: _cleanIso(json['endDateIso'] as String?),
    weekAAnchorIso: _cleanIso(json['weekAAnchorIso'] as String?),
    isActive: json['isActive'] == true || json['isActive'] == 1,
    isArchived: json['isArchived'] == true || json['isArchived'] == 1,
    createdAtIso: _cleanIso(json['createdAtIso'] as String?),
  );

  static String? _cleanIso(String? raw) {
    final t = raw?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}

/// Validates semester create/edit inputs (`UC-01.3`, `UC-01.4`).
void validateSemesterInput({
  required String name,
  String? startDateIso,
  String? endDateIso,
  String? weekAAnchorIso,
  required List<Semester> existingSemesters,
  String? editingSemesterId,
}) {
  final errors = <String, String>{};
  final trimmed = name.trim();
  if (trimmed.isEmpty) {
    errors['name'] = 'Enter a semester name.';
  } else if (trimmed.length > 60) {
    errors['name'] = 'Keep the semester name to 60 characters or fewer.';
  } else {
    final norm = trimmed.toLowerCase();
    final duplicate = existingSemesters.any(
      (s) =>
          !s.isArchived &&
          s.id != editingSemesterId &&
          s.name.trim().toLowerCase() == norm,
    );
    if (duplicate) {
      errors['name'] =
          'A semester named "$trimmed" already exists. Choose a different name.';
    }
  }

  DateTime? startDt;
  if (startDateIso != null && startDateIso.trim().isNotEmpty) {
    startDt = _parseStrictIsoDate(startDateIso.trim());
    if (startDt == null) {
      errors['startDateIso'] = 'Enter a valid start date (YYYY-MM-DD).';
    }
  }

  DateTime? endDt;
  if (endDateIso != null && endDateIso.trim().isNotEmpty) {
    endDt = _parseStrictIsoDate(endDateIso.trim());
    if (endDt == null) {
      errors['endDateIso'] = 'Enter a valid end date (YYYY-MM-DD).';
    }
  }

  if (startDt != null && endDt != null && !endDt.isAfter(startDt)) {
    errors['endDateIso'] = 'End date must be after the start date.';
  }

  if (weekAAnchorIso != null && weekAAnchorIso.trim().isNotEmpty) {
    if (_parseStrictIsoDate(weekAAnchorIso.trim()) == null) {
      errors['weekAAnchorIso'] = 'Enter a valid Week A date (YYYY-MM-DD).';
    }
  }

  if (errors.isNotEmpty) {
    throw FieldValidationException(errors);
  }
}

DateTime? _parseStrictIsoDate(String raw) => parseStrictIsoDateUtc(raw);

/// Parses [weekAAnchorIso] into the Unix epoch day of that anchor week's
/// Monday (for O(1) reuse across batch parity calculations), or `null`.
int? parseWeekAAnchorMonday(String? weekAAnchorIso) {
  final anchorRaw = weekAAnchorIso?.trim();
  if (anchorRaw == null || anchorRaw.isEmpty) return null;
  var anchorDay = parseIsoDateDays(anchorRaw);
  if (anchorDay == null) {
    final anchorDt = DateTime.tryParse(anchorRaw);
    if (anchorDt == null) return null;
    anchorDay = daysFromCivil(anchorDt.year, anchorDt.month, anchorDt.day);
  }
  return anchorDay - ((anchorDay + 3) % 7);
}

/// Computes Week A/B parity directly from a Unix epoch day and optional
/// pre-parsed [anchorMondayDay] (zero allocations when anchor is provided).
WeekParity weekParityForEpochDay(int targetEpochDay, {int? anchorMondayDay}) {
  if (anchorMondayDay != null) {
    final targetMonday = targetEpochDay - ((targetEpochDay + 3) % 7);
    final weekOffset = (targetMonday - anchorMondayDay) ~/ 7;
    return weekOffset.isEven ? WeekParity.weekA : WeekParity.weekB;
  }
  final targetUtc = DateTime.fromMillisecondsSinceEpoch(
    targetEpochDay * Duration.millisecondsPerDay,
    isUtc: true,
  );
  final thursday = targetUtc.add(Duration(days: DateTime.thursday - targetUtc.weekday));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  final isoWeek = (thursday.difference(jan1).inDays ~/ 7) + 1;
  return isoWeek.isOdd ? WeekParity.weekA : WeekParity.weekB;
}

/// Computes Week A/B parity using DST-safe UTC Monday calendar math.
///
/// When [weekAAnchorIso] is provided and valid, uses:
/// `floor((mondayOf(date) - mondayOf(anchor)).inDays / 7) % 2`:
/// even week offsets = Week A, odd week offsets = Week B (including negative
/// offsets prior to the anchor, via Dart's Euclidean `~/ 7` / `isEven`).
/// When omitted, falls back to standard ISO-8601 week parity (odd = Week A).
WeekParity weekParityForSemesterDate(
  DateTime date, {
  String? weekAAnchorIso,
}) {
  final targetDay = daysFromCivil(date.year, date.month, date.day);
  final anchorMonday = parseWeekAAnchorMonday(weekAAnchorIso);
  return weekParityForEpochDay(targetDay, anchorMondayDay: anchorMonday);
}
