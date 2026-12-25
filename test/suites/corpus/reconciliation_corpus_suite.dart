import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/reconcile/reconciliation_engine.dart';

void main() {
  const engine = ReconciliationEngine();

  test('UC-08.3: 10-scenario Reconciliation Gold Corpus passes 100%', () {
    final files = Directory('test/fixtures/corpus/reconciliation')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThanOrEqualTo(10));

    for (final file in files) {
      final name = file.uri.pathSegments.last;
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final existing = (data['existing'] as List<dynamic>)
          .map((e) => Assessment.fromJson(e as Map<String, dynamic>))
          .toList();
      final existingEv = (data['existingEvidence'] as List<dynamic>)
          .map((e) => AssessmentEvidence.fromJson(e as Map<String, dynamic>))
          .toList();
      final rawOverrides = data['overrides'] as Map<String, dynamic>? ?? const {};
      final overrides = {
        for (final entry in rawOverrides.entries)
          entry.key: AssessmentOverride.fromJson(entry.value as Map<String, dynamic>),
      };
      final splitExcl = (data['splitExclusions'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet();
      final incoming = Assessment.fromJson(data['incoming'] as Map<String, dynamic>);
      final incomingEv = AssessmentEvidence.fromJson(
        data['incomingEvidence'] as Map<String, dynamic>,
      );

      final res = engine.reconcile(
        candidate: incoming,
        incomingEvidence: incomingEv,
        existingAssessments: existing,
        existingEvidence: existingEv,
        overrides: overrides,
        splitExclusions: splitExcl,
        nowUtc: DateTime.utc(2027, 3, 10, 12, 0),
      );

      final exp = data['expected'] as Map<String, dynamic>;
      if (exp.containsKey('isNew')) {
        expect(res.isNew, exp['isNew'], reason: '$name isNew');
      }
      if (exp.containsKey('matchedId')) {
        expect(res.assessment.id, exp['matchedId'], reason: '$name matchedId');
      }
      if (exp.containsKey('confidence')) {
        expect(res.assessment.effectiveConfidence.name, exp['confidence'], reason: '$name confidence');
      }
      if (exp.containsKey('lifecycleState')) {
        expect(res.assessment.effectiveLifecycleState.name, exp['lifecycleState'], reason: '$name lifecycleState');
      }
      if (exp.containsKey('dateIso')) {
        expect(res.assessment.dateIso, exp['dateIso'], reason: '$name dateIso');
      }
      if (exp.containsKey('room')) {
        expect(res.assessment.room, exp['room'], reason: '$name room');
      }
      if (exp.containsKey('conflictDetected')) {
        expect(res.conflictDetected, exp['conflictDetected'], reason: '$name conflictDetected');
      }
      if (exp.containsKey('changeKind')) {
        expect(res.changeEvent?.kind.name, exp['changeKind'], reason: '$name changeKind');
      }
    }
  });
}
