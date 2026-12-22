import 'package:intl/intl.dart';

import '../core/constants/app_subjects.dart';
import '../models/study_models.dart';
import '../models/user_profile.dart';

/// Result returned by [OfflineAiEngine].
class OfflineAiResult {
  const OfflineAiResult({
    required this.reply,
    required this.handledLocally,
  });

  final String reply;
  final bool handledLocally;
}

/// Live student context supplied to the offline personal assistant.
class AssistantStudentContext {
  const AssistantStudentContext({
    required this.profile,
    this.progressMap = const {},
    this.notes = const [],
    this.attempts = const [],
    this.selectedSubjectName = 'General',
  });

  final UserProfile profile;
  final Map<String, SubjectProgress> progressMap;
  final List<StudyNote> notes;
  final List<TestAttempt> attempts;
  final String selectedSubjectName;

  int get completedChapters {
    var total = 0;
    for (final s in AppSubjects.all) {
      total += progressMap[s.id]?.completedChapters ?? 0;
    }
    return total;
  }

  int get totalChapters {
    var total = 0;
    for (final s in AppSubjects.all) {
      total += progressMap[s.id]?.totalChapters ?? s.totalChapters;
    }
    return total;
  }

  double get overallPercent =>
      totalChapters <= 0 ? 0 : (completedChapters / totalChapters) * 100;
}

/// Ultra-lightweight, zero-dependency offline AI assistant for AARTAV.
/// Handles greetings (English & Hindi/Hinglish), personal profile/progress/notes/
/// score access, time/date, quick math calculations, and study guidance.
class OfflineAiEngine {
  const OfflineAiEngine();

  OfflineAiResult respond({
    required String prompt,
    required AssistantStudentContext ctx,
  }) {
    final raw = prompt.trim();
    final lower = raw.toLowerCase();
    final name = ctx.profile.firstName;

    // 1. Safe inline math expression evaluator (e.g. "25 * 14", "calc (12+8)/4")
    final mathReply = _tryEvaluateMath(raw);
    if (mathReply != null) {
      return OfflineAiResult(reply: mathReply, handledLocally: true);
    }

    // 2. Greetings (English & Hindi/Hinglish)
    if (_matchesAny(lower, [
      RegExp(r'^(hi+|hello+|hey+|hlo+|yo+|namaste|namaskar|pranam|good\s*(morning|afternoon|evening|night)|gm|gn)\b'),
      RegExp(r'^(हाय|हेलो|हैलो|नमस्ते|प्रणाम|सुप्रभात|शुभ\s*(प्रभात|रात्रि))'),
    ]) && raw.split(RegExp(r'\s+')).length <= 5) {
      final greeting = _timeGreeting();
      return OfflineAiResult(
        reply:
            '$greeting, $name! Main **AARTAV AI** hoon — aapka lightweight offline study companion.\n\n'
            'Aap mujhse apni **progress**, **notes**, **test scores**, **date/time**, quick **math** (jaise `25 * 14`), ya **study plan** pooch sakte hain. '
            'Bade ya external sawaalon ke liye aap settings se Gemini API bhi jod sakte hain.',
        handledLocally: true,
      );
    }

    // 3. How are you / casual chat
    if (_matchesAny(lower, [
      RegExp(r'\b(how are you|how r u|kaise ho|kaisi ho|kya haal|whats up|what’s up)\b'),
      RegExp(r'(कैसे हो|कैसी हो|क्या हाल)'),
    ])) {
      return OfflineAiResult(
        reply:
            'Main bilkul ready aur energetic hoon, $name! 😊 Aaj kis subject se shuruat karni hai — ${ctx.selectedSubjectName} ya koi aur?',
        handledLocally: true,
      );
    }

    // 4. Identity / Who are you
    if (_matchesAny(lower, [
      RegExp(r'\b(who are you|your name|what are you|tum kaun|kon ho|about you)\b'),
      RegExp(r'(तुम कौन|आपका नाम|मेबाई क्या)'),
    ])) {
      return OfflineAiResult(
        reply:
            'Main **AARTAV AI** hoon — ek compact, fast offline assistant jo aapke study app ke saath bina internet ke chalta hai.\n\n'
            '• Greetings & casual chat\n'
            '• Personal access (name, class, progress, notes, scores)\n'
            '• Quick math calculator & study tips\n'
            '• Optional live Gemini API support jab aapko external jaankari chahiye',
        handledLocally: true,
      );
    }

    // 5. Thanks / Bye
    if (_matchesAny(lower, [
      RegExp(r'^(thanks|thank you|thx|ty|shukriya|dhanyawad|धन्यवाद|शुक्रिया)\b'),
    ])) {
      return OfflineAiResult(
        reply: 'Hamesha Welcome, $name! Focus ke saath padhai jaari rakhein. ✨',
        handledLocally: true,
      );
    }

    if (_matchesAny(lower, [
      RegExp(r'^(bye|goodbye|see you|alvida|ok bye|बाय|अलविदा)\b'),
    ])) {
      return OfflineAiResult(
        reply: 'Bye $name! Break lijiye aur jab bhi zaroorat ho wapas aaiye. 👋',
        handledLocally: true,
      );
    }

    // 6. Help / Capabilities
    if (_matchesAny(lower, [
      RegExp(r'\b(help|commands|what can you do|kya kar sakte|features)\b'),
      RegExp(r'(मदद|क्या कर सकते)'),
    ])) {
      return const OfflineAiResult(
        reply:
            'Yeh kuch cheezein hain jo main turant offline kar sakta hoon:\n\n'
            '• **Personal:** "My name", "My profile", "My progress", "Physics progress"\n'
            '• **Data:** "My notes", "My scores", "Subjects"\n'
            '• **Utility:** "Date", "Time", "25 * 14", "(120 + 80) / 4"\n'
            '• **Study:** "Study plan", "Revision tip", "Motivate me"\n\n'
            'Complex ya latest web jaankari ke liye upar settings icon se apni **Gemini API key** connect kar lein.',
        handledLocally: true,
      );
    }

    // 7. Personal profile / name / class
    if (_matchesAny(lower, [
      RegExp(r'\b(my name|mera naam|who am i|my profile|my class|my board|my goal)\b'),
      RegExp(r'(मेरा नाम|मेरी प्रोफाइल|मेरी क्लास)'),
    ])) {
      final grade = ctx.profile.grade ?? 'Not set';
      final board = ctx.profile.board ?? 'Not set';
      final goal = (ctx.profile.goal?.trim().isNotEmpty ?? false)
          ? ctx.profile.goal!.trim()
          : 'Not set yet';
      return OfflineAiResult(
        reply:
            'Aapki profile details:\n'
            '• **Name:** ${ctx.profile.fullName.isEmpty ? 'Student' : ctx.profile.fullName}\n'
            '• **Class / Track:** $grade\n'
            '• **Board:** $board\n'
            '• **Goal:** $goal',
        handledLocally: true,
      );
    }

    // 8. Subject-specific or overall progress
    for (final s in AppSubjects.all) {
      if (lower.contains(s.id) &&
          _matchesAny(lower, [
            RegExp(r'\b(progress|chapter|chapters|status|kitna|done|completed)\b'),
          ])) {
        final p = ctx.progressMap[s.id];
        final done = p?.completedChapters ?? 0;
        final total = p?.totalChapters ?? s.totalChapters;
        final pct = total <= 0 ? 0 : ((done / total) * 100).round();
        final topic = (p?.lastTopic.isNotEmpty ?? false)
            ? p!.lastTopic
            : s.focusAreas.first;
        return OfflineAiResult(
          reply:
              '**${s.name} Progress:** $done / $total chapters ($pct%)\n'
              '• **Current / Next focus:** $topic\n'
              '• **Key areas:** ${s.focusAreas.take(2).join(', ')}',
          handledLocally: true,
        );
      }
    }

    if (_matchesAny(lower, [
      RegExp(r'\b(my progress|overall progress|syllabus|chapters|progress|kitna hua|meri progress)\b'),
      RegExp(r'(मेरी प्रोग्रेस|सिलेबस|कितने चैप्टर)'),
    ])) {
      final pct = ctx.overallPercent.round();
      final lines = AppSubjects.all.map((s) {
        final p = ctx.progressMap[s.id];
        final done = p?.completedChapters ?? 0;
        final total = p?.totalChapters ?? s.totalChapters;
        return '• ${s.name}: $done/$total';
      }).join('\n');
      return OfflineAiResult(
        reply:
            'Aapka overall syllabus **$pct%** complete hai (${ctx.completedChapters}/${ctx.totalChapters} chapters):\n\n$lines',
        handledLocally: true,
      );
    }

    // 9. Personal Notes access
    if (_matchesAny(lower, [
      RegExp(r'\b(my notes|show notes|notes|note count|mere notes)\b'),
      RegExp(r'(मेरे नोट्स|नोट्स दिखाओ)'),
    ])) {
      if (ctx.notes.isEmpty) {
        return const OfflineAiResult(
          reply:
              'Abhi aapke paas koi saved note nahi hai. Home ya Study tab mein **Notes** kholkar apna pehla note save kar sakte hain!',
          handledLocally: true,
        );
      }
      final recent = ctx.notes
          .take(5)
          .map((n) => '• **${n.title}** (${AppSubjects.byId(n.subjectId).name})')
          .join('\n');
      return OfflineAiResult(
        reply:
            'Aapke paas total **${ctx.notes.length}** saved notes hain. Recent notes:\n\n$recent',
        handledLocally: true,
      );
    }

    // 10. Test scores / history
    if (_matchesAny(lower, [
      RegExp(r'\b(my score|my scores|test result|results|attempts|marks|avg score|score)\b'),
      RegExp(r'(रिजल्ट|स्कोर|मेरे नंबर)'),
    ])) {
      if (ctx.attempts.isEmpty) {
        return const OfflineAiResult(
          reply:
              'Abhi tak koi test attempt record nahi hua hai. **Tests** tab mein test complete karte hi aapke scores yahan dikhne lagenge.',
          handledLocally: true,
        );
      }
      final avg = (ctx.attempts
                  .map((a) => a.scorePercent)
                  .reduce((a, b) => a + b) /
              ctx.attempts.length)
          .round();
      final latest = ctx.attempts.first;
      return OfflineAiResult(
        reply:
            'Test Summary (**${ctx.attempts.length}** attempts):\n'
            '• **Average Score:** $avg%\n'
            '• **Latest Test:** ${latest.title} (${latest.scorePercent.round()}%)',
        handledLocally: true,
      );
    }

    // 11. Date & Time
    if (_matchesAny(lower, [
      RegExp(r'\b(date|today|day|time|clock|tareekh|samay|aaj)\b'),
      RegExp(r'(तारीख|समय|आज कौन सा दिन)'),
    ]) && raw.split(RegExp(r'\s+')).length <= 7) {
      final now = DateTime.now();
      return OfflineAiResult(
        reply:
            'Aaj hai **${DateFormat('EEEE, d MMMM yyyy').format(now)}** aur samay hai **${DateFormat('h:mm a').format(now)}**.',
        handledLocally: true,
      );
    }

    // 12. Subject list
    if (_matchesAny(lower, [
      RegExp(r'\b(subjects|subject list|vishay)\b'),
      RegExp(r'(विषय|सब्जेक्ट)'),
    ])) {
      final list = AppSubjects.all
          .map((s) => '• **${s.name}** — ${s.tagline}')
          .join('\n');
      return OfflineAiResult(
        reply: 'AARTAV mein yeh 6 subjects available hain:\n\n$list',
        handledLocally: true,
      );
    }

    // 13. Study plan / Revision / Motivation
    if (_matchesAny(lower, [
      RegExp(r'\b(study plan|timetable|schedule|pomodoro|revision|focus tip|study tip)\b'),
      RegExp(r'(स्टडी प्लान|टाइम टेबल|रिवीजन)'),
    ])) {
      return OfflineAiResult(
        reply:
            '${ctx.selectedSubjectName} ke liye simple **90-minute focus plan**:\n\n'
            '1. **25 min** — Ek core concept padhein & short notes likhein\n'
            '2. **5 min** — Eyes & stretch break (no phone)\n'
            '3. **25 min** — 5–8 practice questions solve karein\n'
            '4. **5 min** — Quick water break\n'
            '5. **25 min** — Mistakes review karein & chapter progress update karein\n'
            '6. **5 min** — Kal ke liye next topic note karein',
        handledLocally: true,
      );
    }

    if (_matchesAny(lower, [
      RegExp(r'\b(motivate|motivation|tired|bored|stress|himmat)\b'),
      RegExp(r'(मोटिवेशन|थक गया|मन नहीं)'),
    ])) {
      return OfflineAiResult(
        reply:
            '$name, roz sirf 1% consistent progress mahine mein bada result banati hai. Abhi bas **10 minute** ke liye ek chhota topic kholein — shuruat hi sabse bada step hai! 🌱',
        handledLocally: true,
      );
    }

    // Not handled locally -> eligible for Gemini API fallback!
    return OfflineAiResult(
      reply:
          'Main aapka offline assistant hoon — greetings, personal progress, notes, scores, math aur study plans turant de sakta hoon.\n\n'
          '"$raw" jaise external ya deep sawaal ke jawab ke liye **AARTAV AI Settings** (upar key icon) mein apni **Gemini API key** daalein, ya internet connect karke dobara koshish karein.',
      handledLocally: false,
    );
  }

  bool _matchesAny(String input, List<RegExp> patterns) {
    return patterns.any((p) => p.hasMatch(input));
  }

  String _timeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  /// Safe, lightweight recursive-descent arithmetic evaluator.
  /// Returns formatted result string if [raw] looks like a math expression.
  String? _tryEvaluateMath(String raw) {
    var expr = raw
        .toLowerCase()
        .replaceAll(RegExp(r'^(calculate|calc|solve|what is|kitna hoga)\s*'), '')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('=', '')
        .replaceAll('?', '')
        .trim();

    if (expr.isEmpty ||
        !RegExp(r'^[\d\s+\-*/().%]+$').hasMatch(expr) ||
        !RegExp(r'[+\-*/%]').hasMatch(expr)) {
      return null;
    }

    try {
      final parser = _MathParser(expr.replaceAll(' ', ''));
      final value = parser.parseExpression();
      if (!parser.isAtEnd || value.isNaN || value.isInfinite) return null;
      final formatted = value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
      return '`$expr` = **$formatted**';
    } catch (_) {
      return null;
    }
  }
}

class _MathParser {
  _MathParser(this.input);

  final String input;
  int _pos = 0;

  bool get isAtEnd => _pos >= input.length;

  double parseExpression() {
    var left = parseTerm();
    while (!isAtEnd) {
      final ch = input[_pos];
      if (ch == '+' || ch == '-') {
        _pos++;
        final right = parseTerm();
        left = ch == '+' ? left + right : left - right;
      } else {
        break;
      }
    }
    return left;
  }

  double parseTerm() {
    var left = parseFactor();
    while (!isAtEnd) {
      final ch = input[_pos];
      if (ch == '*' || ch == '/' || ch == '%') {
        _pos++;
        final right = parseFactor();
        if (ch == '*') {
          left *= right;
        } else if (ch == '/') {
          if (right == 0) throw StateError('Divide by zero');
          left /= right;
        } else {
          if (right == 0) throw StateError('Modulo by zero');
          left %= right;
        }
      } else {
        break;
      }
    }
    return left;
  }

  double parseFactor() {
    if (isAtEnd) throw const FormatException('Unexpected end');
    final ch = input[_pos];
    if (ch == '+') {
      _pos++;
      return parseFactor();
    }
    if (ch == '-') {
      _pos++;
      return -parseFactor();
    }
    if (ch == '(') {
      _pos++;
      final val = parseExpression();
      if (isAtEnd || input[_pos] != ')') {
        throw const FormatException('Missing closing parenthesis');
      }
      _pos++;
      return val;
    }
    final start = _pos;
    while (!isAtEnd &&
        ((input.codeUnitAt(_pos) >= 48 && input.codeUnitAt(_pos) <= 57) ||
            input[_pos] == '.')) {
      _pos++;
    }
    if (start == _pos) throw const FormatException('Expected number');
    return double.parse(input.substring(start, _pos));
  }
}
