import '../../models/simulation_item.dart';
import 'simulation_strings_hi.dart';

/// Bilingual ('en' <-> 'hi') dictionary and safe lookup helper.
///
/// Design rules:
/// - Brand names ("AARTAV", "AARTAV AI"), "Leaderboard", proper names,
///   and fixed topic/formula terms stay unchanged across modes.
/// - Math formulas, exponents/squares, matrices, determinants, and URLs are
///   NEVER translated.
/// - [lookup] guarantees raw keys, enum names, JSON blobs, or literal "null"
///   can never leak to the screen.
abstract final class AppStrings {
  static final Map<String, String> _memoEn = {};
  static final Map<String, String> _memoHi = {};
  static final RegExp _rawKeyRegex =
      RegExp(r'^[a-zA-Z0-9_]+\.[a-zA-Z0-9_]+(\.[a-zA-Z0-9_]+)*$');

  /// Pre-warms sanitized plain string caches for instant O(1) locale toggles.
  static void warmUpCache() {
    if (_memoEn.isNotEmpty && _memoHi.isNotEmpty) return;
    _en.forEach((k, v) {
      final s = _sanitize(v, k);
      if (s != null) _memoEn[k] = s;
    });
    _hi.forEach((k, v) {
      final s = _sanitize(v, k);
      if (s != null) _memoHi[k] = s;
    });
  }

  static const Map<String, String> _en = {
    // Navigation (fixed brands like AARTAV AI stay unchanged)
    'nav.home': 'Home',
    'nav.chats': 'Chats',
    'nav.study': 'Study',
    'nav.profile': 'Profile',

    // Greetings
    'greeting.morning': 'Good Morning',
    'greeting.afternoon': 'Good Afternoon',
    'greeting.evening': 'Good Evening',

    // Home
    'home.quickAccess': 'Quick Access',
    'home.onlineTests': 'Online Tests',
    'home.onlineTestsSub': 'Mock exams & results',
    'home.studyMaterials': 'Study Materials',
    'home.studyMaterialsSub': 'Chapters & guides',
    'home.notes': 'Notes',
    'home.notesSub': 'Saved summaries',
    'home.aiSub': 'Ask doubts anytime',
    'home.quickMathTest': 'Quick Math Test',
    'home.quickMathTestSub': 'Fast mental math practice',
    'home.continueLearning': 'Continue Studying',
    'home.studyHub': 'Study Hub',
    'home.subjects': 'Subjects',
    'home.upcomingTests': 'Upcoming Tests',
    'home.seeAll': 'See all',
    'home.recentActivity': 'Recent Activity',
    'home.announcements': 'Announcements',
    'home.announcementsSub': 'Latest notices from AARTAV.',
    'home.noAnnouncements': 'No announcements right now.',
    'home.viewAll': 'View all',
    'home.recommendedResources': 'Recommended Study Resources',

    // Profile & Settings ("Leaderboard" stays unchanged in both modes!)
    'profile.title': 'Profile',
    'profile.student': 'Student',
    'profile.chapters': 'Chapters',
    'profile.avgScore': 'Avg Score',
    'profile.notes': 'Notes',
    'profile.leaderboardSub': 'Top 3 podium, rankings & your points',
    'profile.appearance': 'Appearance',
    'profile.themeMode': 'Theme Mode',
    'profile.themeLight': 'Light',
    'profile.themeDark': 'Dark',
    'profile.themeSystem': 'System',
    'profile.language': 'Language',
    'profile.languageHint': 'Switch app language instantly',
    'profile.settings': 'Settings',
    'profile.accountAndStudy': 'Account & Study',
    'profile.editProfile': 'Edit Profile',
    'profile.privateTag': 'Private',
    'profile.savedNotes': 'Saved Notes',
    'profile.savedNotesSub': 'Manage your saved notes',
    'profile.firebaseSecurity': 'Firebase Security',
    'profile.firebaseSecuritySub': 'Role-protected Firestore profile',
    'profile.firebaseSecurityMsg':
        'Profile roles are protected by Cloud Firestore Security Rules.',
    'profile.deviceUnlock': 'Device Unlock (Optional)',
    'profile.deviceUnlockOn': 'Require fingerprint or passcode on resume',
    'profile.deviceUnlockOff': 'Lock app when returning from background',
    'profile.deviceUnlockUnsupported':
        'No fingerprint, face lock, or screen passcode is enrolled on this device.',
    'profile.deviceUnlockReason':
        'Confirm your device lock to enable App Lock',
    'profile.deviceUnlockCanceled': 'Device lock verification canceled.',
    'profile.linkedMethods': 'Linked Sign-In Methods',
    'profile.linkedSubEmpty': 'Link Google & Email to keep one UID',
    'profile.linkedSubPrefix': 'Linked',
    'profile.linkedSheetIntro':
        'Link both Google and Email & Password for {email} so you always enter the exact same profile & UID.',
    'profile.googleSignIn': 'Google Sign-In',
    'profile.emailPassword': 'Email & Password',
    'profile.connected': 'Connected',
    'profile.notLinkedYet': 'Not linked yet',
    'profile.link': 'Link',
    'profile.close': 'Close',
    'profile.setPasswordLabel': 'Set password (min 6 characters)',
    'profile.saveLinkPassword': 'Save & Link Password',
    'profile.passwordMinError': 'Enter a password of at least 6 characters.',
    'profile.googleLinked': 'Google linked to your existing account & UID!',
    'profile.emailLinked':
        'Email & Password linked to your existing UID!',
    'profile.signOut': 'Sign Out',
    'profile.signOutSub': 'Log out of {email}',
    'profile.signOutDialogTitle': 'Sign out?',
    'profile.signOutDialogBody':
        'Your notes, progress, and test history stay safely synced in Cloud Firestore.',
    'profile.signOutDeferred':
        'Authentication is deferred in this preview APK. Connect Firebase later to enable Sign Out.',
    'profile.completeTitle': 'Complete Your Profile',
    'profile.completeBody':
        'Welcome, {name}! Add your private phone number and class to unlock Personal & Group Chat.',
    'profile.completeAction': 'Complete Profile',
    'profile.later': 'Later',

    // Edit Profile
    'edit.title': 'Edit Profile',
    'edit.fullName': 'Full name *',
    'edit.fullNameError': 'Enter your full name.',
    'edit.phone': 'Phone number * (private)',
    'edit.phoneError': 'Enter a valid 10–15 digit phone number.',
    'edit.class': 'Class *',
    'edit.trackLabel': 'Class / Exam Track *',
    'edit.fullNameHint': 'Enter your full name',
    'edit.board': 'Board *',
    'edit.stream': 'Stream / Section',
    'edit.school': 'School (optional)',
    'edit.city': 'City (optional)',
    'edit.goal': 'Study goal',
    'edit.goalHint': 'Optional motivational focus',
    'edit.saveChanges': 'Save Changes',
    'edit.savedMsg': 'Profile & directory synced.',
    'edit.saveError': 'Could not update profile.',
    'track.changeTitle': 'Change Class / Track',
    'track.changeShort': 'Change',
    'track.changeSubtitle':
        'Your Study tab updates immediately to match your choice. Chats & Leaderboard stay shared.',
    'track.setupSubtitle':
        'Select your class or exam track to personalize your Study hub.',

    // Common actions
    'common.cancel': 'Cancel',
    'common.delete': 'Delete',
    'common.all': 'All',
    'common.back': 'Back',
    'common.roleStudent': 'Student',
    'common.roleAdmin': 'Admin',
    'common.statusActive': 'Active',

    // Study
    'study.title': 'Study',
    'study.subtitle': 'Subjects, chapter tracking & personal notes.',
    'study.notes': 'Notes',
    'study.interactiveLabs': 'Interactive Labs',
    'study.interactiveLabsSub': 'Simulations & step-by-step derivations',
    'study.cuetTestsSub': '7 subjects incl. GAT · 60-min mock tests',
    'study.class12Tests': 'Class 12th Tests',
    'study.class12TestsSub': '6 subjects · 60-min mock tests',
    'study.subjectsProgress': 'Subjects & Progress',
    'study.chaptersCompleted': '{done} of {total} chapters completed',

    // CUET JSON Uploader
    'cuet.importJson': 'Import JSON',
    'cuet.uploadFolder': 'Upload Folder / Batch JSONs',
    'cuet.uploadFolderShort': 'Folder Upload',
    'cuet.selectFolder': 'Select Folder',
    'cuet.selectMultipleFiles': 'Select Multiple JSONs',
    'cuet.folderSubtitle':
        'Auto-detects exam, subject & folder. Invalid files are skipped without aborting valid uploads.',
    'cuet.uploadBatchButton': 'Upload {count} Valid File(s)',
    'cuet.importTitle': 'Import CUET JSON Batch',
    'cuet.appendTitle': 'Append Questions to Set',
    'cuet.importSub':
        'Additive upload: existing tests & questions are never overwritten.',
    'cuet.modeFile': 'File',
    'cuet.modePaste': 'Paste',
    'cuet.modeUrl': 'URL',
    'cuet.dropZoneHint': 'Drag & drop .json file here or select below',
    'cuet.dropZoneMobileHint': 'Tap below to choose a .json file from storage',
    'cuet.dropZoneActive': 'Drop your .json file to preview',
    'cuet.selectJsonFile': 'Select JSON File',
    'cuet.changeJsonFile': 'Choose Another File',
    'cuet.addAsNewTest': 'Add as New Test',
    'cuet.appendToExisting': 'Append to Existing',
    'cuet.questionsReady': '{count} questions ready',
    'cuet.questionsDetected': '{count} questions detected — {target}',
    'cuet.validatePreview': 'Validate & Preview',
    'cuet.uploading': 'Uploading...',
    'cuet.saveNewSet': 'Add as New Test',
    'cuet.saveAppend': 'Append to Existing',
    'cuet.dropInvalidType': 'Only .json files are supported.',
    'cuet.uploadedNewToast': '{title} saved ({count} questions uploaded).',
    'cuet.uploadedAppendToast':
        'Added +{added} new questions ({total} total in test).',

    // Notes
    'notes.title': 'Notes',
    'notes.newNote': 'New Note',
    'notes.editNote': 'Edit Note',
    'notes.subject': 'Subject',
    'notes.titleLabel': 'Title',
    'notes.titleHint': 'Key formulas for Rotational Motion',
    'notes.contentLabel': 'Note content',
    'notes.contentHint': 'Write summaries, proofs, or reminders...',
    'notes.saveNote': 'Save Note',
    'notes.updateNote': 'Update Note',
    'notes.validationError': 'Please enter a title and content.',
    'notes.saveFailed': 'Failed to save note.',
    'notes.deleteTitle': 'Delete note?',
    'notes.deleteBody': 'Remove "{title}" from your saved notes?',
    'notes.deletedToast': 'Note deleted.',
    'notes.emptyTitle': 'No notes yet',
    'notes.emptyBody':
        'Tap "New Note" to save revision summaries directly to Cloud Firestore.',
    'notes.markDone': 'Mark Done (+10 pts)',
    'notes.completed': 'Completed (+10)',
    'notes.bonusToast': '+10 bonus pts earned & queued for Leaderboard!',

    // Interactive Labs / Simulations
    'sim.title': 'Interactive Labs',
    'sim.filterAll': 'All',
    'sim.filterPhet': 'Labs & PhET',
    'sim.filterDerivations': 'Derivations',
    'sim.classLabel9': '9th',
    'sim.classLabel10': '10th',
    'sim.classLabel11': '11th',
    'sim.classLabel12': '12th',
    'sim.comingSoonTitle': 'Class {level}th {subject}',
    'sim.comingSoonBody':
        'Interactive labs for Class {level}th are coming soon.',
    'sim.exploreClass12': 'Explore Class 12th',
    'sim.empty': 'No labs found in this section yet.',
    'sim.loadError': 'Could not load labs right now.',
    'sim.offlineToast':
        'Offline mode active — interactive visual lab ready below.',
    'sim.offlineBanner': 'Showing interactive visual view while offline.',
    'sim.browser': 'Browser',
    'sim.browserOpenTooltip': 'Open in browser',
    'sim.browserFail': 'Could not open external browser.',
    'sim.openLiveTooltip': 'Open live simulation',
    'sim.openLabTooltip': 'Interactive lab view',
    'sim.keyRelation': 'Key Relation',
    'sim.stepGuide': 'Step-by-Step Guide',
    'sim.showAll': 'Show all',
    'sim.stepper': 'Stepper',
    'sim.stepOf': 'Step {current} of {total}',
    'sim.previous': 'Previous',
    'sim.nextStep': 'Next Step',
    'sim.restart': 'Restart',

    // Subjects (names & taglines)
    'subject.physics.name': 'Physics',
    'subject.physics.tagline': 'Mechanics, optics & electromagnetism',
    'subject.chemistry.name': 'Chemistry',
    'subject.chemistry.tagline': 'Physical, organic & inorganic foundations',
    'subject.mathematics.name': 'Mathematics',
    'subject.mathematics.short': 'Math',
    'subject.mathematics.tagline': 'Calculus, algebra, vectors & probability',
    'subject.biology.name': 'Biology',
    'subject.biology.tagline': 'Cells, genetics & human physiology',
    'subject.hindi.name': 'Hindi',
    'subject.hindi.tagline': 'Sahitya, vyakaran & composition',
    'subject.english.name': 'English',
    'subject.english.tagline': 'Literature, grammar & writing craft',

    // Subject detail
    'subjectDetail.claimedTitle': 'Chapter +100 pts Claimed',
    'subjectDetail.timerTitle': 'Active Study Timer ({secs}/{target}s)',
    'subjectDetail.claimedSub': 'Verified · Already claimed for this chapter.',
    'subjectDetail.readySub': 'Active reading goal met! Claim your reward.',
    'subjectDetail.waitingSub':
        'Stay active for at least {secs}s to unlock +100 pts.',
    'subjectDetail.claimedBtn': 'Claimed',
    'subjectDetail.chaptersDoneLabel': 'Chapters Completed',
    'subjectDetail.chaptersRatio': '{done} / {total} chapters',
    'subjectDetail.topicLabel': 'Current chapter or topic',
    'subjectDetail.saveProgress': 'Save Progress',
    'subjectDetail.progressSaved': '{subject} progress saved.',
    'subjectDetail.saveError': 'Could not save progress.',
    'subjectDetail.coreAreas': 'Core Syllabus Areas',
    'subjectDetail.selectedChapter': 'Selected chapter: {area}',
    'subjectDetail.resources': 'Subject Resources',
    'subjectDetail.noResources': 'No {subject} resources uploaded yet.',
    'subjectDetail.claimedToast':
        '+100 chapter points earned & queued for Leaderboard!',
    'subjectDetail.alreadyClaimedToast': 'Already claimed for this chapter.',
    'subjectDetail.minReadToast':
        'Read actively for at least {secs}s to unlock +100 pts.',

    // Avatar picker sheet (preset labels stay unchanged)
    'avatar.title': 'Choose Your Avatar',
    'avatar.subtitle': 'Built-in avatars use 0 cloud storage.',
    'avatar.catAll': 'All',
    'avatar.catBoy': 'Boy',
    'avatar.catGirl': 'Girl',
    'avatar.catNeutral': 'Neutral',
    'avatar.uploadGallery': 'Upload from Gallery (1:1 · WebP)',
    'avatar.uploadHint':
        'Auto-cropped & compressed on-device to 256×256 px (~15–40 KB).',
    'avatar.saving': 'Saving {label}...',
    'avatar.updated': 'Avatar updated to {label} (offline-ready!).',
    'avatar.updateError': 'Could not update avatar.',
    'avatar.galleryNeedsAuth': 'Gallery upload requires Firebase sign-in.',
    'avatar.processing': 'Picking, cropping & compressing...',
    'avatar.syncing': 'Syncing profile...',
    'avatar.photoUploaded': 'Photo uploaded ({size}, 256×256 WebP).',
    'avatar.uploadFailed': 'Upload failed.',

    // AI Settings & Update banner
    'ai.settingsTitle': 'AARTAV AI Settings',
    'ai.saveSettings': 'Save Settings',
    'update.openSettings': 'Open Settings',
    'update.newAvailable': 'New Update Available',
    'update.requiredAvailable': 'Required Update Available',
    'update.downloading': 'Downloading {size}...',
    'update.downloadingShort': 'Downloading...',
    'update.verifying': 'Verifying...',
    'update.verifyingLong': 'Verifying security checksum...',
    'update.connecting': 'Connecting to release server...',
    'update.updateNow': 'Update Now',
    'update.retry': 'Retry Update',
    'update.install': 'Install',
    'update.hint':
        'Your data stays intact. Android asks one tap to confirm install.',
    'update.permissionNeeded':
        'Allow "Install unknown apps" for AARTAV, then tap Install.',
    'update.launchingInstaller':
        'Opening Android installer — tap Update once to keep all data.',
    'update.confirmInstaller':
        'Confirm once in Android installer to finish updating.',
    'update.checksumMismatch':
        'Security checksum mismatch. Please retry the download.',
    'update.timeout': 'Connection timed out. Please retry.',
    'update.offline': 'No internet connection. Please reconnect and retry.',
    'update.downloadFailed': 'Could not download update right now. Please retry.',
    'update.checkRowTitle': 'Check for Updates',
    'update.checkRowSub': 'Fetch the latest AARTAV release build',
    'update.checking': 'Checking for updates...',
    'update.upToDate': 'You are on the latest version ({version}).',
    'update.checkFailed': 'Could not check for updates right now.',
    'update.availableToast': 'Update {version} is ready on the Home screen!',
  };

  static const Map<String, String> _hi = {
    // Navigation (fixed brands like AARTAV AI stay unchanged)
    'nav.home': 'होम',
    'nav.chats': 'चैट',
    'nav.study': 'पढ़ाई',
    'nav.profile': 'प्रोफ़ाइल',

    // Greetings
    'greeting.morning': 'शुभ प्रभात',
    'greeting.afternoon': 'शुभ दोपहर',
    'greeting.evening': 'शुभ संध्या',

    // Home
    'home.quickAccess': 'त्वरित पहुँच',
    'home.onlineTests': 'ऑनलाइन टेस्ट',
    'home.onlineTestsSub': 'मॉक परीक्षा और परिणाम',
    'home.studyMaterials': 'अध्ययन सामग्री',
    'home.studyMaterialsSub': 'अध्याय और मार्गदर्शिकाएँ',
    'home.notes': 'नोट्स',
    'home.notesSub': 'सहेजे गए सारांश',
    'home.aiSub': 'कभी भी सवाल पूछें',
    'home.quickMathTest': 'त्वरित गणित टेस्ट',
    'home.quickMathTestSub': 'तेज़ मानसिक गणित अभ्यास',
    'home.continueLearning': 'पढ़ाई जारी रखें',
    'home.studyHub': 'स्टडी हब',
    'home.subjects': 'विषय',
    'home.upcomingTests': 'आगामी टेस्ट',
    'home.seeAll': 'सभी देखें',
    'home.recentActivity': 'हाल की गतिविधि',
    'home.announcements': 'घोषणाएँ',
    'home.announcementsSub': 'AARTAV की ताज़ा सूचनाएँ।',
    'home.noAnnouncements': 'अभी कोई नई घोषणा नहीं है।',
    'home.viewAll': 'सभी देखें',
    'home.recommendedResources': 'सुझाई गई अध्ययन सामग्री',

    // Profile & Settings ("Leaderboard" stays unchanged!)
    'profile.title': 'प्रोफ़ाइल',
    'profile.student': 'विद्यार्थी',
    'profile.chapters': 'अध्याय',
    'profile.avgScore': 'औसत अंक',
    'profile.notes': 'नोट्स',
    'profile.leaderboardSub': 'शीर्ष 3 पोडियम, रैंकिंग और आपके अंक',
    'profile.appearance': 'दिखावट',
    'profile.themeMode': 'थीम मोड',
    'profile.themeLight': 'लाइट',
    'profile.themeDark': 'डार्क',
    'profile.themeSystem': 'सिस्टम',
    'profile.language': 'भाषा (Language)',
    'profile.languageHint': 'ऐप की भाषा तुरंत बदलें',
    'profile.settings': 'सेटिंग्स',
    'profile.accountAndStudy': 'खाता और पढ़ाई',
    'profile.editProfile': 'प्रोफ़ाइल संपादित करें',
    'profile.privateTag': 'निजी',
    'profile.savedNotes': 'सहेजे गए नोट्स',
    'profile.savedNotesSub': 'Firestore में सहेजे नोट्स प्रबंधित करें',
    'profile.firebaseSecurity': 'Firebase सुरक्षा',
    'profile.firebaseSecuritySub': 'सुरक्षित Firestore प्रोफ़ाइल',
    'profile.firebaseSecurityMsg':
        'प्रोफ़ाइल भूमिकाएँ Cloud Firestore सुरक्षा नियमों से सुरक्षित हैं।',
    'profile.deviceUnlock': 'डिवाइस लॉक (वैकल्पिक)',
    'profile.deviceUnlockOn': 'ऐप खुलने पर फ़िंगरप्रिंट या पासकोड मांगें',
    'profile.deviceUnlockOff': 'बैकग्राउंड से लौटने पर ऐप लॉक रखें',
    'profile.deviceUnlockUnsupported':
        'इस डिवाइस में फ़िंगरप्रिंट, फ़ेस लॉक या स्क्रीन पासकोड सेट नहीं है।',
    'profile.deviceUnlockReason':
        'ऐप लॉक चालू करने के लिए डिवाइस लॉक सत्यापित करें',
    'profile.deviceUnlockCanceled': 'डिवाइस लॉक सत्यापन रद्द किया गया।',
    'profile.linkedMethods': 'जुड़े हुए साइन-इन तरीके',
    'profile.linkedSubEmpty': 'एक UID के लिए Google और Email जोड़ें',
    'profile.linkedSubPrefix': 'जुड़े हैं',
    'profile.linkedSheetIntro':
        '{email} के लिए Google और Email & Password दोनों जोड़ें ताकि हमेशा वही प्रोफ़ाइल और UID खुले।',
    'profile.googleSignIn': 'Google साइन-इन',
    'profile.emailPassword': 'ईमेल और पासवर्ड',
    'profile.connected': 'जुड़ा हुआ',
    'profile.notLinkedYet': 'अभी नहीं जुड़ा',
    'profile.link': 'जोड़ें',
    'profile.close': 'बंद करें',
    'profile.setPasswordLabel': 'पासवर्ड बनाएं (कम से कम 6 अक्षर)',
    'profile.saveLinkPassword': 'पासवर्ड सहेजें और जोड़ें',
    'profile.passwordMinError': 'कम से कम 6 अक्षरों का पासवर्ड डालें।',
    'profile.googleLinked': 'Google आपके मौजूदा खाते और UID से जुड़ गया!',
    'profile.emailLinked':
        'ईमेल और पासवर्ड आपके मौजूदा UID से जुड़ गया!',
    'profile.signOut': 'साइन आउट',
    'profile.signOutSub': '{email} से लॉग आउट करें',
    'profile.signOutDialogTitle': 'साइन आउट करें?',
    'profile.signOutDialogBody':
        'आपके नोट्स, प्रगति और टेस्ट इतिहास Cloud Firestore में सुरक्षित रहेंगे।',
    'profile.signOutDeferred':
        'इस प्रीव्यू APK में लॉगिन स्थगित है। साइन आउट के लिए बाद में Firebase जोड़ें।',
    'profile.completeTitle': 'अपनी प्रोफ़ाइल पूरी करें',
    'profile.completeBody':
        'स्वागत है, {name}! निजी और ग्रुप चैट खोलने के लिए अपना फ़ोन नंबर और कक्षा जोड़ें।',
    'profile.completeAction': 'प्रोफ़ाइल पूरी करें',
    'profile.later': 'बाद में',

    // Edit Profile
    'edit.title': 'प्रोफ़ाइल संपादित करें',
    'edit.fullName': 'पूरा नाम *',
    'edit.fullNameError': 'कृपया अपना पूरा नाम लिखें।',
    'edit.phone': 'फ़ोन नंबर * (निजी)',
    'edit.phoneError': 'सही 10–15 अंकों का फ़ोन नंबर दर्ज करें।',
    'edit.class': 'कक्षा *',
    'edit.trackLabel': 'कक्षा / परीक्षा ट्रैक *',
    'edit.fullNameHint': 'अपना पूरा नाम लिखें',
    'edit.board': 'बोर्ड *',
    'edit.stream': 'स्ट्रीम / संकाय',
    'edit.school': 'स्कूल (वैकल्पिक)',
    'edit.city': 'शहर (वैकल्पिक)',
    'edit.goal': 'पढ़ाई का लक्ष्य',
    'edit.goalHint': 'वैकल्पिक प्रेरक लक्ष्य',
    'edit.saveChanges': 'बदलाव सहेजें',
    'edit.savedMsg': 'प्रोफ़ाइल और निर्देशिका सहेजी गई।',
    'edit.saveError': 'प्रोफ़ाइल अपडेट नहीं हो सकी।',
    'track.changeTitle': 'कक्षा / ट्रैक बदलें',
    'track.changeShort': 'बदलें',
    'track.changeSubtitle':
        'आपकी पढ़ाई टैब तुरंत बदल जाएगी। चैट्स और Leaderboard सभी के लिए साझा रहेंगे।',
    'track.setupSubtitle':
        'अपनी कक्षा या परीक्षा ट्रैक चुनें ताकि पढ़ाई अनुभाग उसी के अनुसार दिखे।',

    // Common actions
    'common.cancel': 'रद्द करें',
    'common.delete': 'हटाएं',
    'common.all': 'सभी',
    'common.back': 'वापस',
    'common.roleStudent': 'विद्यार्थी',
    'common.roleAdmin': 'एडमिन',
    'common.statusActive': 'सक्रिय',

    // Study
    'study.title': 'पढ़ाई',
    'study.subtitle': 'विषय, अध्याय प्रगति और आपके निजी नोट्स।',
    'study.notes': 'नोट्स',
    'study.interactiveLabs': 'इंटरैक्टिव लैब्स',
    'study.interactiveLabsSub': 'सिमुलेशन और चरण-दर-चरण व्युत्पत्तियाँ',
    'study.cuetTestsSub': 'GAT सहित 7 विषय · 60 मिनट के मॉक टेस्ट',
    'study.class12Tests': 'कक्षा 12 टेस्ट',
    'study.class12TestsSub': '6 विषय · 60 मिनट के मॉक टेस्ट',
    'study.subjectsProgress': 'विषय और प्रगति',
    'study.chaptersCompleted': '{total} में से {done} अध्याय पूरे',

    // CUET JSON Uploader
    'cuet.importJson': 'JSON जोड़ें',
    'cuet.uploadFolder': 'फ़ोल्डर / बैच JSON अपलोड',
    'cuet.uploadFolderShort': 'फ़ोल्डर अपलोड',
    'cuet.selectFolder': 'फ़ोल्डर चुनें',
    'cuet.selectMultipleFiles': 'कई JSON फ़ाइलें चुनें',
    'cuet.folderSubtitle':
        'परीक्षा, विषय और फ़ोल्डर अपने-आप पहचानता है। अमान्य फ़ाइलें बिना बाकी अपलोड रोके छोड़ दी जाती हैं।',
    'cuet.uploadBatchButton': '{count} सही फ़ाइलें अपलोड करें',
    'cuet.importTitle': 'CUET JSON बैच अपलोड करें',
    'cuet.appendTitle': 'मौजूदा सेट में प्रश्न जोड़ें',
    'cuet.importSub':
        'सुरक्षित अपलोड: पुराने टेस्ट और प्रश्न कभी नहीं हटेंगे या ओवरराइट होंगे।',
    'cuet.modeFile': 'फ़ाइल',
    'cuet.modePaste': 'पेस्ट',
    'cuet.modeUrl': 'URL',
    'cuet.dropZoneHint': 'JSON फ़ाइल यहाँ ड्रैग एंड ड्रॉप करें या नीचे से चुनें',
    'cuet.dropZoneMobileHint': 'नीचे बटन से अपनी .json फ़ाइल चुनें',
    'cuet.dropZoneActive': 'प्रीव्यू देखने के लिए .json फ़ाइल यहाँ छोड़ें',
    'cuet.selectJsonFile': 'JSON फ़ाइल चुनें',
    'cuet.changeJsonFile': 'दूसरी फ़ाइल चुनें',
    'cuet.addAsNewTest': 'नए टेस्ट के रूप में जोड़ें',
    'cuet.appendToExisting': 'मौजूदा टेस्ट में जोड़ें',
    'cuet.questionsReady': '{count} प्रश्न तैयार',
    'cuet.questionsDetected': '{count} प्रश्न मिले — {target}',
    'cuet.validatePreview': 'जाँचें और प्रीव्यू देखें',
    'cuet.uploading': 'अपलोड हो रहा है...',
    'cuet.saveNewSet': 'नए टेस्ट के रूप में जोड़ें',
    'cuet.saveAppend': 'मौजूदा टेस्ट में जोड़ें',
    'cuet.dropInvalidType': 'केवल .json फ़ाइलें ही समर्थित हैं।',
    'cuet.uploadedNewToast': '{title} सहेजा गया ({count} प्रश्न अपलोड हुए)।',
    'cuet.uploadedAppendToast':
        '+{added} नए प्रश्न जोड़े गए (कुल {total} प्रश्न)।',

    // Notes
    'notes.title': 'नोट्स',
    'notes.newNote': 'नया नोट',
    'notes.editNote': 'नोट संपादित करें',
    'notes.subject': 'विषय',
    'notes.titleLabel': 'शीर्षक',
    'notes.titleHint': 'घूर्णी गति के प्रमुख सूत्र',
    'notes.contentLabel': 'नोट सामग्री',
    'notes.contentHint': 'सारांश, प्रमाण या रिमाइंडर लिखें...',
    'notes.saveNote': 'नोट सहेजें',
    'notes.updateNote': 'नोट अपडेट करें',
    'notes.validationError': 'कृपया शीर्षक और सामग्री दोनों लिखें।',
    'notes.saveFailed': 'नोट सहेजा नहीं जा सका।',
    'notes.deleteTitle': 'नोट हटाएं?',
    'notes.deleteBody': 'क्या "{title}" को सहेजे गए नोट्स से हटाना है?',
    'notes.deletedToast': 'नोट हटाया गया।',
    'notes.emptyTitle': 'अभी कोई नोट नहीं है',
    'notes.emptyBody':
        'सीधे Cloud Firestore में रिवीज़न नोट्स सहेजने के लिए "नया नोट" दबाएं।',
    'notes.markDone': 'पूर्ण करें (+10 अंक)',
    'notes.completed': 'पूर्ण (+10)',
    'notes.bonusToast': 'Leaderboard के लिए +10 बोनस अंक जुड़ गए!',

    // Interactive Labs / Simulations
    'sim.title': 'इंटरैक्टिव लैब्स',
    'sim.filterAll': 'सभी',
    'sim.filterPhet': 'लैब व PhET',
    'sim.filterDerivations': 'व्युत्पत्तियाँ',
    'sim.classLabel9': '9वीं',
    'sim.classLabel10': '10वीं',
    'sim.classLabel11': '11वीं',
    'sim.classLabel12': '12वीं',
    'sim.comingSoonTitle': 'कक्षा {level} {subject}',
    'sim.comingSoonBody':
        'कक्षा {level} के इंटरैक्टिव लैब्स जल्द आ रहे हैं।',
    'sim.exploreClass12': 'कक्षा 12 देखें',
    'sim.empty': 'इस अनुभाग में अभी कोई लैब उपलब्ध नहीं है।',
    'sim.loadError': 'अभी लैब्स लोड नहीं हो सकीं।',
    'sim.offlineToast':
        'ऑफ़लाइन मोड सक्रिय — नीचे इंटरैक्टिव दृश्य लैब तैयार है।',
    'sim.offlineBanner': 'ऑफ़लाइन होने पर इंटरैक्टिव दृश्य लैब दिखाई जा रही है।',
    'sim.browser': 'ब्राउज़र',
    'sim.browserOpenTooltip': 'ब्राउज़र में खोलें',
    'sim.browserFail': 'बाहरी ब्राउज़र नहीं खुल सका।',
    'sim.openLiveTooltip': 'लाइव सिमुलेशन खोलें',
    'sim.openLabTooltip': 'इंटरैक्टिव लैब देखें',
    'sim.keyRelation': 'मुख्य सूत्र',
    'sim.stepGuide': 'चरण-दर-चरण मार्गदर्शिका',
    'sim.showAll': 'सभी देखें',
    'sim.stepper': 'स्टेपर',
    'sim.stepOf': 'चरण {current} / {total}',
    'sim.previous': 'पिछला',
    'sim.nextStep': 'अगला चरण',
    'sim.restart': 'फिर से शुरू',

    // Subjects (names & taglines)
    'subject.physics.name': 'भौतिकी',
    'subject.physics.tagline': 'यांत्रिकी, प्रकाशिकी और विद्युत-चुंबकत्व',
    'subject.chemistry.name': 'रसायन विज्ञान',
    'subject.chemistry.tagline': 'भौतिक, कार्बनिक और अकार्बनिक आधार',
    'subject.mathematics.name': 'गणित',
    'subject.mathematics.short': 'गणित',
    'subject.mathematics.tagline': 'कलन, बीजगणित, सदिश और प्रायिकता',
    'subject.biology.name': 'जीव विज्ञान',
    'subject.biology.tagline': 'कोशिका, आनुवंशिकी और मानव शरीरक्रिया',
    'subject.hindi.name': 'हिन्दी',
    'subject.hindi.tagline': 'साहित्य, व्याकरण और रचना',
    'subject.english.name': 'English',
    'subject.english.tagline': 'साहित्य, व्याकरण और लेखन कौशल',

    // Subject detail
    'subjectDetail.claimedTitle': 'अध्याय +100 अंक प्राप्त',
    'subjectDetail.timerTitle': 'सक्रिय अध्ययन टाइमर ({secs}/{target}s)',
    'subjectDetail.claimedSub': 'सत्यापित · इस अध्याय के अंक मिल चुके हैं।',
    'subjectDetail.readySub': 'अध्ययन लक्ष्य पूरा हुआ! अपने अंक प्राप्त करें।',
    'subjectDetail.waitingSub':
        '+100 अंक पाने के लिए कम से कम {secs} सेकंड सक्रिय पढ़ें।',
    'subjectDetail.claimedBtn': 'प्राप्त',
    'subjectDetail.chaptersDoneLabel': 'पूर्ण अध्याय',
    'subjectDetail.chaptersRatio': '{done} / {total} अध्याय',
    'subjectDetail.topicLabel': 'वर्तमान अध्याय या विषय',
    'subjectDetail.saveProgress': 'प्रगति सहेजें',
    'subjectDetail.progressSaved': '{subject} की प्रगति सहेजी गई।',
    'subjectDetail.saveError': 'प्रगति सहेजी नहीं जा सकी।',
    'subjectDetail.coreAreas': 'मुख्य पाठ्यक्रम क्षेत्र',
    'subjectDetail.selectedChapter': 'चुना गया अध्याय: {area}',
    'subjectDetail.resources': 'विषय संसाधन',
    'subjectDetail.noResources': 'अभी {subject} के संसाधन अपलोड नहीं हुए हैं।',
    'subjectDetail.claimedToast':
        'Leaderboard के लिए +100 अध्याय अंक जुड़ गए!',
    'subjectDetail.alreadyClaimedToast': 'इस अध्याय के अंक पहले ही मिल चुके हैं।',
    'subjectDetail.minReadToast':
        '+100 अंक के लिए कम से कम {secs} सेकंड सक्रिय पढ़ें।',

    // Avatar picker sheet (preset labels stay unchanged)
    'avatar.title': 'अपना अवतार चुनें',
    'avatar.subtitle': 'बिल्ट-इन अवतार में क्लाउड स्टोरेज खर्च नहीं होता।',
    'avatar.catAll': 'सभी',
    'avatar.catBoy': 'लड़का',
    'avatar.catGirl': 'लड़की',
    'avatar.catNeutral': 'सामान्य',
    'avatar.uploadGallery': 'गैलरी से अपलोड करें (1:1 · WebP)',
    'avatar.uploadHint':
        'डिवाइस पर अपने आप 256×256 px (~15–40 KB) में कंप्रेस होता है।',
    'avatar.saving': '{label} सहेजा जा रहा है...',
    'avatar.updated': 'अवतार {label} में बदल गया (ऑफ़लाइन तैयार!)।',
    'avatar.updateError': 'अवतार अपडेट नहीं हो सका।',
    'avatar.galleryNeedsAuth': 'गैलरी अपलोड के लिए Firebase लॉगिन आवश्यक है।',
    'avatar.processing': 'फ़ोटो चुना, क्रॉप और कंप्रेस हो रहा है...',
    'avatar.syncing': 'प्रोफ़ाइल सिंक हो रही है...',
    'avatar.photoUploaded': 'फ़ोटो अपलोड हुआ ({size}, 256×256 WebP)।',
    'avatar.uploadFailed': 'अपलोड असफल रहा।',

    // AI Settings & Update banner
    'ai.settingsTitle': 'AARTAV AI सेटिंग्स',
    'ai.saveSettings': 'सेटिंग्स सहेजें',
    'update.openSettings': 'सेटिंग्स खोलें',
    'update.newAvailable': 'नया अपडेट उपलब्ध है',
    'update.requiredAvailable': 'आवश्यक अपडेट उपलब्ध है',
    'update.downloading': 'डाउनलोड हो रहा है {size}...',
    'update.downloadingShort': 'डाउनलोड हो रहा है...',
    'update.verifying': 'जाँच हो रही है...',
    'update.verifyingLong': 'सुरक्षा चेकसम की जाँच हो रही है...',
    'update.connecting': 'रिलीज़ सर्वर से जुड़ रहे हैं...',
    'update.updateNow': 'अभी अपडेट करें',
    'update.retry': 'फिर से प्रयास करें',
    'update.install': 'इंस्टॉल करें',
    'update.hint':
        'आपका डेटा सुरक्षित रहेगा। इंस्टॉल की पुष्टि के लिए Android एक बार टैप माँगेगा।',
    'update.permissionNeeded':
        'AARTAV के लिए "Install unknown apps" की अनुमति दें, फिर इंस्टॉल दबाएं।',
    'update.launchingInstaller':
        'Android इंस्टॉलर खुल रहा है — डेटा सुरक्षित रखने के लिए अपडेट दबाएं।',
    'update.confirmInstaller':
        'अपडेट पूरा करने के लिए Android इंस्टॉलर में एक बार पुष्टि करें।',
    'update.checksumMismatch':
        'सुरक्षा चेकसम मेल नहीं खाया। कृपया दोबारा डाउनलोड करें।',
    'update.timeout': 'कनेक्शन का समय समाप्त हो गया। कृपया पुनः प्रयास करें।',
    'update.offline': 'इंटरनेट कनेक्शन नहीं है। कृपया जुड़कर पुनः प्रयास करें।',
    'update.downloadFailed': 'अभी अपडेट डाउनलोड नहीं हो सका। कृपया पुनः प्रयास करें।',
    'update.checkRowTitle': 'अपडेट जांचें',
    'update.checkRowSub': 'नवीनतम AARTAV रिलीज़ बिल्ड प्राप्त करें',
    'update.checking': 'अपडेट की जाँच हो रही है...',
    'update.upToDate': 'आप नवीनतम संस्करण ({version}) पर हैं।',
    'update.checkFailed': 'अभी अपडेट की जाँच नहीं हो सकी।',
    'update.availableToast': 'अपडेट {version} होम स्क्रीन पर तैयार है!',
  };

  /// Safe translation lookup: never returns raw keys, enum names, JSON, or "null".
  static String lookup(
    String localeCode,
    String key,
    String fallback, {
    Map<String, String>? params,
  }) {
    final isHi = localeCode == 'hi';
    final memo = isHi ? _memoHi : _memoEn;
    var result = memo[key];
    if (result == null) {
      final table = isHi ? _hi : _en;
      final raw = table[key] ?? _en[key];
      final sanitized = _sanitize(raw, key);
      if (sanitized != null) {
        memo[key] = sanitized;
        result = sanitized;
      } else {
        result = _sanitize(fallback, key) ?? '';
      }
    }

    if (params != null && params.isNotEmpty) {
      params.forEach((name, value) {
        final safeVal = (value == 'null') ? '' : value;
        result = result!.replaceAll('{$name}', safeVal);
      });
    }
    return result!;
  }

  static String? _sanitize(String? candidate, String rawKey) {
    if (candidate == null) return null;
    final trimmed = candidate.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.toLowerCase() == 'null') return null;
    if (trimmed == rawKey) return null;
    // Block accidental JSON payloads
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      return null;
    }
    // Block raw dotted localization keys or Dart enum-style strings
    if (_rawKeyRegex.hasMatch(trimmed)) {
      return null;
    }
    return trimmed;
  }

  static String subjectName(String id, String localeCode, String fallback) {
    final normalized = id == 'math' ? 'mathematics' : id.toLowerCase();
    return lookup(localeCode, 'subject.$normalized.name', fallback);
  }

  static String subjectShort(String id, String localeCode, String fallback) {
    final normalized = id == 'math' ? 'mathematics' : id.toLowerCase();
    if (normalized == 'mathematics') {
      return lookup(localeCode, 'subject.mathematics.short', fallback);
    }
    return lookup(localeCode, 'subject.$normalized.name', fallback);
  }

  static String subjectTagline(String id, String localeCode, String fallback) {
    final normalized = id == 'math' ? 'mathematics' : id.toLowerCase();
    return lookup(localeCode, 'subject.$normalized.tagline', fallback);
  }

  /// Localized title for PhET / visual lab / derivation items.
  /// Math formulas (`item.formula`), units, exponents, matrices & determinants
  /// are NEVER passed through this helper and remain verbatim.
  static String simulationTitle(SimulationItem item, String localeCode) {
    if (localeCode == 'hi') {
      final hi = SimulationStringsHi.byId[item.id]?.title;
      if (hi != null && hi.trim().isNotEmpty) return hi;
    }
    return item.title;
  }

  static String simulationSubtitle(SimulationItem item, String localeCode) {
    if (localeCode == 'hi') {
      final hi = SimulationStringsHi.byId[item.id]?.subtitle;
      if (hi != null && hi.trim().isNotEmpty) return hi;
    }
    return item.subtitle;
  }
}
