import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../core/constants/app_subjects.dart';
import '../models/study_models.dart';
import '../models/user_profile.dart';

/// Result returned by [OfflineAiEngine] with explicit confidence scoring,
/// follow-up chip suggestions, and matched topic id for context tracking.
class OfflineAiResult {
  const OfflineAiResult({
    required this.reply,
    required this.handledLocally,
    this.confidence = 0.0,
    this.topicId,
    this.suggestedFollowUps = const [],
  });

  final String reply;
  final bool handledLocally;

  /// `0.0` (unknown) to `1.0` (exact deterministic answer).
  /// - `>= 0.80`: High confidence — answer offline immediately.
  /// - `0.55..0.79`: Moderate — answer offline if no online AI is available;
  ///   escalate to Gemini if the user asks for deeper detail.
  /// - `< 0.55`: Uncertain — cleanly route to Gemini API.
  final double confidence;

  final String? topicId;
  final List<String> suggestedFollowUps;
}

/// Snapshot of the signed-in student's real Firestore data + short-term
/// conversation window used for personal access and follow-up resolution.
class AssistantStudentContext {
  const AssistantStudentContext({
    required this.profile,
    required this.progressMap,
    required this.notes,
    required this.attempts,
    required this.selectedSubjectName,
    this.recentHistory = const [],
  });

  final UserProfile profile;
  final Map<String, SubjectProgress> progressMap;
  final List<StudyNote> notes;
  final List<TestAttempt> attempts;
  final String selectedSubjectName;
  final List<AiChatMessage> recentHistory;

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

enum _ReplyLang { english, hinglish, hindi }

class _KnowledgeEntry {
  const _KnowledgeEntry({
    required this.id,
    required this.keywords,
    required this.en,
    required this.hi,
    this.exampleEn,
    this.exampleHi,
    this.followUps = const [],
  });

  final String id;
  final List<String> keywords;
  final String en;
  final String hi;
  final String? exampleEn;
  final String? exampleHi;
  final List<String> followUps;

  String forLang(_ReplyLang lang) =>
      lang == _ReplyLang.english ? en : hi;

  String? exampleForLang(_ReplyLang lang) =>
      lang == _ReplyLang.english ? exampleEn : exampleHi;
}

/// High-speed, zero-bloat bilingual (English + Hindi Devanagari + Hinglish)
/// local AI engine featuring:
/// - Lazy inverted keyword index for O(k) retrieval
/// - Stop-word filtering + bilingual synonym expansion
/// - Explicit confidence scoring (`0.0 – 1.0`) for clean Gemini routing
/// - Short-term conversation context resolution (follow-up "example", "in Hindi")
/// - Deterministic math/algebra/unit engine (arithmetic, sqrt, cbrt, %, avg,
///   factorial, quadratic roots, simple interest, 7 unit conversion families)
/// - 60+ curated bilingual Physics, Chemistry, Math, Biology, Grammar,
///   History/Polity/Geography, Space/ISRO, Computer Science & Study entries
class OfflineAiEngine {
  const OfflineAiEngine();

  // Lazily constructed inverted index built once per process.
  static Map<String, List<int>>? _tokenIndex;

  static Map<String, List<int>> _ensureIndex() {
    final existing = _tokenIndex;
    if (existing != null) return existing;

    final index = <String, List<int>>{};

    for (var i = 0; i < _knowledgeBase.length; i++) {
      final entry = _knowledgeBase[i];
      final seenTokens = <String>{};
      for (final kw in entry.keywords) {
        for (final tok in _tokenize(kw.toLowerCase())) {
          if (tok.isEmpty || _stopWords.contains(tok)) continue;
          if (seenTokens.add(tok)) {
            index.putIfAbsent(tok, () => <int>[]).add(i);
          }
        }
      }
    }

    _tokenIndex = index;
    return index;
  }

  OfflineAiResult respond({
    required String prompt,
    required AssistantStudentContext ctx,
  }) {
    final raw = prompt.trim();
    if (raw.isEmpty) {
      return const OfflineAiResult(
        reply: 'Ask me a question anytime!',
        handledLocally: true,
        confidence: 1.0,
      );
    }

    final lower = raw.toLowerCase();
    final lang = _detectLanguage(raw, lower);
    final name = ctx.profile.firstName;
    final wordCount = raw.split(RegExp(r'\s+')).length;

    // 1. Unit converter (length, mass, temp, time, storage, speed, angle)
    final unitReply = _tryUnitConvert(lower, lang);
    if (unitReply != null) {
      return OfflineAiResult(
        reply: unitReply,
        handledLocally: true,
        confidence: 1.0,
        topicId: 'unit_convert',
      );
    }

    // 2. Deterministic Math, Quadratic, Factorial, Simple Interest, Avg, %
    final mathReply = _tryEvaluateMath(lower, lang);
    if (mathReply != null) {
      return OfflineAiResult(
        reply: mathReply,
        handledLocally: true,
        confidence: 1.0,
        topicId: 'math_eval',
      );
    }

    // 3. Context-aware follow-up handling ("give example", "in Hindi", "formula?")
    final followUp = _tryHandleFollowUp(lower, lang, ctx);
    if (followUp != null) {
      return followUp;
    }

    // 4. Greetings (short greeting messages only)
    if (wordCount <= 5 &&
        _matchesAny(lower, [
          RegExp(
            r'^(hi+|hello+|hey+|hlo+|yo+|namaste|namaskar|pranam|radhe radhe|good\s*(morning|afternoon|evening|night)|gm|gn|sup|hola)\b',
          ),
          RegExp(
            r'^(हाय|हेलो|हैलो|नमस्ते|नमस्कार|प्रणाम|सुप्रभात|शुभ\s*(प्रभात|रात्रि|संध्या))',
          ),
        ])) {
      final greeting = _timeGreeting(lang);
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          '$greeting, $name! मैं **AARTAV AI** हूँ — आपका तेज़ ऑफ़लाइन + Gemini स्टडी असिस्टेंट।\n\n'
              'आप मुझसे हिंदी या अंग्रेज़ी में **प्रोग्रेस**, **नोट्स**, **स्कोर**, **गणित** (`25 * 14`, `15% of 200`, `quad 1 -5 6`, `5!`), **यूनिट कन्वर्ज़न** (`5 km to m`, `36 km/h to m/s`), और **Science/Math/GK के 60+ टॉपिक** पूछ सकते हैं!',
        _ReplyLang.hinglish =>
          '$greeting, $name! Main **AARTAV AI** hoon — aapka fast offline + Gemini study assistant.\n\n'
              'Mujhse **progress**, **notes**, **scores**, **math** (`25 * 14`, `quad 1 -5 6`, `5!`), **unit convert** (`5 km to m`, `36 km/h to m/s`), aur **60+ Science/Math/GK** topics pooch sakte hain!',
        _ReplyLang.english =>
          '$greeting, $name! I am **AARTAV AI**, your fast offline + Gemini study companion.\n\n'
              'Ask me about your **progress**, **notes**, **scores**, **math** (`25 * 14`, `15% of 200`, `quad 1 -5 6`, `5!`), **unit conversions** (`5 km to m`, `36 km/h to m/s`), or **60+ Science, Math, Grammar & GK** topics!',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 1.0,
        topicId: 'greeting',
        suggestedFollowUps: const ['My progress', 'Study plan', 'Newton laws'],
      );
    }

    // 5. Casual conversation
    if (_matchesAny(lower, [
      RegExp(
        r'\b(how are you|how r u|kaise ho|kaisi ho|kya haal|whats up|what’s up|kya chal raha)\b',
      ),
      RegExp(r'(कैसे हो|कैसी हो|क्या हाल|क्या चल रहा)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'मैं बिल्कुल बढ़िया और तैयार हूँ, $name! 😊 आज **${ctx.selectedSubjectName}** पढ़ें या कोई सवाल हल करें?',
        _ReplyLang.hinglish =>
          'Main bilkul ready aur badiya hoon, $name! 😊 Aaj **${ctx.selectedSubjectName}** padhein ya koi sawal solve karein?',
        _ReplyLang.english =>
          'I am doing great and ready to help, $name! 😊 Would you like to study **${ctx.selectedSubjectName}** or check your progress?',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 0.98,
        topicId: 'casual',
      );
    }

    // 6. Identity / Who are you
    if (_matchesAny(lower, [
      RegExp(
        r'\b(who are you|your name|what are you|tum kaun|kon ho|kaun ho|about you|who made you)\b',
      ),
      RegExp(r'(तुम कौन|आप कौन|तुम्हारा नाम|आर्तव क्या)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'मैं **AARTAV AI** हूँ — AARTAV ऐप का हाइब्रिड स्टडी असिस्टेंट (तेज़ ऑफ़लाइन इंजन + Gemini API फ़ॉलबैक)।\n\n'
              '• 60+ द्विभाषी विषय (Physics, Chemistry, Math, Biology, Grammar, GK, Space, CS)\n'
              '• स्मार्ट कैलकुलेटर (Arithmetic, Quadratic, Factorial, SI, Units)\n'
              '• पर्सनल डेटा एक्सेस (प्रोफ़ाइल, प्रोग्रेस, नोट्स, स्कोर)\n'
              '• कठिन या ताज़ा सवालों के लिए सुरक्षित **Gemini Streaming** व **BYOK** विकल्प',
        _ =>
          'I am **AARTAV AI**, the hybrid study assistant inside **AARTAV** (fast local engine + optional Gemini streaming).\n\n'
              '• 60+ bilingual topics (Physics, Chemistry, Math, Biology, Grammar, GK, Space, CS)\n'
              '• Math & Unit engine (arithmetic, quadratic roots, factorial, SI, conversions)\n'
              '• Personal access (profile, progress, notes, test scores)\n'
              '• Daily-capped shared **Gemini API** + unlimited **BYOK** key option',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 0.99,
        topicId: 'identity',
      );
    }

    // 7. Thanks / Bye
    if (wordCount <= 6 &&
        _matchesAny(lower, [
          RegExp(
            r'\b(thanks|thank you|thx|ty|shukriya|dhanyawad|bahut achha|nice|awesome|good job)\b',
          ),
          RegExp(r'(धन्यवाद|शुक्रिया|थैंक्यू|बहुत अच्छा)'),
        ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'आपका स्वागत है, $name! ऐसे ही फोकस के साथ आगे बढ़ते रहें। ✨',
        _ReplyLang.hinglish =>
          'Always welcome, $name! Focus ke saath aise hi aage badhte raho. ✨',
        _ReplyLang.english =>
          'You are always welcome, $name! Keep up the focused momentum. ✨',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 0.95,
        topicId: 'thanks',
      );
    }

    if (wordCount <= 5 &&
        _matchesAny(lower, [
          RegExp(r'^(bye|goodbye|see you|alvida|ok bye|good night)\b'),
          RegExp(r'^(बाय|अलविदा|शुभ रात्रि)'),
        ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'अलविदा $name! अच्छा ब्रेक लें और जब भी ज़रूरत हो वापस आएँ। 👋',
        _ReplyLang.hinglish =>
          'Bye $name! Accha break lo aur jab zaroorat ho wapas aao. 👋',
        _ReplyLang.english =>
          'Goodbye $name! Take a refreshing break and come back anytime. 👋',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 0.95,
        topicId: 'bye',
      );
    }

    // 8. Help
    if (_matchesAny(lower, [
      RegExp(
        r'\b(help|commands|what can you do|kya kar sakte|features|menu)\b',
      ),
      RegExp(r'(मदद|क्या कर सकते|सहायता)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'आप मुझसे ऑफ़लाइन (बिना कोटा खर्च किए) यह सब पूछ सकते हैं:\n\n'
              '• **पर्सनल:** "मेरा नाम", "मेरी प्रोग्रेस", "मेरे नोट्स", "मेरे स्कोर"\n'
              '• **गणित:** `25 * 14`, `15% of 200`, `sqrt(144)`, `cbrt(27)`, `5!`, `quad 1 -5 6`, `SI 1000 5 2`, `avg 10, 20, 30`\n'
              '• **यूनिट:** `5 km to m`, `36 km/h to m/s`, `37 c to f`, `180 deg to rad`, `1 gb to mb`\n'
              '• **विषय:** Newton, Gravity, Ohm, Thermodynamics, pH, Periodic Table, Photosynthesis, DNA, Pythagoras, Calculus, Matrices, Sandhi, Tenses, Constitution, ISRO, Binary & Big-O\n'
              '• **फ़ॉलो-अप:** किसी भी जवाब के बाद `"example"` या `"in Hindi"` बोलें!',
        _ =>
          'Instant offline commands (zero daily quota used!):\n\n'
              '• **Personal:** "My name", "My progress", "Physics progress", "My notes", "My scores"\n'
              '• **Math:** `25 * 14`, `15% of 200`, `sqrt(144)`, `cbrt(27)`, `5!`, `quad 1 -5 6`, `SI 1000 5 2`, `avg 10, 20, 30`\n'
              '• **Units:** `5 km to m`, `36 km/h to m/s`, `37 c to f`, `180 deg to rad`, `1 gb to mb`\n'
              '• **60+ Topics:** Physics, Chemistry, Math, Biology, Grammar, India, ISRO, CS & Study Skills\n'
              '• **Follow-ups:** After any local answer, ask `"example"` or `"explain in Hindi"`!',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 1.0,
        topicId: 'help',
      );
    }

    // 9. Personal profile
    if (_matchesAny(lower, [
      RegExp(
        r'\b(my name|mera naam|who am i|my profile|my class|my board|my goal|my phone)\b',
      ),
      RegExp(r'(मेरा नाम|मेरी प्रोफाइल|मेरी क्लास|मेरा फोन)'),
    ])) {
      final grade = ctx.profile.grade ?? 'Not set';
      final board = (ctx.profile.board?.isNotEmpty ?? false)
          ? ctx.profile.board!
          : 'Not set';
      final phoneStatus = ctx.profile.hasValidPhone
          ? 'Saved (Private)'
          : 'Not added yet (Required for Chat)';
      final goal = (ctx.profile.goal?.trim().isNotEmpty ?? false)
          ? ctx.profile.goal!.trim()
          : 'Not set yet';
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'आपकी प्रोफ़ाइल जानकारी:\n'
              '• **नाम:** ${ctx.profile.fullName}\n'
              '• **क्लास:** $grade\n'
              '• **बोर्ड:** $board\n'
              '• **फोन नंबर:** $phoneStatus\n'
              '• **लक्ष्य:** $goal',
        _ =>
          'Your Profile Details:\n'
              '• **Name:** ${ctx.profile.fullName}\n'
              '• **Class / Track:** $grade\n'
              '• **Board:** $board\n'
              '• **Phone:** $phoneStatus\n'
              '• **Goal:** $goal',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 1.0,
        topicId: 'profile',
      );
    }

    // 10. Per-subject progress
    for (final s in AppSubjects.all) {
      if (lower.contains(s.id) &&
          _matchesAny(lower, [
            RegExp(
              r'\b(progress|chapter|chapters|status|kitna|done|completed)\b',
            ),
            RegExp(r'(प्रोग्रेस|चैप्टर|कितना)'),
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
              '• **Focus:** $topic\n'
              '• **Key areas:** ${s.focusAreas.take(2).join(', ')}',
          handledLocally: true,
          confidence: 1.0,
          topicId: 'progress_${s.id}',
        );
      }
    }

    // 11. Overall progress
    if (_matchesAny(lower, [
      RegExp(
        r'\b(my progress|overall progress|syllabus|chapters|progress|kitna hua|meri progress)\b',
      ),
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
        reply: lang == _ReplyLang.hindi
            ? 'आपका कुल सिलेबस **$pct%** पूरा है (${ctx.completedChapters}/${ctx.totalChapters} चैप्टर):\n\n$lines'
            : 'Your overall syllabus is **$pct%** complete (${ctx.completedChapters}/${ctx.totalChapters} chapters):\n\n$lines',
        handledLocally: true,
        confidence: 1.0,
        topicId: 'progress_all',
      );
    }

    // 12. Personal notes
    if (_matchesAny(lower, [
      RegExp(r'\b(my notes|show notes|notes|note count|mere notes)\b'),
      RegExp(r'(मेरे नोट्स|नोट्स दिखाओ|नोट्स)'),
    ])) {
      if (ctx.notes.isEmpty) {
        return OfflineAiResult(
          reply: lang == _ReplyLang.hindi
              ? 'अभी कोई नोट सेव नहीं है। Home या Study टैब से **Notes** खोलकर पहला नोट जोड़ें!'
              : 'You have no saved notes yet. Open **Notes** from Home or Study to save your first summary!',
          handledLocally: true,
          confidence: 1.0,
          topicId: 'notes',
        );
      }
      final recent = ctx.notes
          .take(5)
          .map((n) => '• **${n.title}** (${AppSubjects.byId(n.subjectId).name})')
          .join('\n');
      return OfflineAiResult(
        reply: lang == _ReplyLang.hindi
            ? 'आपके पास कुल **${ctx.notes.length}** सेव्ड नोट्स हैं:\n\n$recent'
            : 'You have **${ctx.notes.length}** saved notes. Recent ones:\n\n$recent',
        handledLocally: true,
        confidence: 1.0,
        topicId: 'notes',
      );
    }

    // 13. Test scores
    if (_matchesAny(lower, [
      RegExp(
        r'\b(my score|my scores|test result|results|attempts|marks|avg score|score)\b',
      ),
      RegExp(r'(रिजल्ट|स्कोर|मेरे नंबर|टेस्ट परिणाम)'),
    ])) {
      if (ctx.attempts.isEmpty) {
        return OfflineAiResult(
          reply: lang == _ReplyLang.hindi
              ? 'अभी कोई टेस्ट स्कोर दर्ज नहीं है। **Online Tests** पूरा करते ही परिणाम यहाँ दिखेंगे!'
              : 'No test attempts recorded yet. Complete a test from **Online Tests** and your results will appear here!',
          handledLocally: true,
          confidence: 1.0,
          topicId: 'scores',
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
        confidence: 1.0,
        topicId: 'scores',
      );
    }

    // 14. Date & Time
    if (wordCount <= 7 &&
        _matchesAny(lower, [
          RegExp(
            r'\b(date|today|day|time|clock|tareekh|samay|aaj|month|year)\b',
          ),
          RegExp(r'(तारीख|समय|आज कौन सा दिन|कितने बजे|दिन)'),
        ])) {
      final now = DateTime.now();
      final dateStr = DateFormat('EEEE, d MMMM yyyy').format(now);
      final timeStr = DateFormat('h:mm a').format(now);
      return OfflineAiResult(
        reply: lang == _ReplyLang.hindi
            ? 'आज की तारीख **$dateStr** है और अभी समय **$timeStr** है।'
            : 'Today is **$dateStr**, and the current time is **$timeStr**.',
        handledLocally: true,
        confidence: 0.98,
        topicId: 'datetime',
      );
    }

    // 15. Subject list
    if (_matchesAny(lower, [
      RegExp(r'\b(subjects|subject list|vishay|courses)\b'),
      RegExp(r'(विषय|सब्जेक्ट)'),
    ])) {
      final list = AppSubjects.all
          .map((s) => '• **${s.name}** — ${s.tagline}')
          .join('\n');
      return OfflineAiResult(
        reply: lang == _ReplyLang.hindi
            ? 'AARTAV में ये 6 विषय उपलब्ध हैं:\n\n$list'
            : 'AARTAV includes these 6 core subjects:\n\n$list',
        handledLocally: true,
        confidence: 1.0,
        topicId: 'subjects',
      );
    }

    // 16. Study plan / Motivation / Joke
    if (_matchesAny(lower, [
      RegExp(
        r'\b(study plan|timetable|schedule|pomodoro|revision|focus tip|study tip|exam tip)\b',
      ),
      RegExp(r'(स्टडी प्लान|टाइम टेबल|रिवीजन|परीक्षा टिप|पढ़ाई कैसे)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          '**${ctx.selectedSubjectName}** के लिए स्मार्ट **90-मिनट फ़ोकस प्लान**:\n\n'
              '1. **25 मिनट** — एक मुख्य टॉपिक पढ़ें और 5 बुलेट नोट्स लिखें\n'
              '2. **5 मिनट** — पानी पिएँ व आँखों को आराम दें (बिना फोन)\n'
              '3. **25 मिनट** — 5–8 अभ्यास प्रश्न खुद हल करें\n'
              '4. **5 मिनट** — हल्का स्ट्रेच ब्रेक\n'
              '5. **25 मिनट** — गलतियों की समीक्षा करें व चैप्टर प्रोग्रेस अपडेट करें',
        _ =>
          'Smart **90-minute focus plan** for **${ctx.selectedSubjectName}**:\n\n'
              '1. **25 min** — Study one core concept & write 5 crisp bullet notes\n'
              '2. **5 min** — Water & eyes break (no phone)\n'
              '3. **25 min** — Solve 5–8 practice questions actively\n'
              '4. **5 min** — Quick stretch\n'
              '5. **25 min** — Review mistakes & update your chapter progress',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 0.96,
        topicId: 'study_plan',
      );
    }

    if (_matchesAny(lower, [
      RegExp(
        r'\b(motivate|motivation|tired|bored|stress|himmat|inspire|quote)\b',
      ),
      RegExp(r'(मोटिवेशन|थक गया|थक गई|मन नहीं|हौसला|प्रेरणा)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          '$name, रोज़ की सिर्फ **1% लगातार मेहनत** कुछ महीनों में बहुत बड़ा बदलाव लाती है। अभी बस **10 मिनट** का लक्ष्य रखें — शुरुआत ही सबसे बड़ी जीत है! 🌱',
        _ =>
          '$name, steady 1% daily progress compounds into extraordinary results. Just start with **10 focused minutes** right now — momentum takes care of the rest! 🌱',
      };
      return OfflineAiResult(
        reply: reply,
        handledLocally: true,
        confidence: 0.94,
        topicId: 'motivation',
      );
    }

    if (_matchesAny(lower, [
      RegExp(r'\b(joke|funny|chutkula|laugh|riddle)\b'),
      RegExp(r'(जोक|चुटकुला|मज़ाक|हंसाओ|पहेली)'),
    ])) {
      final jokes = lang == _ReplyLang.hindi || lang == _ReplyLang.hinglish
          ? const [
              'टीचर: "बताओ Physics में Power क्या है?"\nछात्र: "सर, जब exam से पहले रात भर Wi-Fi चालू रहे!" 😄',
              'मैथ की किताब हमेशा उदास क्यों रहती है? क्योंकि उसके पास बहुत सारी **problems** होती हैं! 😂',
            ]
          : const [
              'Why was the math book sad? Because it had too many **problems**! 😄',
              'Why can’t you trust an atom? Because they make up **everything**! ⚛️',
            ];
      final pick = jokes[DateTime.now().second % jokes.length];
      return OfflineAiResult(
        reply: pick,
        handledLocally: true,
        confidence: 0.92,
        topicId: 'joke',
      );
    }

    // 17. Detect queries that clearly demand generative/live reasoning (Gemini)
    final isComplexGenerative = _isComplexQuery(lower, wordCount);

    // 18. Indexed bilingual Knowledge Base retrieval with confidence score
    final hit = _searchIndexedKnowledgeBase(lower, lang);
    if (hit != null && (!isComplexGenerative || hit.$2 >= 0.92)) {
      final entry = hit.$1;
      final conf = hit.$2;
      final ex = entry.exampleForLang(lang);
      final body = ex != null && ex.isNotEmpty
          ? '${entry.forLang(lang)}\n\n**Example:** $ex'
          : entry.forLang(lang);

      // Moderate confidence (<0.80) when complex generative intent is detected
      // marks handledLocally=false so Gemini enhances the answer if available.
      final shouldHandleLocally = conf >= 0.72 || !isComplexGenerative;
      return OfflineAiResult(
        reply: body,
        handledLocally: shouldHandleLocally,
        confidence: conf,
        topicId: entry.id,
        suggestedFollowUps: entry.followUps,
      );
    }

    // Not matched with sufficient confidence -> route cleanly to Gemini API!
    final fallback = switch (lang) {
      _ReplyLang.hindi =>
        'मैंने ऑफ़लाइन नॉलेज इंडेक्स में देखा, लेकिन "$raw" का सटीक और विस्तृत जवाब देने के लिए ऑनलाइन **Gemini AI** बेहतर रहेगा।\n\n'
            '• ऊपर **Settings आइकन** से अपनी **Gemini API key** जोड़ें ताकि हर कठिन व ताज़ा सवाल का लाइव जवाब मिल सके।\n'
            '• या मुझसे गणित, यूनिट कन्वर्ज़न, साइंस/ग्रामर/GK के 60+ नियम, प्रोग्रेस या नोट्स पूछें।',
      _ =>
        'My local engine is not fully confident on "$raw", so it is best routed to **Gemini AI** for a deep, accurate explanation.\n\n'
            '• Tap the **Settings icon** above to connect your own **Gemini API key** (BYOK — unlimited!) or use the daily shared quota.\n'
            '• Meanwhile, ask me any common Science, Math, Grammar, CS, GK topic, calculation, unit conversion, or your progress & notes!',
    };
    return OfflineAiResult(
      reply: fallback,
      handledLocally: false,
      confidence: hit?.$2 ?? 0.15,
    );
  }

  /// Resolves short contextual follow-ups using the last assistant reply.
  OfflineAiResult? _tryHandleFollowUp(
    String lower,
    _ReplyLang lang,
    AssistantStudentContext ctx,
  ) {
    if (ctx.recentHistory.isEmpty) return null;
    final wantsExample = _matchesAny(lower, [
      RegExp(r'^(example|give an example|give example|with example|udaharan|ex)\??$'),
      RegExp(r'(उदाहरण दो|उदाहरण बताओ)'),
    ]);
    final wantsHindi = _matchesAny(lower, [
      RegExp(r'^(in hindi|explain in hindi|hindi mein|hindi me|hindi)\??$'),
      RegExp(r'(हिंदी में|हिंदी में बताओ)'),
    ]);
    if (!wantsExample && !wantsHindi) return null;

    _ensureIndex();
    final lastAssistant = ctx.recentHistory.reversed
        .firstWhere(
          (m) => !m.isUser,
          orElse: () => AiChatMessage(
            id: '',
            role: 'assistant',
            content: '',
            createdAt: DateTime.now(),
          ),
        )
        .content
        .toLowerCase();
    if (lastAssistant.isEmpty) return null;

    // Match the topic referenced in the previous assistant response
    for (final entry in _knowledgeBase) {
      final matchesPrev = entry.en.toLowerCase().contains(
                entry.keywords.first.toLowerCase(),
              ) &&
          entry.keywords.any((kw) => _wordContains(lastAssistant, kw));
      if (matchesPrev) {
        if (wantsHindi) {
          final ex = entry.exampleHi != null ? '\n\n**उदाहरण:** ${entry.exampleHi}' : '';
          return OfflineAiResult(
            reply: '${entry.hi}$ex',
            handledLocally: true,
            confidence: 0.90,
            topicId: entry.id,
          );
        }
        final ex = entry.exampleForLang(lang);
        if (ex != null && ex.isNotEmpty) {
          return OfflineAiResult(
            reply: '**Example:** $ex',
            handledLocally: true,
            confidence: 0.90,
            topicId: entry.id,
          );
        }
      }
    }
    return null;
  }

  bool _isComplexQuery(String lower, int wordCount) {
    if (wordCount >= 18) return true;
    return _matchesAny(lower, [
      RegExp(
        r'\b(essay|paragraph|write code|python code|java code|c\+\+ code|dart code|javascript|derive|derivation|proof|prove that|compare and contrast|difference between .+ and .+|step by step|in detail|detailed|summarize|translate|2025|2026|latest news|current affairs|why does|how to build)\b',
      ),
      RegExp(r'(निबंध|कोड लिखो|विस्तार से|सिद्ध करो|तुलना करो|अंतर बताओ)'),
    ]);
  }

  _ReplyLang _detectLanguage(String raw, String lower) {
    if (RegExp(r'[\u0900-\u097F]').hasMatch(raw)) {
      return _ReplyLang.hindi;
    }
    const hinglishHints = {
      'kya',
      'kaise',
      'kaisi',
      'kaun',
      'mera',
      'meri',
      'mere',
      'hai',
      'hain',
      'hoon',
      'nahi',
      'batao',
      'samjhao',
      'kitna',
      'kitne',
      'hoga',
      'tareekh',
      'samay',
      'aaj',
      'shukriya',
      'chahiye',
      'udaharan',
      'mein',
    };
    final words = lower.split(RegExp(r'[^a-z]+'));
    if (words.any(hinglishHints.contains)) {
      return _ReplyLang.hinglish;
    }
    return _ReplyLang.english;
  }

  bool _matchesAny(String input, List<RegExp> patterns) =>
      patterns.any((p) => p.hasMatch(input));

  bool _wordContains(String text, String kw) {
    final isAscii = RegExp(r'^[\x00-\x7F]+$').hasMatch(kw);
    if (!isAscii) return text.contains(kw);
    return RegExp(
      r'(?<![a-z0-9])' + RegExp.escape(kw) + r'(?![a-z0-9])',
    ).hasMatch(text);
  }

  String _timeGreeting(_ReplyLang lang) {
    final hour = DateTime.now().hour;
    if (lang == _ReplyLang.hindi) {
      if (hour < 12) return 'सुप्रभात';
      if (hour < 17) return 'नमस्कार';
      return 'शुभ संध्या';
    }
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  /// Indexed O(k) retrieval with exact-phrase boost + synonym expansion +
  /// normalized confidence score (`0.0 – 1.0`).
  (_KnowledgeEntry, double)? _searchIndexedKnowledgeBase(
    String lower,
    _ReplyLang lang,
  ) {
    final index = _ensureIndex();
    final expandedTokens = _expandSynonyms(_tokenize(lower));
    final candidateScores = <int, double>{};

    // Fast inverted index lookup
    for (final tok in expandedTokens) {
      final hits = index[tok];
      if (hits == null) continue;
      for (final idx in hits) {
        candidateScores[idx] = (candidateScores[idx] ?? 0) + 1.0;
      }
    }

    // Score only indexed candidates + exact multi-word phrase verification
    var bestIdx = -1;
    var bestScore = 0.0;

    for (final entryIdx in candidateScores.keys) {
      final entry = _knowledgeBase[entryIdx];
      var score = 0.0;
      for (final kw in entry.keywords) {
        if (_wordContains(lower, kw)) {
          score += kw.contains(' ') ? 4.2 : 2.6;
        }
      }
      // Bonus for token overlap (handles paraphrased questions)
      score += candidateScores[entryIdx]! * 0.65;
      if (score > bestScore) {
        bestScore = score;
        bestIdx = entryIdx;
      }
    }

    // Fallback scan strictly for Devanagari / punctuation phrases missed by tokenization
    if (bestIdx == -1) {
      for (var i = 0; i < _knowledgeBase.length; i++) {
        final entry = _knowledgeBase[i];
        var score = 0.0;
        for (final kw in entry.keywords) {
          if (_wordContains(lower, kw)) {
            score += kw.contains(' ') ? 4.0 : 2.5;
          }
        }
        if (score > bestScore) {
          bestScore = score;
          bestIdx = i;
        }
      }
    }

    if (bestIdx == -1 || bestScore < 2.5) return null;

    // Normalize score into clean [0.0, 0.96] confidence range
    final confidence = (bestScore / 5.0).clamp(0.45, 0.96);
    return (_knowledgeBase[bestIdx], confidence);
  }

  static List<String> _tokenize(String text) {
    return text
        .split(RegExp(r'[^\p{L}\p{N}\u0900-\u097F]+', unicode: true))
        .where((t) => t.length >= 2 && !_stopWords.contains(t))
        .toList();
  }

  static Set<String> _expandSynonyms(List<String> tokens) {
    final out = <String>{...tokens};
    for (final t in tokens) {
      final syn = _synonyms[t];
      if (syn != null) out.addAll(syn);
    }
    return out;
  }

  /// Smart unit converter (length, mass, temp, time, storage, speed, angle).
  String? _tryUnitConvert(String lower, _ReplyLang lang) {
    final m = RegExp(
      r'^(-?\d+(?:\.\d+)?)\s*(km/h|kmph|m/s|mps|deg|rad|km|m|cm|mm|kg|g|mg|c|f|min|hr|h|sec|s|gb|mb|kb)\s*(?:to|in|=|->)\s*(km/h|kmph|m/s|mps|deg|rad|km|m|cm|mm|kg|g|mg|c|f|min|hr|h|sec|s|gb|mb|kb)$',
    ).firstMatch(lower.trim());
    if (m == null) return null;

    final val = double.tryParse(m.group(1)!);
    final from = m.group(2)!;
    final to = m.group(3)!;
    if (val == null) return null;

    double? res;
    if (from == 'km' && to == 'm') res = val * 1000;
    if (from == 'm' && to == 'km') res = val / 1000;
    if (from == 'm' && to == 'cm') res = val * 100;
    if (from == 'cm' && to == 'm') res = val / 100;
    if (from == 'cm' && to == 'mm') res = val * 10;
    if (from == 'mm' && to == 'cm') res = val / 10;
    if (from == 'kg' && to == 'g') res = val * 1000;
    if (from == 'g' && to == 'kg') res = val / 1000;
    if (from == 'g' && to == 'mg') res = val * 1000;
    if (from == 'mg' && to == 'g') res = val / 1000;
    if (from == 'c' && to == 'f') res = (val * 9 / 5) + 32;
    if (from == 'f' && to == 'c') res = (val - 32) * 5 / 9;
    if ((from == 'hr' || from == 'h') && to == 'min') res = val * 60;
    if (from == 'min' && (to == 'hr' || to == 'h')) res = val / 60;
    if (from == 'min' && (to == 'sec' || to == 's')) res = val * 60;
    if ((from == 'sec' || from == 's') && to == 'min') res = val / 60;
    if (from == 'gb' && to == 'mb') res = val * 1024;
    if (from == 'mb' && to == 'gb') res = val / 1024;
    if (from == 'mb' && to == 'kb') res = val * 1024;
    if (from == 'kb' && to == 'mb') res = val / 1024;
    if ((from == 'km/h' || from == 'kmph') && (to == 'm/s' || to == 'mps')) {
      res = val * 5 / 18;
    }
    if ((from == 'm/s' || from == 'mps') && (to == 'km/h' || to == 'kmph')) {
      res = val * 18 / 5;
    }
    if (from == 'deg' && to == 'rad') res = val * math.pi / 180;
    if (from == 'rad' && to == 'deg') res = val * 180 / math.pi;

    if (res == null) return null;
    final fmt = _fmtNum(res);
    return lang == _ReplyLang.hindi
        ? '**${_fmtNum(val)} $from** = **$fmt $to**'
        : '`${_fmtNum(val)} $from` = **$fmt $to**';
  }

  /// Evaluates arithmetic, powers, sqrt, cbrt, factorial, %, avg, SI & quadratic roots.
  String? _tryEvaluateMath(String lower, _ReplyLang lang) {
    final trimmed = lower.trim();

    // Factorial: "5!" or "factorial 6"
    final fact = RegExp(r'^(?:(\d{1,2})\s*!|factorial\s*\(?\s*(\d{1,2})\s*\)?)$')
        .firstMatch(trimmed);
    if (fact != null) {
      final n = int.parse(fact.group(1) ?? fact.group(2)!);
      if (n <= 20) {
        var r = 1;
        for (var i = 2; i <= n; i++) {
          r *= i;
        }
        return '`$n!` = **$r**';
      }
    }

    // Quadratic solver: "quad 1 -5 6"
    final quad = RegExp(
      r'^quad\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)$',
    ).firstMatch(trimmed);
    if (quad != null) {
      final a = double.parse(quad.group(1)!);
      final b = double.parse(quad.group(2)!);
      final c = double.parse(quad.group(3)!);
      if (a == 0) return null;
      final d = b * b - 4 * a * c;
      if (d > 0) {
        final r1 = (-b + math.sqrt(d)) / (2 * a);
        final r2 = (-b - math.sqrt(d)) / (2 * a);
        return '**Quadratic roots** (`D = ${_fmtNum(d)}`):\n• `x₁` = **${_fmtNum(r1)}**\n• `x₂` = **${_fmtNum(r2)}**';
      } else if (d == 0) {
        final r = -b / (2 * a);
        return '**Equal roots** (`D = 0`): `x` = **${_fmtNum(r)}**';
      } else {
        final real = -b / (2 * a);
        final imag = math.sqrt(-d) / (2 * a);
        return '**Complex roots** (`D = ${_fmtNum(d)}`):\n`x = ${_fmtNum(real)} ± ${_fmtNum(imag)}i`';
      }
    }

    // Simple Interest: "si 1000 5 2" (P R T)
    final si = RegExp(
      r'^si\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)$',
    ).firstMatch(trimmed);
    if (si != null) {
      final p = double.parse(si.group(1)!);
      final r = double.parse(si.group(2)!);
      final t = double.parse(si.group(3)!);
      final interest = (p * r * t) / 100;
      return '**Simple Interest:** `(${_fmtNum(p)} × ${_fmtNum(r)} × ${_fmtNum(t)}) / 100` = **${_fmtNum(interest)}**\n• **Total Amount:** **${_fmtNum(p + interest)}**';
    }

    // Percent of: "15% of 200"
    final pct = RegExp(
      r'^(\d+(?:\.\d+)?)\s*%\s*(?:of|ka)\s*(\d+(?:\.\d+)?)$',
    ).firstMatch(trimmed);
    if (pct != null) {
      final p = double.parse(pct.group(1)!);
      final base = double.parse(pct.group(2)!);
      return '`${_fmtNum(p)}% of ${_fmtNum(base)}` = **${_fmtNum((p / 100) * base)}**';
    }

    // Square root / Cube root
    final sq = RegExp(
      r'^(?:sqrt|root|square\s*root\s*of)\s*\(?\s*(\d+(?:\.\d+)?)\s*\)?$',
    ).firstMatch(trimmed);
    if (sq != null) {
      final n = double.parse(sq.group(1)!);
      return '`√${_fmtNum(n)}` = **${_fmtNum(math.sqrt(n))}**';
    }
    final cb = RegExp(
      r'^(?:cbrt|cube\s*root\s*of)\s*\(?\s*(\d+(?:\.\d+)?)\s*\)?$',
    ).firstMatch(trimmed);
    if (cb != null) {
      final n = double.parse(cb.group(1)!);
      return '`∛${_fmtNum(n)}` = **${_fmtNum(math.pow(n, 1 / 3).toDouble())}**';
    }

    // Average
    final avg = RegExp(r'^(?:avg|average|mean)\s+([\d.,\s]+)$')
        .firstMatch(trimmed);
    if (avg != null) {
      final nums = avg
          .group(1)!
          .split(RegExp(r'[,\s]+'))
          .where((e) => e.isNotEmpty)
          .map(double.tryParse)
          .whereType<double>()
          .toList();
      if (nums.length >= 2) {
        final mean = nums.reduce((a, b) => a + b) / nums.length;
        return lang == _ReplyLang.hindi
            ? '**औसत (Average):** ${_fmtNum(mean)} (${nums.length} संख्याएँ)'
            : '**Average** of ${nums.length} numbers = **${_fmtNum(mean)}**';
      }
    }

    var expr = lower
        .replaceAll(RegExp(r'^(calculate|calc|solve|what is|kitna hoga)\s*'), '')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('=', '')
        .replaceAll('?', '')
        .trim();

    if (expr.isEmpty ||
        !RegExp(r'^[\d\s+\-*/().%^]+$').hasMatch(expr) ||
        !RegExp(r'[+\-*/%^]').hasMatch(expr)) {
      return null;
    }

    try {
      final parser = _MathParser(expr.replaceAll(' ', ''));
      final value = parser.parseExpression();
      if (!parser.isAtEnd || value.isNaN || value.isInfinite) return null;
      return '`$expr` = **${_fmtNum(value)}**';
    } catch (_) {
      return null;
    }
  }

  String _fmtNum(double v) => v == v.roundToDouble()
      ? v.toInt().toString()
      : v.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');

  static const Set<String> _stopWords = {
    'the', 'is', 'are', 'was', 'were', 'what', 'how', 'why', 'when', 'where',
    'who', 'which', 'of', 'in', 'on', 'at', 'to', 'for', 'and', 'or', 'an',
    'a', 'tell', 'me', 'explain', 'define', 'about', 'can', 'you', 'please',
    'give', 'kya', 'hai', 'hain', 'ka', 'ki', 'ke', 'ko', 'se', 'par', 'aur',
    'batao', 'samjhao', 'क्या', 'है', 'हैं', 'का', 'की', 'के', 'को', 'से',
    'बताओ', 'समझाओ', 'और', 'में',
  };

  static const Map<String, List<String>> _synonyms = {
    'chal': ['speed', 'velocity'],
    'raftaar': ['speed'],
    'bal': ['force', 'newton'],
    'koshika': ['cell'],
    'aml': ['acid', 'ph'],
    'kshar': ['base', 'ph'],
    'avkalan': ['derivative', 'calculus'],
    'samakalan': ['integration', 'calculus'],
    'gati': ['motion', 'newton'],
    'gurutva': ['gravity'],
    'bijli': ['ohm', 'voltage', 'current'],
    'vidyut': ['ohm', 'current'],
    'parmanu': ['atom'],
    'prakash': ['light', 'reflection', 'photosynthesis'],
    'dhwani': ['sound'],
    'bharat': ['india', 'capital'],
    'vigyan': ['science'],
    'kendra': ['nucleus', 'cell'],
    'hriday': ['heart'],
    'rakt': ['blood'],
    'grah': ['planet', 'solar'],
    'samvidhan': ['constitution'],
  };

  static const List<_KnowledgeEntry> _knowledgeBase = [
    // PHYSICS
    _KnowledgeEntry(
      id: 'newton',
      keywords: ['newton', 'laws of motion', 'न्यूटन', 'गति के नियम', 'inertia', 'जड़त्व'],
      en: '**Newton’s Three Laws of Motion:**\n1. **Inertia:** An object stays at rest or uniform motion unless a net external force acts on it.\n2. **F = ma:** Net force equals mass × acceleration.\n3. **Action–Reaction:** Every action has an equal and opposite reaction.',
      hi: '**न्यूटन के गति के तीन नियम:**\n1. **जड़त्व का नियम:** कोई वस्तु अपनी विराम या समान गति की अवस्था तब तक बनाए रखती है जब तक बाहरी बल न लगे।\n2. **F = ma:** बल = द्रव्यमान × त्वरण।\n3. **क्रिया–प्रतिक्रिया:** प्रत्येक क्रिया की बराबर और विपरीत प्रतिक्रिया होती है।',
      exampleEn: 'If a `2 kg` ball accelerates at `3 m/s²`, force `F = 2 × 3 = 6 N`.',
      exampleHi: 'यदि `2 kg` की गेंद में `3 m/s²` त्वरण हो, तो बल `F = 2 × 3 = 6 N` होगा।',
      followUps: ['Gravity', 'Example', 'In Hindi'],
    ),
    _KnowledgeEntry(
      id: 'gravity',
      keywords: ['gravity', 'gravitation', 'गुरुत्वाकर्षण', 'free fall', 'universal law'],
      en: '**Universal Law of Gravitation:** `F = G m₁m₂ / r²` (`G = 6.674 × 10⁻¹¹ N·m²/kg²`).\nOn Earth’s surface, **g ≈ 9.8 m/s²**.',
      hi: '**गुरुत्वाकर्षण का सार्वत्रिक नियम:** `F = G m₁m₂ / r²`।\nपृथ्वी की सतह पर गुरुत्वीय त्वरण **g ≈ 9.8 m/s²** होता है।',
      exampleEn: 'Weight of a `10 kg` mass on Earth: `W = mg = 10 × 9.8 = 98 N`.',
      exampleHi: 'पृथ्वी पर `10 kg` वस्तु का भार `W = 10 × 9.8 = 98 N` होता है।',
    ),
    _KnowledgeEntry(
      id: 'ohm',
      keywords: ['ohm', 'ओम का नियम', 'voltage', 'resistance', 'current', 'v=ir'],
      en: '**Ohm’s Law:** At constant temperature, `V = I × R` (`V` = Voltage in Volts, `I` = Current in Amps, `R` = Resistance in Ohms Ω).',
      hi: '**ओम का नियम:** स्थिर तापमान पर किसी चालक में धारा (I) विभवांतर (V) के समानुपाती होती है: **V = I × R**।',
      exampleEn: 'With `V = 12 V` and `R = 4 Ω`, current `I = 12 / 4 = 3 A`.',
      exampleHi: '`V = 12 V` और `R = 4 Ω` पर धारा `I = 12 / 4 = 3 A`।',
    ),
    _KnowledgeEntry(
      id: 'speed_of_light',
      keywords: ['speed of light', 'प्रकाश की चाल', 'light speed'],
      en: 'Speed of light in vacuum: **c ≈ 3 × 10⁸ m/s** (~300,000 km/s). Sunlight takes **8 min 20 sec** to reach Earth.',
      hi: 'निर्वात में प्रकाश की चाल **3 × 10⁸ m/s** (~3 लाख km/s) होती है। सूर्य का प्रकाश पृथ्वी तक पहुँचने में **8 मिनट 20 सेकंड** लेता है।',
    ),
    _KnowledgeEntry(
      id: 'kinematics',
      keywords: ['speed', 'velocity', 'acceleration', 'kinematics', 'वेग', 'चाल', 'त्वरण', 'suvat'],
      en: '**Motion Formulas:**\n• `v = u + at`\n• `s = ut + ½at²`\n• `v² = u² + 2as`\n• Speed = Distance / Time | Velocity = Displacement / Time',
      hi: '**गति के समीकरण:**\n• `v = u + at`\n• `s = ut + ½at²`\n• `v² = u² + 2as`\n• चाल = दूरी / समय | वेग = विस्थापन / समय',
    ),
    _KnowledgeEntry(
      id: 'work_energy',
      keywords: ['kinetic energy', 'potential energy', 'work energy', 'power', 'ऊर्जा', 'कार्य', 'शक्ति'],
      en: '• **Work:** `W = F·d·cos θ` (Joule)\n• **Kinetic Energy:** `KE = ½mv²`\n• **Potential Energy:** `PE = mgh`\n• **Power:** `P = W / t` (Watt)',
      hi: '• **कार्य (Work):** `W = F·d·cos θ` (जूल)\n• **गतिज ऊर्जा:** `KE = ½mv²`\n• **स्थितिज ऊर्जा:** `PE = mgh`\n• **शक्ति:** `P = W / t` (वाट)',
    ),
    _KnowledgeEntry(
      id: 'optics',
      keywords: ['reflection', 'refraction', 'lens formula', 'mirror formula', 'snell', 'परावर्तन', 'अपवर्तन', 'दर्पण', 'लेंस'],
      en: '• **Mirror Formula:** `1/f = 1/v + 1/u`\n• **Lens Formula:** `1/f = 1/v - 1/u`\n• **Magnification:** `m = hᵢ/hₒ`\n• **Snell’s Law:** `n₁ sin i = n₂ sin r`',
      hi: '• **दर्पण सूत्र:** `1/f = 1/v + 1/u`\n• **लेंस सूत्र:** `1/f = 1/v - 1/u`\n• **स्नेल का नियम:** `n₁ sin i = n₂ sin r`',
    ),
    _KnowledgeEntry(
      id: 'thermodynamics',
      keywords: ['thermodynamics', 'entropy', 'enthalpy', 'ऊष्मागतिकी', 'first law'],
      en: '**Laws of Thermodynamics:**\n• **Zeroth:** Thermal equilibrium transitivity.\n• **First:** `ΔU = Q - W` (energy conservation).\n• **Second:** Entropy of an isolated system always tends to increase.',
      hi: '**ऊष्मागतिकी के नियम:**\n• **प्रथम नियम:** ऊर्जा न बनाई जा सकती है न नष्ट की जा सकती है (`ΔU = Q - W`)।\n• **द्वितीय नियम:** किसी विलग तंत्र की एन्ट्रॉपी बढ़ती है।',
    ),
    _KnowledgeEntry(
      id: 'sound',
      keywords: ['sound', 'frequency', 'wavelength', 'ध्वनि', 'आवृत्ति', 'तरंगदैर्ध्य'],
      en: '**Waves & Sound:** `v = f × λ`. Human hearing range: **20 Hz – 20,000 Hz**. Sound needs a medium and travels fastest in solids.',
      hi: '**ध्वनि और तरंग:** `v = f × λ`। मनुष्य **20 Hz – 20,000 Hz** सुन सकता है। ध्वनि ठोस में सबसे तेज़ चलती है।',
    ),
    _KnowledgeEntry(
      id: 'magnetism',
      keywords: ['magnetism', 'electromagnet', 'faraday', 'lenz', 'चुंबकत्व', 'फैराडे'],
      en: '**Electromagnetism:** Moving charges create magnetic fields. **Faraday’s Law:** Induced EMF equals negative rate of change of magnetic flux (`ε = -dΦ/dt`).',
      hi: '**विद्युत-चुंबकत्व:** गतिशील आवेश चुंबकीय क्षेत्र उत्पन्न करते हैं। **फैराडे का नियम:** प्रेरित EMF चुंबकीय फ्लक्स परिवर्तन की दर के बराबर होता है (`ε = -dΦ/dt`)।',
    ),

    // CHEMISTRY
    _KnowledgeEntry(
      id: 'atom',
      keywords: ['atom', 'electron', 'proton', 'neutron', 'परमाणु', 'इलेक्ट्रॉन', 'प्रोटॉन', 'न्यूट्रॉन'],
      en: '**Structure of Atom:**\n• **Proton (+1)** & **Neutron (0)** in nucleus\n• **Electron (−1)** orbits in shells\n• Atomic Number `Z` = protons | Mass Number `A` = protons + neutrons',
      hi: '**परमाणु की संरचना:**\n• नाभिक में **प्रोटॉन (+)** व **न्यूट्रॉन (0)**\n• कक्षाओं में **इलेक्ट्रॉन (−)**\n• परमाणु क्रमांक `Z` = प्रोटॉन की संख्या',
    ),
    _KnowledgeEntry(
      id: 'ph',
      keywords: ['ph', 'acid', 'base', 'salt', 'अम्ल', 'क्षार', 'लवण'],
      en: '**pH Scale (0–14):**\n• **pH < 7:** Acidic (lemon, vinegar)\n• **pH = 7:** Neutral (pure water)\n• **pH > 7:** Basic/Alkaline (soap, baking soda)',
      hi: '**pH स्केल (0–14):**\n• **pH < 7:** अम्लीय (नींबू, सिरका)\n• **pH = 7:** उदासीन (शुद्ध पानी)\n• **pH > 7:** क्षारीय (साबुन, बेकिंग सोडा)',
    ),
    _KnowledgeEntry(
      id: 'water_formula',
      keywords: ['water formula', 'h2o', 'पानी का सूत्र', 'जल का सूत्र'],
      en: 'Chemical formula of water: **H₂O** (2 Hydrogen + 1 Oxygen, bent 104.5° bond angle).',
      hi: 'जल (पानी) का रासायनिक सूत्र **H₂O** है (2 हाइड्रोजन + 1 ऑक्सीजन परमाणु)।',
    ),
    _KnowledgeEntry(
      id: 'periodic_table',
      keywords: ['periodic table', 'आवर्त सारणी', 'elements', 'mendeleev', 'moseley'],
      en: 'The **Modern Periodic Table** has **118 elements** arranged by **atomic number** into **7 periods** and **18 groups** (Henry Moseley).',
      hi: '**आधुनिक आवर्त सारणी** में **118 तत्व** परमाणु क्रमांक के क्रम में **7 आवर्त** व **18 वर्गों** में व्यवस्थित हैं।',
    ),
    _KnowledgeEntry(
      id: 'mole',
      keywords: ['mole', 'avogadro', 'molarity', 'मोल', 'अवोगाद्रो'],
      en: '**Mole Concept:** 1 mole = **6.022 × 10²³** particles (`Nₐ`).\n• `n = mass / molar mass`\n• **Molarity:** `M = moles / Liters of solution`',
      hi: '**मोल अवधारणा:** 1 मोल = **6.022 × 10²³** कण।\n• `n = द्रव्यमान / मोलर द्रव्यमान`',
    ),
    _KnowledgeEntry(
      id: 'redox',
      keywords: ['oxidation', 'reduction', 'redox', 'ऑक्सीकरण', 'अपचयन'],
      en: '**Redox (OIL RIG):**\n• **Oxidation:** Loss of electrons / gain of oxygen.\n• **Reduction:** Gain of electrons / loss of oxygen.',
      hi: '**रेडॉक्स अभिक्रिया:**\n• **ऑक्सीकरण:** इलेक्ट्रॉन का त्याग या ऑक्सीजन का जुड़ना।\n• **अपचयन:** इलेक्ट्रॉन ग्रहण या ऑक्सीजन निकलना।',
    ),
    _KnowledgeEntry(
      id: 'bonding',
      keywords: ['ionic bond', 'covalent bond', 'chemical bonding', 'आयनिक बंध', 'सहसंयोजक'],
      en: '• **Ionic Bond:** Transfer of electrons (e.g., `NaCl`).\n• **Covalent Bond:** Sharing of electrons (e.g., `H₂O`, `CH₄`).\n• **Metallic Bond:** Delocalized sea of electrons.',
      hi: '• **आयनिक बंध:** इलेक्ट्रॉन का स्थानांतरण (जैसे `NaCl`)।\n• **सहसंयोजक बंध:** इलेक्ट्रॉन की साझेदारी (जैसे `H₂O`)।',
    ),
    _KnowledgeEntry(
      id: 'organic',
      keywords: ['alkane', 'alkene', 'alkyne', 'hydrocarbon', 'हाइड्रोकार्बन', 'iupac'],
      en: '**Hydrocarbons:**\n• **Alkanes** (single bond): `CₙH₂ₙ₊₂`\n• **Alkenes** (double bond): `CₙH₂ₙ`\n• **Alkynes** (triple bond): `CₙH₂ₙ₋₂`',
      hi: '**हाइड्रोकार्बन सूत्र:**\n• **एल्केन:** `CₙH₂ₙ₊₂`\n• **एल्कीन:** `CₙH₂ₙ`\n• **एल्काइन:** `CₙH₂ₙ₋₂`',
    ),

    // MATHEMATICS
    _KnowledgeEntry(
      id: 'pythagoras',
      keywords: ['pythagoras', 'पाइथागोरस', 'right triangle', 'hypotenuse', 'कर्ण'],
      en: '**Pythagoras Theorem:** In a right triangle, **c² = a² + b²** (`Hypotenuse² = Base² + Perpendicular²`).',
      hi: '**पाइथागोरस प्रमेय:** समकोण त्रिभुज में **कर्ण² = आधार² + लंब²** (`c² = a² + b²`)।',
      exampleEn: 'Triples: `(3, 4, 5)` and `(5, 12, 13)`.',
      exampleHi: 'प्रसिद्ध त्रिक: `(3, 4, 5)` और `(5, 12, 13)`।',
    ),
    _KnowledgeEntry(
      id: 'quadratic',
      keywords: ['quadratic', 'द्विघात', 'discriminant'],
      en: '**Quadratic Formula** (`ax² + bx + c = 0`):\n`x = (-b ± √(b² - 4ac)) / 2a`\nTip: Type `quad 1 -5 6` to solve instantly offline!',
      hi: '**द्विघात सूत्र** (`ax² + bx + c = 0`):\n`x = (-b ± √(b² - 4ac)) / 2a`\nटिप: `quad 1 -5 6` लिखकर तुरंत हल पाएं!',
    ),
    _KnowledgeEntry(
      id: 'mensuration',
      keywords: ['area', 'circle', 'triangle', 'volume', 'sphere', 'cylinder', 'क्षेत्रफल', 'आयतन', 'वृत्त'],
      en: '**Mensuration Formulas:**\n• Circle: Area `πr²`, Circumference `2πr`\n• Triangle: `½ × b × h`\n• Cylinder Volume: `πr²h` | Sphere: `(4/3)πr³`',
      hi: '**क्षेत्रमिति सूत्र:**\n• वृत्त: क्षेत्रफल `πr²`, परिधि `2πr`\n• त्रिभुज: `½ × आधार × ऊँचाई`\n• बेलन आयतन: `πr²h` | गोला: `(4/3)πr³`',
    ),
    _KnowledgeEntry(
      id: 'trigonometry',
      keywords: ['trigonometry', 'sin', 'cos', 'tan', 'त्रिकोणमिति'],
      en: '**Trigonometry:**\n• `sin θ = P/H`, `cos θ = B/H`, `tan θ = P/B`\n• `sin²θ + cos²θ = 1` | `1 + tan²θ = sec²θ`',
      hi: '**त्रिकोणमिति:**\n• `sin θ = लंब/कर्ण`, `cos θ = आधार/कर्ण`, `tan θ = लंब/आधार`\n• `sin²θ + cos²θ = 1`',
    ),
    _KnowledgeEntry(
      id: 'interest',
      keywords: ['simple interest', 'compound interest', 'साधारण ब्याज', 'चक्रवृद्धि ब्याज'],
      en: '• **SI:** `(P × R × T) / 100` (try `si 1000 5 2`!)\n• **CI Amount:** `A = P(1 + R/100)ᵀ`',
      hi: '• **साधारण ब्याज:** `(मूलधन × दर × समय) / 100` (`si 1000 5 2` आज़माएं!)\n• **चक्रवृद्धि मिश्रधन:** `A = P(1 + R/100)ᵀ`',
    ),
    _KnowledgeEntry(
      id: 'calculus',
      keywords: ['derivative', 'integration', 'calculus', 'अवकलन', 'समाकलन'],
      en: '**Calculus Essentials:**\n• `d/dx(xⁿ) = n·xⁿ⁻¹` | `d/dx(sin x) = cos x` | `d/dx(eˣ) = eˣ`\n• `∫xⁿ dx = xⁿ⁺¹/(n+1) + C` (`n ≠ -1`)',
      hi: '**कैलकुलस सूत्र:**\n• `d/dx(xⁿ) = n·xⁿ⁻¹` | `d/dx(sin x) = cos x`\n• `∫xⁿ dx = xⁿ⁺¹/(n+1) + C`',
    ),
    _KnowledgeEntry(
      id: 'prime',
      keywords: ['prime number', 'अभाज्य संख्या', 'composite number'],
      en: 'A **prime number** (> 1) is divisible only by 1 and itself. Smallest prime: **2** (only even prime!). Examples: `2, 3, 5, 7, 11, 13, 17, 19`.',
      hi: '**अभाज्य संख्या:** 1 से बड़ी वह संख्या जो केवल 1 और स्वयं से विभाजित हो। सबसे छोटी अभाज्य संख्या **2** है।',
    ),
    _KnowledgeEntry(
      id: 'probability',
      keywords: ['probability', 'permutation', 'combination', 'प्रायिकता', 'क्रमचय'],
      en: '• **Probability:** `P(E) = Favorable / Total` (`0 ≤ P ≤ 1`)\n• **nPr** = `n! / (n-r)!` | **nCr** = `n! / (r!(n-r)!)`',
      hi: '• **प्रायिकता:** `P(E) = अनुकूल परिणाम / कुल परिणाम`\n• **क्रमचय:** `n!/(n-r)!` | **संचय:** `n!/(r!(n-r)!)`',
    ),
    _KnowledgeEntry(
      id: 'ap_gp',
      keywords: ['arithmetic progression', 'geometric progression', 'nth term', 'समांतर श्रेणी'],
      en: '• **AP:** `aₙ = a + (n-1)d`, `Sₙ = n/2 [2a + (n-1)d]`\n• **GP:** `aₙ = a·rⁿ⁻¹`, `S∞ = a / (1-r)` (`|r| < 1`)',
      hi: '• **समांतर श्रेणी (AP):** `aₙ = a + (n-1)d`\n• **गुणोत्तर श्रेणी (GP):** `aₙ = a·rⁿ⁻¹`',
    ),

    // BIOLOGY
    _KnowledgeEntry(
      id: 'photosynthesis',
      keywords: ['photosynthesis', 'प्रकाश संश्लेषण', 'chlorophyll', 'क्लोरोफिल'],
      en: '**Photosynthesis:** Green plants synthesize glucose using sunlight, water, and CO₂ inside **chloroplasts**:\n`6CO₂ + 6H₂O → C₆H₁₂O₆ + 6O₂`',
      hi: '**प्रकाश संश्लेषण:** हरे पौधे सूर्य के प्रकाश व क्लोरोफिल की मदद से भोजन बनाते हैं:\n`6CO₂ + 6H₂O → C₆H₁₂O₆ + 6O₂`',
    ),
    _KnowledgeEntry(
      id: 'cell',
      keywords: ['mitochondria', 'powerhouse', 'cell', 'nucleus', 'dna', 'rna', 'कोशिका', 'माइटोकॉन्ड्रिया'],
      en: '• **Cell:** Basic structural unit of life.\n• **Mitochondria:** Powerhouse (produces **ATP**).\n• **Nucleus:** Control center housing **DNA**.\n• **Ribosome:** Protein synthesis.',
      hi: '• **कोशिका:** जीवन की सबसे छोटी इकाई।\n• **माइटोकॉन्ड्रिया:** पावरहाउस (**ATP** ऊर्जा बनाता है)।\n• **केंद्रक:** इसमें **DNA** रहता है।',
    ),
    _KnowledgeEntry(
      id: 'heart_blood',
      keywords: ['heart', 'blood', 'hemoglobin', 'हृदय', 'रक्त', 'circulation'],
      en: 'The human **heart** has **4 chambers** (2 atria, 2 ventricles). Normal rate: **60–100 bpm**. Red blood cells carry O₂ via **hemoglobin**.',
      hi: 'मानव **हृदय** में **4 कक्ष** होते हैं। सामान्य धड़कन **60–100 बार/मिनट** होती है।',
    ),
    _KnowledgeEntry(
      id: 'vitamins',
      keywords: ['vitamin', 'विटामिन', 'deficiency', 'scurvy', 'rickets'],
      en: '**Essential Vitamins:**\n• **A** (Vision) • **B** (Metabolism) • **C** (Immunity, scurvy) • **D** (Bones, sunlight, rickets) • **K** (Blood clotting)',
      hi: '**प्रमुख विटामिन:**\n• **A** (आँखें) • **B** (ऊर्जा) • **C** (रोग प्रतिरोधक) • **D** (हड्डियाँ) • **K** (रक्त का थक्का)',
    ),
    _KnowledgeEntry(
      id: 'bones',
      keywords: ['human bones', 'skeleton', 'femur', 'stapes', 'हड्डियाँ', 'हड्डी'],
      en: 'Adult humans have **206 bones**. Longest: **Femur** (thigh). Smallest: **Stapes** (middle ear).',
      hi: 'वयस्क मानव शरीर में **206 हड्डियाँ** होती हैं। सबसे लंबी: **फीमर (जांघ)**, सबसे छोटी: **स्टेपीज़ (कान)**।',
    ),
    _KnowledgeEntry(
      id: 'mendel',
      keywords: ['mendel', 'genetics', 'chromosome', 'मेंडल', 'आनुवंशिकी', 'गुणसूत्र'],
      en: '**Genetics:** Humans have **46 chromosomes (23 pairs)**. Mendel’s laws: Dominance, Segregation, and Independent Assortment.',
      hi: '**आनुवंशिकी:** मनुष्य में **46 गुणसूत्र (23 जोड़े)** होते हैं। मेंडल के 3 नियम: प्रभाविता, पृथक्करण व स्वतंत्र अपव्यूहन।',
    ),

    // HINDI & ENGLISH GRAMMAR
    _KnowledgeEntry(
      id: 'hindi_grammar',
      keywords: ['sangya', 'sarvanam', 'visheshan', 'kriya', 'संज्ञा', 'सर्वनाम', 'विशेषण', 'क्रिया'],
      en: '**Hindi Grammar:**\n• **Sangya (Noun)** • **Sarvanam (Pronoun)** • **Visheshan (Adjective)** • **Kriya (Verb)**',
      hi: '**हिंदी व्याकरण:**\n• **संज्ञा:** नाम बताने वाले शब्द\n• **सर्वनाम:** संज्ञा के स्थान पर प्रयुक्त\n• **विशेषण:** विशेषता बताने वाले शब्द\n• **क्रिया:** कार्य का बोध कराने वाले शब्द',
    ),
    _KnowledgeEntry(
      id: 'sandhi_samas',
      keywords: ['sandhi', 'samas', 'alankar', 'संधि', 'समास', 'अलंकार'],
      en: '• **Sandhi:** Sound joining (`विद्या + आलय = विद्यालय`)\n• **Samas:** Word compounding (`राजपुत्र`)\n• **Alankar:** Literary poetic ornaments',
      hi: '• **संधि:** दो वर्णों का मेल (`विद्या + आलय = विद्यालय`)\n• **समास:** शब्दों का संक्षेप (`राजपुत्र`)\n• **अलंकार:** काव्य की शोभा बढ़ाने वाले तत्व',
    ),
    _KnowledgeEntry(
      id: 'tenses',
      keywords: ['tense', 'tenses', 'past tense', 'present tense', 'future tense', 'काल'],
      en: '**3 Main Tenses:**\n• **Present:** Simple, Continuous, Perfect, Perfect Continuous\n• **Past:** Completed actions\n• **Future:** Actions ahead (`will / shall`)',
      hi: '**काल के 3 मुख्य भेद:**\n1. **वर्तमान काल (Present)**\n2. **भूतकाल (Past)**\n3. **भविष्य काल (Future)**',
    ),
    _KnowledgeEntry(
      id: 'active_passive',
      keywords: ['active voice', 'passive voice', 'direct indirect', 'narration'],
      en: '**Active → Passive:** Object becomes subject + `be + V³` (`She writes a letter` → `A letter is written by her`).',
      hi: '**Active → Passive:** कर्म (object) को कर्ता बनाकर `be + V³` प्रयोग किया जाता है।',
    ),

    // GK, INDIA, HISTORY, POLITY, SPACE & COMPUTER SCIENCE
    _KnowledgeEntry(
      id: 'india_capital',
      keywords: ['capital of india', 'भारत की राजधानी', 'new delhi', 'नई दिल्ली', 'independence day', 'republic day'],
      en: 'The capital of India is **New Delhi**. Independence Day: **15 August 1947** | Republic Day: **26 January 1950**.',
      hi: 'भारत की राजधानी **नई दिल्ली** है। स्वतंत्रता दिवस: **15 अगस्त 1947** | गणतंत्र दिवस: **26 जनवरी 1950**।',
    ),
    _KnowledgeEntry(
      id: 'constitution',
      keywords: ['constitution', 'संविधान', 'fundamental rights', 'मौलिक अधिकार', 'ambedkar'],
      en: 'The **Constitution of India** came into effect on **26 Jan 1950** (Drafting Committee Chairman: **Dr. B. R. Ambedkar**). It guarantees **6 Fundamental Rights** (Articles 12–35).',
      hi: '**भारतीय संविधान** **26 जनवरी 1950** को लागू हुआ (प्रारूप समिति अध्यक्ष: **डॉ. भीमराव आंबेडकर**)। इसमें **6 मौलिक अधिकार** हैं।',
    ),
    _KnowledgeEntry(
      id: 'solar_system',
      keywords: ['solar system', 'planet', 'planets', 'सौर मंडल', 'ग्रह'],
      en: '**8 Planets:** Mercury, Venus, Earth, Mars, Jupiter (largest), Saturn (rings), Uranus, Neptune.',
      hi: '**सौर मंडल के 8 ग्रह:** बुध, शुक्र, पृथ्वी, मंगल, बृहस्पति (सबसे बड़ा), शनि, अरुण, वरुण।',
    ),
    _KnowledgeEntry(
      id: 'isro',
      keywords: ['isro', 'chandrayaan', 'aditya', 'mangalyaan', 'इसरो', 'चंद्रयान'],
      en: '**ISRO** (founded 1969, HQ Bengaluru) leads India’s space missions — including **Mangalyaan (2013)**, **Chandrayaan-3** (historic lunar south pole landing, 2023), and **Aditya-L1** solar observatory.',
      hi: '**ISRO** (स्थापना 1969, मुख्यालय बेंगलुरु) ने **मंगलयान**, **चंद्रयान-3** (दक्षिणी ध्रुव पर ऐतिहासिक लैंडिंग) और **आदित्य-L1** जैसे सफल मिशन किए हैं।',
    ),
    _KnowledgeEntry(
      id: 'everest',
      keywords: ['tallest mountain', 'everest', 'एवरेस्ट', 'सबसे ऊंचा पर्वत'],
      en: '**Mount Everest** (Himalayas) is Earth’s highest peak above sea level at **8,848.86 meters**.',
      hi: '**माउंट एवरेस्ट** दुनिया की सबसे ऊँची चोटी है — ऊँचाई **8,848.86 मीटर**।',
    ),
    _KnowledgeEntry(
      id: 'computer_basics',
      keywords: ['cpu', 'ram', 'rom', 'computer', 'कंप्यूटर', 'artificial intelligence'],
      en: '• **CPU:** Central Processing Unit (brain)\n• **RAM:** Fast volatile working memory\n• **ROM:** Permanent startup memory\n• **AI:** Systems designed to learn, reason & assist humans',
      hi: '• **CPU:** कंप्यूटर का दिमाग\n• **RAM:** अस्थायी तेज़ मेमोरी\n• **ROM:** स्थायी मेमोरी\n• **AI:** स्मार्ट सीखने वाली तकनीक',
    ),
    _KnowledgeEntry(
      id: 'binary_bigo',
      keywords: ['binary', 'big o', 'time complexity', 'algorithm', 'data structure'],
      en: '**CS Essentials:**\n• **Binary:** Base-2 (`0`, `1`). `1010₂ = 10₁₀`.\n• **Big-O:** `O(1)` constant • `O(log n)` binary search • `O(n)` linear • `O(n log n)` merge/tim sort • `O(n²)` nested loops.',
      hi: '**CS मूल बातें:**\n• **Binary:** आधार-2 (`0`, `1`)।\n• **Big-O:** `O(1)` सबसे तेज़, `O(log n)` बाइनरी सर्च, `O(n)` लीनियर, `O(n²)` नेस्टेड लूप।',
    ),
    _KnowledgeEntry(
      id: 'health_study',
      keywords: ['drink water', 'sleep', 'health', 'memory tip', 'नींद', 'सेहत', 'पानी पीना'],
      en: '**Healthy Study Habits:** Sleep **7–8 hours** daily (locks in memory), drink **2–3 L** water, and use **25/5 Pomodoro** breaks.',
      hi: '**स्वस्थ पढ़ाई की आदतें:** रोज़ **7–8 घंटे नींद**, पर्याप्त पानी और **25/5 Pomodoro** ब्रेक।',
    ),
  ];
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
    var left = parsePower();
    while (!isAtEnd) {
      final ch = input[_pos];
      if (ch == '*' || ch == '/' || ch == '%') {
        _pos++;
        final right = parsePower();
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

  double parsePower() {
    final base = parseFactor();
    if (!isAtEnd && input[_pos] == '^') {
      _pos++;
      final exp = parsePower();
      return math.pow(base, exp).toDouble();
    }
    return base;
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
