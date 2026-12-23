import 'dart:math' as math;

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

enum _ReplyLang { english, hinglish, hindi }

class _KnowledgeEntry {
  const _KnowledgeEntry({
    required this.keywords,
    required this.en,
    required this.hi,
  });

  final List<String> keywords;
  final String en;
  final String hi;

  String forLang(_ReplyLang lang) {
    return switch (lang) {
      _ReplyLang.hindi || _ReplyLang.hinglish => hi,
      _ReplyLang.english => en,
    };
  }
}

/// Advanced, zero-bloat bilingual (Hindi Devanagari + Hinglish + English)
/// offline AI assistant for AARTAV.
///
/// Covers greetings, personal app data access, arithmetic/sqrt/percent/average
/// math, unit conversions, study planning, general knowledge, and 50+ curated
/// Physics, Chemistry, Math, Biology, Grammar, Science, Space & Tech concepts.
class OfflineAiEngine {
  const OfflineAiEngine();

  OfflineAiResult respond({
    required String prompt,
    required AssistantStudentContext ctx,
  }) {
    final raw = prompt.trim();
    final lower = raw.toLowerCase();
    final lang = _detectLanguage(raw, lower);
    final name = ctx.profile.firstName;

    // 1. Unit converter (e.g., "5 km to m", "37 c to f", "2 kg in g")
    final unitReply = _tryUnitConvert(lower, lang);
    if (unitReply != null) {
      return OfflineAiResult(reply: unitReply, handledLocally: true);
    }

    // 2. Advanced Math evaluator (percentages, sqrt, avg, arithmetic, powers)
    final mathReply = _tryEvaluateMath(raw, lower, lang);
    if (mathReply != null) {
      return OfflineAiResult(reply: mathReply, handledLocally: true);
    }

    // 3. Greetings
    if (_matchesAny(lower, [
          RegExp(
            r'^(hi+|hello+|hey+|hlo+|yo+|namaste|namaskar|pranam|radhe radhe|good\s*(morning|afternoon|evening|night)|gm|gn|sup|hola)\b',
          ),
          RegExp(
            r'^(हाय|हेलो|हैलो|नमस्ते|नमस्कार|प्रणाम|सुप्रभात|शुभ\s*(प्रभात|रात्रि|संध्या))',
          ),
        ]) &&
        raw.split(RegExp(r'\s+')).length <= 5) {
      final greeting = _timeGreeting(lang);
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          '$greeting, $name! मैं **AARTAV AI** हूँ — आपका तेज़ ऑफ़लाइन स्टडी असिस्टेंट।\n\n'
              'आप मुझसे हिंदी या अंग्रेज़ी में **प्रोग्रेस**, **नोट्स**, **टेस्ट स्कोर**, **तारीख/समय**, **गणित** (`25 * 14`, `15% of 200`, `sqrt(81)`), **यूनिट कन्वर्ज़न** (`5 km to m`), और **Science/Math/GK के कॉमन सवाल** पूछ सकते हैं!',
        _ReplyLang.hinglish =>
          '$greeting, $name! Main **AARTAV AI** hoon — aapka fast offline study companion.\n\n'
              'Mujhse **progress**, **notes**, **scores**, **date/time**, **math** (`25 * 14`, `15% of 200`), **unit convert** (`5 km to m`), aur **Science/Math/GK** ke common sawal pooch sakte hain!',
        _ReplyLang.english =>
          '$greeting, $name! I am **AARTAV AI**, your fast offline study companion.\n\n'
              'Ask me about your **progress**, **notes**, **scores**, **date/time**, **math** (`25 * 14`, `15% of 200`, `sqrt(81)`), **unit conversions** (`5 km to m`), or common **Science, Math, Grammar & GK** questions!',
      };
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    // 4. Casual conversation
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
          'I am doing great and ready to help, $name! 😊 Would you like to work on **${ctx.selectedSubjectName}** or check your progress?',
      };
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    // 5. Identity / Who are you
    if (_matchesAny(lower, [
      RegExp(
        r'\b(who are you|your name|what are you|tum kaun|kon ho|kaun ho|about you|who made you)\b',
      ),
      RegExp(r'(तुम कौन|आप कौन|तुम्हारा नाम|मेबाई|आर्तव क्या)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'मैं **AARTAV AI** हूँ — AARTAV ऐप का स्मार्ट ऑफ़लाइन असिस्टेंट, जो हिंदी और अंग्रेज़ी दोनों समझता है।\n\n'
              '• सामान्य पढ़ाई के 50+ टॉपिक (Physics, Chemistry, Math, Biology, Grammar, GK)\n'
              '• पर्सनल डेटा एक्सेस (प्रोफाइल, प्रोग्रेस, नोट्स, स्कोर)\n'
              '• कैलकुलेटर व यूनिट कन्वर्टर\n'
              '• गहरे/ताज़ा सवालों के लिए वैकल्पिक **Gemini API** सपोर्ट',
        _ReplyLang.hinglish =>
          'Main **AARTAV AI** hoon — AARTAV app ka smart offline assistant jo Hindi aur English dono samajhta hai!\n\n'
              '• Personal data (profile, progress, notes, scores)\n'
              '• 50+ Physics, Chemistry, Math, Biology, Grammar & GK topics\n'
              '• Calculator, sqrt, percentage & unit converter\n'
              '• Optional **Gemini API** for live/deep questions',
        _ReplyLang.english =>
          'I am **AARTAV AI**, the built-in offline study assistant inside **AARTAV** supporting both **English and Hindi**.\n\n'
              '• Personal access (profile, progress, notes, test scores)\n'
              '• 50+ Science, Math, Grammar, Space, Tech & GK concepts\n'
              '• Built-in calculator, percentages, averages & unit converter\n'
              '• Optional **Gemini API** for deep or live web topics',
      };
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    // 6. Thanks / Bye
    if (_matchesAny(lower, [
      RegExp(r'\b(thanks|thank you|thx|ty|shukriya|dhanyawad|bahut achha|nice|awesome|good job)\b'),
      RegExp(r'(धन्यवाद|शुक्रिया|थैंक्यू|बहुत अच्छा)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi => 'आपका स्वागत है, $name! ऐसे ही फोकस के साथ आगे बढ़ते रहें। ✨',
        _ReplyLang.hinglish => 'Always welcome, $name! Focus ke saath aise hi aage badhte raho. ✨',
        _ReplyLang.english => 'You are always welcome, $name! Keep up the focused momentum. ✨',
      };
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    if (_matchesAny(lower, [
      RegExp(r'^(bye|goodbye|see you|alvida|ok bye|good night)\b'),
      RegExp(r'^(बाय|अलविदा|शुभ रात्रि)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi => 'अलविदा $name! अच्छा ब्रेक लें और जब भी ज़रूरत हो वापस आएँ। 👋',
        _ReplyLang.hinglish => 'Bye $name! Accha break lo aur jab zaroorat ho wapas aao. 👋',
        _ReplyLang.english => 'Goodbye $name! Take a refreshing break and come back anytime. 👋',
      };
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    // 7. Help
    if (_matchesAny(lower, [
      RegExp(r'\b(help|commands|what can you do|kya kar sakte|features|menu)\b'),
      RegExp(r'(मदद|क्या कर सकते|सहायता)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          'आप मुझसे ऑफ़लाइन यह सब पूछ सकते हैं:\n\n'
              '• **पर्सनल:** "मेरा नाम", "मेरी प्रोग्रेस", "मेरे नोट्स", "मेरे स्कोर"\n'
              '• **गणित:** `25 * 14`, `15% of 200`, `sqrt(144)`, `avg 10, 20, 30`\n'
              '• **यूनिट:** `5 km to m`, `37 c to f`, `2 kg to g`, `1 gb to mb`\n'
              '• **विषय:** Newton laws, Gravity, Ohm law, Atom, pH, Photosynthesis, Pythagoras, Trigonometry, Cell, DNA, Sandhi, Tense, Solar System\n'
              '• **स्टडी:** "स्टडी प्लान", "मोटिवेशन", "जोक", "आज की तारीख"',
        _ReplyLang.hinglish =>
          'Aap offline mujhse yeh sab pooch sakte hain:\n\n'
              '• **Personal:** "My name", "My progress", "My notes", "My scores"\n'
              '• **Math:** `25 * 14`, `15% of 200`, `sqrt(144)`, `avg 10, 20, 30`\n'
              '• **Unit Convert:** `5 km to m`, `37 c to f`, `2 kg to g`, `1 gb to mb`\n'
              '• **Topics:** Newton laws, Gravity, Ohm law, Atom, pH, Cell, DNA, Pythagoras, Trig, Tenses, Sandhi, Solar System, AI\n'
              '• **More:** "Study plan", "Motivate me", "Joke", "Date/Time"',
        _ReplyLang.english =>
          'Here is what I handle instantly offline:\n\n'
              '• **Personal:** "My name", "My progress", "Physics progress", "My notes", "My scores"\n'
              '• **Math:** `25 * 14`, `15% of 200`, `sqrt(144)`, `avg 10, 20, 30`, `2^8`\n'
              '• **Units:** `5 km to m`, `37 c to f`, `2 kg to g`, `90 min to hr`, `1 gb to mb`\n'
              '• **Knowledge:** Physics, Chemistry, Math, Biology, Grammar, India, Space, Computers\n'
              '• **Extras:** "Study plan", "Motivate me", "Joke", "Date", "Time"',
      };
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    // 8. Personal profile
    if (_matchesAny(lower, [
      RegExp(r'\b(my name|mera naam|who am i|my profile|my class|my board|my goal|my phone)\b'),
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
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    // 9. Per-subject progress
    for (final s in AppSubjects.all) {
      if (lower.contains(s.id) &&
          _matchesAny(lower, [
            RegExp(r'\b(progress|chapter|chapters|status|kitna|done|completed)\b'),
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
        );
      }
    }

    // 10. Overall progress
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
        reply: lang == _ReplyLang.hindi
            ? 'आपका कुल सिलेबस **$pct%** पूरा है (${ctx.completedChapters}/${ctx.totalChapters} चैप्टर):\n\n$lines'
            : 'Your overall syllabus is **$pct%** complete (${ctx.completedChapters}/${ctx.totalChapters} chapters):\n\n$lines',
        handledLocally: true,
      );
    }

    // 11. Personal notes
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
      );
    }

    // 12. Test scores
    if (_matchesAny(lower, [
      RegExp(r'\b(my score|my scores|test result|results|attempts|marks|avg score|score)\b'),
      RegExp(r'(रिजल्ट|स्कोर|मेरे नंबर|टेस्ट परिणाम)'),
    ])) {
      if (ctx.attempts.isEmpty) {
        return OfflineAiResult(
          reply: lang == _ReplyLang.hindi
              ? 'अभी कोई टेस्ट स्कोर दर्ज नहीं है। **Online Tests** पूरा करते ही परिणाम यहाँ दिखेंगे!'
              : 'No test attempts recorded yet. Complete a test from **Online Tests** and your results will appear here!',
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

    // 13. Date & Time
    if (_matchesAny(lower, [
          RegExp(r'\b(date|today|day|time|clock|tareekh|samay|aaj|month|year)\b'),
          RegExp(r'(तारीख|समय|आज कौन सा दिन|कितने बजे|दिन)'),
        ]) &&
        raw.split(RegExp(r'\s+')).length <= 7) {
      final now = DateTime.now();
      final dateStr = DateFormat('EEEE, d MMMM yyyy').format(now);
      final timeStr = DateFormat('h:mm a').format(now);
      return OfflineAiResult(
        reply: lang == _ReplyLang.hindi
            ? 'आज की तारीख **$dateStr** है और अभी समय **$timeStr** है।'
            : 'Today is **$dateStr**, and the current time is **$timeStr**.',
        handledLocally: true,
      );
    }

    // 14. Subject list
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
      );
    }

    // 15. Study plan / Revision / Motivation / Joke
    if (_matchesAny(lower, [
      RegExp(r'\b(study plan|timetable|schedule|pomodoro|revision|focus tip|study tip|exam tip)\b'),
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
      return OfflineAiResult(reply: reply, handledLocally: true);
    }

    if (_matchesAny(lower, [
      RegExp(r'\b(motivate|motivation|tired|bored|stress|himmat|inspire|quote)\b'),
      RegExp(r'(मोटिवेशन|थक गया|थक गई|मन नहीं|हौसला|प्रेरणा)'),
    ])) {
      final reply = switch (lang) {
        _ReplyLang.hindi =>
          '$name, रोज़ की सिर्फ **1% लगातार मेहनत** कुछ महीनों में बहुत बड़ा बदलाव लाती है। अभी बस **10 मिनट** का लक्ष्य रखें — शुरुआत ही सबसे बड़ी जीत है! 🌱',
        _ =>
          '$name, steady 1% daily progress compounds into extraordinary results. Just start with **10 focused minutes** right now — momentum takes care of the rest! 🌱',
      };
      return OfflineAiResult(reply: reply, handledLocally: true);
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
      return OfflineAiResult(reply: pick, handledLocally: true);
    }

    // 16. Ranked Offline Common-Question Knowledge Base (Physics, Chem, Math, Bio, Grammar, GK, Tech)
    final kbHit = _searchKnowledgeBase(lower, lang);
    if (kbHit != null) {
      return OfflineAiResult(reply: kbHit, handledLocally: true);
    }

    // Not matched locally -> eligible for Gemini API fallback!
    final fallback = switch (lang) {
      _ReplyLang.hindi =>
        'मैंने ऑफ़लाइन डेटाबेस में देखा, लेकिन "$raw" का विस्तृत जवाब मेरे लोकल सिस्टम में नहीं है।\n\n'
            '• ऊपर **Settings आइकन** से अपनी **Gemini API key** जोड़ें ताकि हर कठिन व ताज़ा सवाल का लाइव जवाब मिल सके।\n'
            '• या मुझसे गणित, यूनिट कन्वर्ज़न, साइंस के मुख्य नियम, प्रोग्रेस या नोट्स के बारे में पूछें।',
      _ =>
        'I checked my offline knowledge base, and "$raw" needs a deeper or live explanation.\n\n'
            '• Tap the **Settings icon** above to connect your **Gemini API key** for live answers.\n'
            '• Meanwhile, ask me any common Science/Math/Grammar/GK topic, math calculation, unit conversion, or your personal progress & notes!',
    };
    return OfflineAiResult(reply: fallback, handledLocally: false);
  }

  _ReplyLang _detectLanguage(String raw, String lower) {
    // Devanagari Unicode block U+0900–U+097F
    if (RegExp(r'[\u0900-\u097F]').hasMatch(raw)) {
      return _ReplyLang.hindi;
    }
    const hinglishHints = [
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
    ];
    final words = lower.split(RegExp(r'[^a-z]+'));
    if (words.any(hinglishHints.contains)) {
      return _ReplyLang.hinglish;
    }
    return _ReplyLang.english;
  }

  bool _matchesAny(String input, List<RegExp> patterns) =>
      patterns.any((p) => p.hasMatch(input));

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

  /// Smart unit converter supporting length, mass, temp, time, and storage.
  String? _tryUnitConvert(String lower, _ReplyLang lang) {
    final m = RegExp(
      r'^(-?\d+(?:\.\d+)?)\s*(km|m|cm|mm|kg|g|mg|c|f|min|hr|h|sec|s|gb|mb|kb)\s*(?:to|in|=|->)\s*(km|m|cm|mm|kg|g|mg|c|f|min|hr|h|sec|s|gb|mb|kb)$',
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

    if (res == null) return null;
    final fmt = _fmtNum(res);
    return lang == _ReplyLang.hindi
        ? '**${_fmtNum(val)} $from** = **$fmt $to**'
        : '`$val $from` = **$fmt $to**';
  }

  /// Evaluates arithmetic, powers, sqrt, percentages, and averages safely.
  String? _tryEvaluateMath(String raw, String lower, _ReplyLang lang) {
    // Percent of: "15% of 200"
    final pct = RegExp(
      r'^(\d+(?:\.\d+)?)\s*%\s*(?:of|ka)\s*(\d+(?:\.\d+)?)$',
    ).firstMatch(lower.trim());
    if (pct != null) {
      final p = double.parse(pct.group(1)!);
      final base = double.parse(pct.group(2)!);
      final result = (p / 100) * base;
      return '`${_fmtNum(p)}% of ${_fmtNum(base)}` = **${_fmtNum(result)}**';
    }

    // Square root: "sqrt(81)" or "root 81"
    final sq = RegExp(
      r'^(?:sqrt|root|square\s*root\s*of)\s*\(?\s*(\d+(?:\.\d+)?)\s*\)?$',
    ).firstMatch(lower.trim());
    if (sq != null) {
      final n = double.parse(sq.group(1)!);
      return '`√${_fmtNum(n)}` = **${_fmtNum(math.sqrt(n))}**';
    }

    // Average: "avg 10, 20, 30"
    final avg = RegExp(r'^(?:avg|average|mean)\s+([\d.,\s]+)$')
        .firstMatch(lower.trim());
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

  String? _searchKnowledgeBase(String lower, _ReplyLang lang) {
    _KnowledgeEntry? best;
    var bestScore = 0;

    for (final entry in _knowledgeBase) {
      var score = 0;
      for (final kw in entry.keywords) {
        final isAscii = RegExp(r'^[\x00-\x7F]+$').hasMatch(kw);
        final matched = isAscii
            ? RegExp(r'(?<![a-z0-9])' + RegExp.escape(kw) + r'(?![a-z0-9])')
                .hasMatch(lower)
            : lower.contains(kw);
        if (matched) {
          score += kw.contains(' ') ? 3 : 2;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = entry;
      }
    }
    return bestScore >= 2 ? best?.forLang(lang) : null;
  }

  static const List<_KnowledgeEntry> _knowledgeBase = [
    // PHYSICS
    _KnowledgeEntry(
      keywords: ['newton', 'laws of motion', 'न्यूटन', 'गति के नियम', 'inertia', 'जड़त्व'],
      en: '**Newton’s Three Laws of Motion:**\n1. **Inertia:** An object stays at rest or constant motion unless acted on by a net external force.\n2. **F = ma:** Force equals mass times acceleration.\n3. **Action–Reaction:** Every action has an equal and opposite reaction.',
      hi: '**न्यूटन के गति के तीन नियम:**\n1. **जड़त्व का नियम:** कोई वस्तु अपनी विराम या समान गति की अवस्था तब तक बनाए रखती है जब तक बाहरी बल न लगे।\n2. **F = ma:** बल = द्रव्यमान × त्वरण।\n3. **क्रिया–प्रतिक्रिया:** प्रत्येक क्रिया की बराबर और विपरीत प्रतिक्रिया होती है।',
    ),
    _KnowledgeEntry(
      keywords: ['gravity', 'gravitation', 'गुरुत्वाकर्षण', 'free fall', 'g ='],
      en: '**Gravity:** Every mass attracts every other mass (`F = G m₁m₂ / r²`). On Earth’s surface, acceleration due to gravity **g ≈ 9.8 m/s²**.',
      hi: '**गुरुत्वाकर्षण:** ब्रह्मांड का हर पिंड दूसरे पिंड को अपनी ओर आकर्षित करता है (`F = G m₁m₂ / r²`)। पृथ्वी की सतह पर **g ≈ 9.8 m/s²** होता है।',
    ),
    _KnowledgeEntry(
      keywords: ['ohm', 'ओम का नियम', 'voltage', 'resistance', 'current', 'v = ir'],
      en: '**Ohm’s Law:** At constant temperature, current through a conductor is proportional to voltage across it: **V = I × R** (`V` = Volts, `I` = Amps, `R` = Ohms Ω).',
      hi: '**ओम का नियम:** स्थिर तापमान पर किसी चालक में प्रवाहित धारा (I) विभवांतर (V) के समानुपाती होती है: **V = I × R**।',
    ),
    _KnowledgeEntry(
      keywords: ['speed of light', 'प्रकाश की चाल', 'light speed'],
      en: 'The speed of light in vacuum is **c ≈ 3 × 10⁸ m/s** (~300,000 km/s). Sunlight takes about **8 minutes 20 seconds** to reach Earth.',
      hi: 'निर्वात में प्रकाश की चाल **3 × 10⁸ m/s** (~3 लाख km/s) होती है। सूर्य का प्रकाश पृथ्वी तक पहुँचने में लगभग **8 मिनट 20 सेकंड** लेता है।',
    ),
    _KnowledgeEntry(
      keywords: ['speed', 'velocity', 'acceleration', 'वेग', 'चाल', 'त्वरण'],
      en: '• **Speed** = Distance / Time (scalar)\n• **Velocity** = Displacement / Time (vector)\n• **Acceleration** = Change in velocity / Time (`a = (v - u) / t`)',
      hi: '• **चाल (Speed)** = दूरी / समय\n• **वेग (Velocity)** = विस्थापन / समय\n• **त्वरण (Acceleration)** = वेग परिवर्तन / समय (`a = (v - u) / t`)',
    ),
    _KnowledgeEntry(
      keywords: ['kinetic energy', 'potential energy', 'work', 'power', 'ऊर्जा', 'कार्य', 'शक्ति'],
      en: '• **Work:** `W = F × d` (Joule)\n• **Kinetic Energy:** `KE = ½mv²`\n• **Potential Energy:** `PE = mgh`\n• **Power:** `P = W / t` (Watt)',
      hi: '• **कार्य (Work):** `W = F × d` (जूल)\n• **गतिज ऊर्जा (KE):** `½mv²`\n• **स्थितिज ऊर्जा (PE):** `mgh`\n• **शक्ति (Power):** `P = W / t` (वाट)',
    ),
    _KnowledgeEntry(
      keywords: ['reflection', 'refraction', 'lens formula', 'mirror formula', 'परावर्तन', 'अपवर्तन', 'दर्पण'],
      en: '• **Mirror Formula:** `1/f = 1/v + 1/u`\n• **Lens Formula:** `1/f = 1/v - 1/u`\n• **Magnification:** `m = hᵢ/hₒ`\n• **Snell’s Law:** `n₁ sin i = n₂ sin r`',
      hi: '• **दर्पण सूत्र:** `1/f = 1/v + 1/u`\n• **लेंस सूत्र:** `1/f = 1/v - 1/u`\n• **स्नेल का नियम:** `n₁ sin i = n₂ sin r`',
    ),
    _KnowledgeEntry(
      keywords: ['sound', 'frequency', 'wavelength', 'ध्वनि', 'आवृत्ति', 'तरंगदैर्ध्य'],
      en: '**Waves & Sound:** Wave speed `v = f × λ` (frequency × wavelength). Humans hear **20 Hz to 20,000 Hz**. Sound needs a medium and travels fastest in solids.',
      hi: '**ध्वनि और तरंग:** तरंग वेग `v = f × λ`। मनुष्य **20 Hz से 20,000 Hz** तक सुन सकता है। ध्वनि को माध्यम की आवश्यकता होती है और यह ठोस में सबसे तेज़ चलती है।',
    ),

    // CHEMISTRY
    _KnowledgeEntry(
      keywords: ['atom', 'electron', 'proton', 'neutron', 'परमाणु', 'इलेक्ट्रॉन', 'प्रोटॉन', 'न्यूट्रॉन'],
      en: '**Structure of Atom:**\n• **Proton (+1)** & **Neutron (0)** sit in the nucleus.\n• **Electron (−1)** orbits around the nucleus in shells.\n• Atomic Number (`Z`) = number of protons; Mass Number (`A`) = protons + neutrons.',
      hi: '**परमाणु की संरचना:**\n• नाभिक में **प्रोटॉन (+)** और **न्यूट्रॉन (उदासीन)** होते हैं।\n• बाहर कक्षाओं में **इलेक्ट्रॉन (−)** चक्कर लगाते हैं।\n• परमाणु क्रमांक (Z) = प्रोटॉन की संख्या।',
    ),
    _KnowledgeEntry(
      keywords: ['ph', 'acid', 'base', 'salt', 'अम्ल', 'क्षार', 'लवण'],
      en: '**pH Scale (0–14):**\n• **pH < 7:** Acidic (lemon juice, vinegar)\n• **pH = 7:** Neutral (pure water)\n• **pH > 7:** Basic/Alkaline (soap, baking soda)',
      hi: '**pH स्केल (0–14):**\n• **pH < 7:** अम्लीय (नींबू, सिरका)\n• **pH = 7:** उदासीन (शुद्ध पानी)\n• **pH > 7:** क्षारीय (साबुन, बेकिंग सोडा)',
    ),
    _KnowledgeEntry(
      keywords: ['water formula', 'h2o', 'पानी का सूत्र', 'जल का सूत्र'],
      en: 'The chemical formula of water is **H₂O** — two Hydrogen atoms covalently bonded to one Oxygen atom.',
      hi: 'जल (पानी) का रासायनिक सूत्र **H₂O** है — इसमें 2 हाइड्रोजन और 1 ऑक्सीजन परमाणु होते हैं।',
    ),
    _KnowledgeEntry(
      keywords: ['periodic table', 'आवर्त सारणी', 'elements', 'mendeleev'],
      en: 'The **Modern Periodic Table** has **118 elements**, arranged by **atomic number** into **7 periods** (rows) and **18 groups** (columns). Proposed by Henry Moseley.',
      hi: '**आधुनिक आवर्त सारणी** में **118 तत्व** परमाणु क्रमांक के क्रम में **7 आवर्त** और **18 वर्गों** में व्यवस्थित हैं (हेनरी मोज़ले)।',
    ),
    _KnowledgeEntry(
      keywords: ['mole', 'avogadro', 'मोल', 'अवोगाद्रो'],
      en: '**Mole Concept:** 1 mole = **6.022 × 10²³** particles (Avogadro’s number `Nₐ`). Formula: `n = given mass / molar mass`.',
      hi: '**मोल अवधारणा:** 1 मोल = **6.022 × 10²³** कण (अवोगाद्रो संख्या)। सूत्र: `n = दिया गया द्रव्यमान / मोलर द्रव्यमान`।',
    ),
    _KnowledgeEntry(
      keywords: ['oxidation', 'reduction', 'redox', 'ऑक्सीकरण', 'अपचयन'],
      en: '**Redox (OIL RIG):**\n• **Oxidation:** Loss of electrons / gain of oxygen.\n• **Reduction:** Gain of electrons / loss of oxygen.',
      hi: '**रेडॉक्स अभिक्रिया:**\n• **ऑक्सीकरण:** ऑक्सीजन का जुड़ना या इलेक्ट्रॉन का त्याग।\n• **अपचयन:** ऑक्सीजन का निकलना या इलेक्ट्रॉन का ग्रहण।',
    ),

    // MATHEMATICS
    _KnowledgeEntry(
      keywords: ['pythagoras', 'पाइथागोरस', 'right triangle', 'hypotenuse', 'कर्ण'],
      en: '**Pythagoras Theorem:** In a right triangle, **c² = a² + b²** (`Hypotenuse² = Base² + Perpendicular²`). Common triple: `3, 4, 5` and `5, 12, 13`.',
      hi: '**पाइथागोरस प्रमेय:** समकोण त्रिभुज में **कर्ण² = आधार² + लंब²** (`c² = a² + b²`)।',
    ),
    _KnowledgeEntry(
      keywords: ['quadratic', 'द्विघात', 'discriminant', 'b2 - 4ac'],
      en: '**Quadratic Formula** for `ax² + bx + c = 0`:\n`x = (-b ± √(b² - 4ac)) / 2a`\n• `D > 0`: 2 real roots • `D = 0`: equal roots • `D < 0`: complex roots',
      hi: '**द्विघात सूत्र** (`ax² + bx + c = 0`):\n`x = (-b ± √(b² - 4ac)) / 2a`',
    ),
    _KnowledgeEntry(
      keywords: ['area', 'circle', 'triangle', 'volume', 'sphere', 'cylinder', 'क्षेत्रफल', 'आयतन', 'वृत्त'],
      en: '**Key Mensuration Formulas:**\n• Circle Area: `πr²` | Circumference: `2πr`\n• Triangle Area: `½ × b × h`\n• Cylinder Volume: `πr²h`\n• Sphere Volume: `(4/3)πr³`',
      hi: '**प्रमुख क्षेत्रमिति सूत्र:**\n• वृत्त क्षेत्रफल: `πr²` | परिधि: `2πr`\n• त्रिभुज क्षेत्रफल: `½ × आधार × ऊँचाई`\n• बेलन आयतन: `πr²h` | गोला आयतन: `(4/3)πr³`',
    ),
    _KnowledgeEntry(
      keywords: ['trigonometry', 'sin', 'cos', 'tan', 'त्रिकोणमिति'],
      en: '**Core Trigonometry:**\n• `sin θ = P/H`, `cos θ = B/H`, `tan θ = P/B`\n• **Identity:** `sin²θ + cos²θ = 1`\n• `1 + tan²θ = sec²θ`, `1 + cot²θ = cosec²θ`',
      hi: '**प्रमुख त्रिकोणमिति:**\n• `sin θ = लंब/कर्ण`, `cos θ = आधार/कर्ण`, `tan θ = लंब/आधार`\n• **सर्वसमिका:** `sin²θ + cos²θ = 1`',
    ),
    _KnowledgeEntry(
      keywords: ['simple interest', 'compound interest', 'साधारण ब्याज', 'चक्रवृद्धि ब्याज'],
      en: '• **Simple Interest:** `SI = (P × R × T) / 100`\n• **Compound Amount:** `A = P(1 + R/100)ᵀ`',
      hi: '• **साधारण ब्याज:** `SI = (मूलधन × दर × समय) / 100`\n• **चक्रवृद्धि मिश्रधन:** `A = P(1 + R/100)ᵀ`',
    ),
    _KnowledgeEntry(
      keywords: ['derivative', 'integration', 'calculus', 'अवकलन', 'समाकलन'],
      en: '**Calculus Essentials:**\n• `d/dx(xⁿ) = n·xⁿ⁻¹` | `d/dx(sin x) = cos x`\n• `∫xⁿ dx = xⁿ⁺¹/(n+1) + C` (`n ≠ -1`)',
      hi: '**कैलकुलस सूत्र:**\n• `d/dx(xⁿ) = n·xⁿ⁻¹` | `d/dx(sin x) = cos x`\n• `∫xⁿ dx = xⁿ⁺¹/(n+1) + C`',
    ),
    _KnowledgeEntry(
      keywords: ['prime number', 'अभाज्य संख्या', 'even', 'odd'],
      en: 'A **prime number** is greater than 1 and divisible only by 1 and itself. Smallest prime: **2** (the only even prime!). Examples: `2, 3, 5, 7, 11, 13, 17, 19`.',
      hi: '**अभाज्य संख्या:** 1 से बड़ी वह संख्या जो केवल 1 और स्वयं से विभाजित हो। सबसे छोटी अभाज्य संख्या **2** है (जैसे: `2, 3, 5, 7, 11, 13`)।',
    ),

    // BIOLOGY
    _KnowledgeEntry(
      keywords: ['photosynthesis', 'प्रकाश संश्लेषण', 'chlorophyll', 'क्लोरोफिल'],
      en: '**Photosynthesis:** Green plants make glucose using sunlight, water, and CO₂ inside **chloroplasts**:\n`6CO₂ + 6H₂O → C₆H₁₂O₆ + 6O₂`',
      hi: '**प्रकाश संश्लेषण:** हरे पौधे सूर्य के प्रकाश और क्लोरोफिल की मदद से भोजन बनाते हैं:\n`6CO₂ + 6H₂O → C₆H₁₂O₆ + 6O₂`',
    ),
    _KnowledgeEntry(
      keywords: ['mitochondria', 'powerhouse', 'cell', 'nucleus', 'dna', 'कोशिका', 'माइटोकॉन्ड्रिया'],
      en: '• **Cell:** Basic unit of life.\n• **Mitochondria:** Powerhouse of the cell (makes **ATP**).\n• **Nucleus:** Control center holding **DNA**.',
      hi: '• **कोशिका:** जीवन की सबसे छोटी इकाई।\n• **माइटोकॉन्ड्रिया:** कोशिका का पावरहाउस (**ATP** ऊर्जा बनाता है)।\n• **केंद्रक (Nucleus):** इसमें **DNA** सुरक्षित रहता है।',
    ),
    _KnowledgeEntry(
      keywords: ['heart', 'blood', 'हृदय', 'रक्त', 'circulation'],
      en: 'The human **heart** has **4 chambers** (2 atria, 2 ventricles). Normal heart rate is **60–100 beats/min**. Red blood cells carry oxygen via **hemoglobin**.',
      hi: 'मानव **हृदय** में **4 कक्ष** होते हैं (2 आलिंद, 2 निलय)। सामान्य धड़कन **60–100 बार/मिनट** होती है।',
    ),
    _KnowledgeEntry(
      keywords: ['vitamin', 'विटामिन', 'deficiency', 'disease'],
      en: '**Key Vitamins:**\n• **A** (Vision) • **B** (Energy/Metabolism) • **C** (Immunity, scurvy prevention) • **D** (Bones, sunlight) • **K** (Blood clotting)',
      hi: '**प्रमुख विटामिन:**\n• **A** (आँखें) • **B** (ऊर्जा) • **C** (रोग प्रतिरोधक क्षमता) • **D** (हड्डियाँ व धूप) • **K** (रक्त का थक्का)',
    ),
    _KnowledgeEntry(
      keywords: ['human bones', 'skeleton', 'हड्डियाँ', 'हड्डी'],
      en: 'An adult human body has **206 bones**. The longest bone is the **femur** (thigh), and the smallest is the **stapes** (middle ear).',
      hi: 'एक वयस्क मानव शरीर में **206 हड्डियाँ** होती हैं। सबसे लंबी हड्डी **फीमर (जांघ)** और सबसे छोटी **स्टेपीज़ (कान)** है।',
    ),

    // HINDI & ENGLISH GRAMMAR
    _KnowledgeEntry(
      keywords: ['sangya', 'sarvanam', 'visheshan', 'kriya', 'संज्ञा', 'सर्वनाम', 'विशेषण', 'क्रिया'],
      en: '**Hindi Grammar Basics:**\n• **Sangya (Noun):** Naming word\n• **Sarvanam (Pronoun):** Replaces noun\n• **Visheshan (Adjective):** Describes noun\n• **Kriya (Verb):** Action word',
      hi: '**हिंदी व्याकरण के मूल तत्व:**\n• **संज्ञा:** नाम बताने वाले शब्द\n• **सर्वनाम:** संज्ञा के स्थान पर प्रयुक्त शब्द (मैं, वह)\n• **विशेषण:** विशेषता बताने वाले शब्द\n• **क्रिया:** कार्य का बोध कराने वाले शब्द',
    ),
    _KnowledgeEntry(
      keywords: ['sandhi', 'samas', 'alankar', 'संधि', 'समास', 'अलंकार'],
      en: '• **Sandhi:** Joining of two nearby sounds (e.g., `विद्या + आलय = विद्यालय`).\n• **Samas:** Combining words to shorten meaning (e.g., `राजा का पुत्र = राजपुत्र`).\n• **Alankar:** Literary ornaments enhancing poetry.',
      hi: '• **संधि:** दो वर्णों के मेल से उत्पन्न विकार (`विद्या + आलय = विद्यालय`)।\n• **समास:** दो शब्दों के संक्षेप से नया शब्द (`राजपुत्र`)।\n• **अलंकार:** काव्य की शोभा बढ़ाने वाले तत्व।',
    ),
    _KnowledgeEntry(
      keywords: ['tense', 'tenses', 'past', 'present', 'future', 'काल'],
      en: '**3 Main Tenses:**\n• **Present:** Simple, Continuous, Perfect, Perfect Continuous\n• **Past:** Actions already completed\n• **Future:** Actions yet to happen (`will / shall`)',
      hi: '**काल के 3 मुख्य भेद:**\n1. **वर्तमान काल (Present)**\n2. **भूतकाल (Past)**\n3. **भविष्य काल (Future)**',
    ),

    // GENERAL KNOWLEDGE, INDIA, SPACE & TECH
    _KnowledgeEntry(
      keywords: ['capital of india', 'भारत की राजधानी', 'new delhi', 'नई दिल्ली'],
      en: 'The capital of India is **New Delhi**. India became independent on **15 August 1947** and a republic on **26 January 1950**.',
      hi: 'भारत की राजधानी **नई दिल्ली** है। भारत **15 अगस्त 1947** को आज़ाद हुआ और **26 जनवरी 1950** को गणतंत्र बना।',
    ),
    _KnowledgeEntry(
      keywords: ['solar system', 'planet', 'planets', 'सौर मंडल', 'ग्रह'],
      en: 'Our **Solar System** has **8 planets**: Mercury, Venus, Earth, Mars, Jupiter (largest), Saturn (rings), Uranus, and Neptune.',
      hi: 'हमारे **सौर मंडल** में **8 ग्रह** हैं: बुध, शुक्र, पृथ्वी, मंगल, बृहस्पति (सबसे बड़ा), शनि, अरुण और वरुण।',
    ),
    _KnowledgeEntry(
      keywords: ['tallest mountain', 'everest', 'एवरेस्ट', 'सबसे ऊंचा पर्वत'],
      en: '**Mount Everest** (Himalayas) is Earth’s highest peak above sea level at **8,848.86 meters**.',
      hi: '**माउंट एवरेस्ट** (हिमालय) दुनिया की सबसे ऊँची चोटी है — ऊँचाई **8,848.86 मीटर**।',
    ),
    _KnowledgeEntry(
      keywords: ['cpu', 'ram', 'rom', 'computer', 'कंप्यूटर', 'artificial intelligence'],
      en: '• **CPU:** Central Processing Unit (brain of computer)\n• **RAM:** Fast temporary memory (clears when off)\n• **ROM:** Permanent startup memory\n• **AI:** Systems designed to learn, reason & assist humans',
      hi: '• **CPU:** कंप्यूटर का दिमाग\n• **RAM:** अस्थायी तेज़ मेमोरी\n• **ROM:** स्थायी मेमोरी\n• **AI (कृत्रिम बुद्धिमत्ता):** सीखने व मदद करने वाली स्मार्ट तकनीक',
    ),
    _KnowledgeEntry(
      keywords: ['water', 'drink water', 'sleep', 'health', 'नींद', 'सेहत', 'पानी पीना'],
      en: '**Healthy Study Habits:**\n• Sleep **7–8 hours** daily (consolidates memory)\n• Drink **2–3 liters** of water\n• Follow **25/5 Pomodoro** breaks to avoid eye strain',
      hi: '**स्वस्थ पढ़ाई की आदतें:**\n• रोज़ **7–8 घंटे** की नींद (याददाश्त मज़बूत करती है)\n• पर्याप्त पानी पिएँ और **25/5** का ब्रेक लें।',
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
