import '../models/models.dart';
import 'parse_models.dart';

enum AnnouncementIntent {
  assessment,
  scheduleCancellation,
  scheduleRoomChange,
  scheduleReschedule,
  ignore,
}

/// Bilingual (English + Arabic) classifier that separates real assessments,
/// single-date schedule change proposals (`UC-08.2`), and non-assessment noise.
class AssessmentClassifier {
  const AssessmentClassifier();

  static final _academicAnchorRe = RegExp(
    r'\b(quiz\s*\d*|midterm|final\s+exam|exam|lab\s+assessment|in-class\s+assignment|assignment|remake\s+exam|makeup\s+quiz|online\s+assessment|module\s+check)\b|(?:كويز|امتحان|اختبار|ميدتيرم|ميد\s*تيرم|فاينل|نهائي|شيت|تسليم|تقييم\s*معمل)',
    caseSensitive: false,
  );

  static final _promoDropRe = RegExp(
    r'\b(discount|promo|free trial|claim your free|student offer|unlock .+ free|career fair|intern(ship)?|coding assessment invitation)\b',
    caseSensitive: false,
  );

  static final _clubWorkshopRe = RegExp(
    r'\b(workshop|trivia|club quiz night|win prizes|rsvp|student club|activities dept|seminar|webinar|hackathon)\b',
    caseSensitive: false,
  );

  static final _nonAssessmentRe = RegExp(
    r'\b(attendance\s+(sheet|warning|report)|survey|feedback form|lecture slides|slides uploaded|solutions?\s+(uploaded|posted|available)|recording uploaded|office hours)\b',
    caseSensitive: false,
  );

  static final _rescheduleRescueRe = RegExp(
    r'\b(rescheduled|moved to|postponed to|remake|makeup|new date|will be held|takes? place|opens? on)\b|(?:تاجيل|موعد\s*جديد|تم\s*نقل)',
    caseSensitive: false,
  );

  static final _bareCancelRe = RegExp(
    r'\b(cancelled|canceled|no class|no lecture|no lab|no tutorial)\b|(?:ملغ[ىيه]|الغاء\s*(?:المحاضره|المعمل|السكشن)|تم\s*الغاء)',
    caseSensitive: false,
  );

  static final _classSlotWordRe = RegExp(
    r'\b(lecture|lab|tutorial|class|session)\b|(?:محاضره|معمل|سكشن)',
    caseSensitive: false,
  );

  static final _roomChangeRe = RegExp(
    r'\b(?:moved|changed|relocated|shifted)\s+to\s+(?:room|hall|lab|building)?\s*([A-Z]{1,3}\d{2,4}[A-Z]?|(?:Hall|Lab|Room)\s+[A-Za-z0-9\-]+)\b|(?:نقل\s*(?:المحاضره|المعمل|السكشن)\s*(?:الي|لـ?)\s*(?:قاعه|معمل)\s*([A-Za-z0-9\-]+))',
    caseSensitive: false,
  );

  static final _examWordRe = RegExp(
    r'\b(quiz|exam|midterm|final)\b',
    caseSensitive: false,
  );

  static final _gradeOnlyRe = RegExp(
    r'\b(grades?\s+(are\s+)?posted|marks?\s+posted|scores?\s+released)\b|(?:نزلت\s*الدرجات|تم\s*رفع\s*الدرجات)',
    caseSensitive: false,
  );

  static final _pastMaterialRe = RegExp(
    r'\b(solutions?\s+(uploaded|posted|available)|slides?\s+uploaded|recording\s+uploaded)\b',
    caseSensitive: false,
  );

  static final _strongAssessmentRe = RegExp(
    r'\b(quiz\s*\d+|midterm\s+exam|final\s+exam)\b|(?:كويز|امتحان|ميدتيرم)',
    caseSensitive: false,
  );

  static final _roomPrefixStripRe = RegExp(r'^room\s+', caseSensitive: false);

  static final _quizNumRe = RegExp(
    r'(?:\bquiz|كويز)\s*(\d{1,2})\b',
    caseSensitive: false,
  );

  AnnouncementIntent classifyIntent({
    required String subject,
    required String body,
    required String from,
    String? normSubject,
    String? normBody,
  }) {
    final normSubj = normSubject ?? normalizeBilingualText(subject);
    final normB = normBody ?? normalizeBilingualText(body);
    final combined = '$normSubj\n$normB';

    if (_promoDropRe.hasMatch(combined)) return AnnouncementIntent.ignore;
    if (_clubWorkshopRe.hasMatch(normSubj) || _clubWorkshopRe.hasMatch(from)) {
      return AnnouncementIntent.ignore;
    }

    final hasAnchor = _academicAnchorRe.hasMatch(normSubj) ||
        _academicAnchorRe.hasMatch(normB);
    final hasCancel = _bareCancelRe.hasMatch(combined);
    final hasRescue = _rescheduleRescueRe.hasMatch(combined);
    final hasClassWord = _classSlotWordRe.hasMatch(combined);

    // 1. Class cancellation / room move without being a rescheduled assessment
    if (!hasAnchor) {
      if (hasClassWord && hasCancel && !hasRescue) {
        return AnnouncementIntent.scheduleCancellation;
      }
      if (hasClassWord && _roomChangeRe.hasMatch(combined)) {
        return AnnouncementIntent.scheduleRoomChange;
      }
      return AnnouncementIntent.ignore;
    }

    // Bare cancellation without a new/rescheduled date (e.g. fixture 16)
    if (hasCancel && !hasRescue) {
      if (hasClassWord && !_examWordRe.hasMatch(normSubj)) {
        return AnnouncementIntent.scheduleCancellation;
      }
      return AnnouncementIntent.ignore;
    }

    // Grade-posted only emails are dropped UNLESS they also schedule a next/remake quiz.
    if (_gradeOnlyRe.hasMatch(combined) && !hasRescue) {
      return AnnouncementIntent.ignore;
    }

    // Past materials / surveys / attendance notices dropped unless rescued
    if (_pastMaterialRe.hasMatch(normSubj) && !hasRescue) {
      return AnnouncementIntent.ignore;
    }

    if (_nonAssessmentRe.hasMatch(normSubj) &&
        !hasRescue &&
        !_strongAssessmentRe.hasMatch(normSubj)) {
      return AnnouncementIntent.ignore;
    }

    return AnnouncementIntent.assessment;
  }

  String? extractMovedRoom(String text, {bool alreadyNormalized = false}) {
    final norm = alreadyNormalized ? text : normalizeBilingualText(text);
    final m = _roomChangeRe.firstMatch(norm);
    if (m == null) return null;
    final raw = (m.group(1) ?? m.group(2) ?? '').trim();
    return raw.replaceFirst(_roomPrefixStripRe, '').trim();
  }

  AssessmentType classifyType(
    String subject,
    String body,
    String? url, {
    String? normSubject,
    String? normBody,
  }) {
    final s = (normSubject ?? normalizeBilingualText(subject)).toLowerCase();
    final b = (normBody ?? normalizeBilingualText(body)).toLowerCase();
    if (_isFinalExamSubject(s)) {
      return AssessmentType.finalExam;
    }
    if (s.contains('midterm') || s.contains('ميدتيرم') || s.contains('ميد تيرم')) {
      return AssessmentType.midtermExam;
    }
    if (s.contains('online quiz') ||
        (url != null && url.contains('/mod/quiz')) ||
        (b.contains('online quiz') && !s.contains('class quiz')) ||
        b.contains('online assessment') ||
        s.contains('كويز اونلاين') ||
        b.contains('كويز اونلاين')) {
      return AssessmentType.onlineQuiz;
    }
    if (s.contains('in-class assignment') || s.contains('assignment') || s.contains('portfolio') || s.contains('profolio') || s.contains('شيت') || s.contains('تسليم')) {
      return AssessmentType.assignment;
    }
    if (s.contains('lab assessment') || s.contains('lab exam') || s.contains('تقييم معمل') || s.contains('امتحان معمل')) {
      return AssessmentType.labAssessment;
    }
    if (s.contains('quiz') || s.contains('كويز')) return AssessmentType.classQuiz;
    if (b.contains('midterm') || b.contains('ميدتيرم')) return AssessmentType.midtermExam;
    if (b.contains('final exam') || b.contains('فاينل')) return AssessmentType.finalExam;
    if (b.contains('assignment') || b.contains('شيت') || b.contains('تسليم')) {
      return AssessmentType.assignment;
    }
    if (b.contains('lab assessment') || b.contains('تقييم معمل')) {
      return AssessmentType.labAssessment;
    }
    return AssessmentType.classQuiz;
  }

  static final _finalExamRe = RegExp(
    r'\bfinal\s+(?:exam|test|assessment|written|practical|oral|quiz)\b|فاينل|نهائي',
    caseSensitive: false,
  );

  static bool _isFinalExamSubject(String lowerSubj) =>
      _finalExamRe.hasMatch(lowerSubj) || lowerSubj.trim() == 'final';

  String buildTitle(
    String subject,
    String body,
    String? courseCode,
    AssessmentType type, {
    String? normSubject,
    String? normBody,
  }) {
    final normSubj = normSubject ?? normalizeBilingualText(subject);
    final normB = normBody ?? normalizeBilingualText(body);
    if (type == AssessmentType.midtermExam && courseCode != null) {
      return '$courseCode Midterm Exam';
    }
    if (type == AssessmentType.finalExam && courseCode != null) {
      return '$courseCode Final Exam';
    }
    RegExpMatch? lastQuizMatch;
    for (final m in _quizNumRe.allMatches(normSubj)) {
      lastQuizMatch = m;
    }
    if (lastQuizMatch != null && courseCode != null) {
      final num = int.tryParse(lastQuizMatch.group(1)!);
      if (num != null) {
        return num >= 10 ? '$courseCode Quiz $num' : 'Quiz $num: $courseCode';
      }
    }
    if (subject.isNotEmpty && subject != '(No Subject)') return subject;
    final bodyQuiz = _quizNumRe.firstMatch(normB);
    if (bodyQuiz != null && courseCode != null) {
      return 'Quiz ${bodyQuiz.group(1)}: $courseCode';
    }
    return 'Untitled assessment';
  }
}
