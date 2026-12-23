import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';

void main() {
  group('UC-01.4: Semester Week-A Parity Anchor', () {
    test('anchored parity alternates deterministically across weeks, DST, and year rollover', () {
      const sem = Semester(
        id: 'sem_fall_26',
        name: 'Fall 2026',
        weekAAnchorIso: '2026-09-16', // Wednesday of Week A (Monday = 2026-09-14)
        isActive: true,
      );

      // Same week (Mon..Sun of anchor week) -> Week A
      expect(sem.parityFor(DateTime(2026, 9, 14)), WeekParity.weekA);
      expect(sem.parityFor(DateTime(2026, 9, 16)), WeekParity.weekA);
      expect(sem.parityFor(DateTime(2026, 9, 20)), WeekParity.weekA);

      // Next week -> Week B
      expect(sem.parityFor(DateTime(2026, 9, 21)), WeekParity.weekB);
      expect(sem.parityFor(DateTime(2026, 9, 27)), WeekParity.weekB);

      // Two weeks later -> Week A
      expect(sem.parityFor(DateTime(2026, 9, 28)), WeekParity.weekA);

      // Week BEFORE anchor -> Week B (negative Euclidean floor offset -1)
      expect(sem.parityFor(DateTime(2026, 9, 7)), WeekParity.weekB);
      expect(sem.parityFor(DateTime(2026, 9, 13)), WeekParity.weekB);

      // Across DST transition (Nov 2026) and year boundary (Dec 2026 -> Jan 2027)
      // 2026-12-28 is 15 weeks after 2026-09-14 -> odd -> Week B
      expect(sem.parityFor(DateTime(2026, 12, 28)), WeekParity.weekB);
      // 2027-01-04 is 16 weeks after 2026-09-14 -> even -> Week A
      expect(sem.parityFor(DateTime(2027, 1, 4)), WeekParity.weekA);
    });

    test('clearing anchor falls back cleanly to ISO-8601 week parity', () {
      const sem = Semester(
        id: 'sem_iso',
        name: 'Spring 2027',
        isActive: true,
      );
      expect(sem.usesIsoParityFallback, isTrue);
      // 2027-01-04 is ISO week 1 (odd -> Week A)
      expect(sem.parityFor(DateTime(2027, 1, 4)), WeekParity.weekA);
      // 2027-01-11 is ISO week 2 (even -> Week B)
      expect(sem.parityFor(DateTime(2027, 1, 11)), WeekParity.weekB);
    });
  });
}
