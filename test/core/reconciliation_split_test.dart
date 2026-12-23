import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/state/radar_actions.dart';

void main() {
  test('UC-08.4 & UC-08.5: resolveConflict and splitEvidence persist overrides & prevent re-merge', () async {
    final store = InMemoryStore();
    await store.upsertAssessments([
      const Assessment(
        id: 'a1',
        courseId: 'CS312',
        title: 'Lab Quiz',
        type: AssessmentType.labAssessment,
        source: AssessmentSource.moodle,
        dateIso: '2027-03-16',
        lifecycleState: AssessmentLifecycleState.conflicted,
        confidence: ConfidenceTier.conflicted,
      ),
    ]);
    await store.upsertEvidence([
      const AssessmentEvidence(
        id: 'ev1',
        assessmentId: 'a1',
        source: AssessmentSource.moodle,
        externalId: 'm_50',
        extractedDateIso: '2027-03-16',
        extractedTime: '09:00',
        extractedRoom: 'B204',
        observedAtIso: '2027-03-01T10:00:00Z',
        isConflicting: true,
      ),
      const AssessmentEvidence(
        id: 'ev2',
        assessmentId: 'a1',
        source: AssessmentSource.gmail,
        externalId: 'g_77',
        extractedDateIso: '2027-03-18',
        extractedTime: '12:00',
        extractedRoom: 'Lab 3',
        observedAtIso: '2027-03-02T10:00:00Z',
        isConflicting: true,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(radarNotifierProvider.future);
    final radar = container.read(radarNotifierProvider.notifier);

    // Resolve using Professor Email (ev2)
    final resolved = await radar.resolveConflict('a1', const UseEvidenceChoice('ev2'));
    expect(resolved.assessment.dateIso, '2027-03-18');
    expect(resolved.assessment.room, 'Lab 3');
    expect(resolved.assessment.lifecycleState, AssessmentLifecycleState.scheduled);
    expect(resolved.assessment.provenanceNote, 'Resolved by you using Professor Email.');

    // Split ev2 out into its own standalone item and verify exclusion pair persists
    final split = await radar.splitEvidence('a1', 'ev2');
    expect(split.splitAssessment.id, isNot('a1'));
    expect(split.newExclusionPairKeys, contains('gmail:g_77||moodle:m_50'));

    final exclusions = await RadarActions(store).loadSplitExclusions();
    expect(exclusions, contains('gmail:g_77||moodle:m_50'));
    expect(container.read(radarNotifierProvider).requireValue.assessments, hasLength(2));
  });
}
