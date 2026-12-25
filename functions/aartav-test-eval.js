/**
 * AARTAV Backend-Only Test Execution & Anti-Cheat (Firebase Cloud Functions v2)
 *
 * Strictly keeps ALL answer keys (`answerKeys`), explanations, scoring formulas,
 * and integrity checks on the backend — NEVER exposed to the Flutter APK.
 *
 * Firestore layout:
 *   subjects/{subjectId}/tests/{testId}                 (public test metadata; isActive, questionCount)
 *   subjects/{subjectId}/tests/{testId}/questions/{qid} (sanitized prompt + options; NO correctIndex!)
 *   subjects/{subjectId}/tests/{testId}/answerKeys/{qid}(Admin SDK ONLY; rules deny client read/write)
 *   users/{uid}/testAttempts/{attemptId}                (Admin SDK ONLY write; immutable once submitted)
 *
 * Endpoints (all require `Authorization: Bearer <Firebase ID Token>`):
 *   POST /startTestAttempt  -> { subjectId, testId }
 *   POST /submitTestAttempt -> { attemptId, subjectId, testId, responses }
 *
 * Deploy:
 *   1. Copy into your Firebase Functions directory (deps: firebase-admin, firebase-functions)
 *   2. firebase deploy --only functions:startTestAttempt,functions:submitTestAttempt --project=planning-with-ai-a815d
 *   3. Pass the base URL to Flutter:
 *      --dart-define=NTPS_TEST_ENDPOINT=https://asia-south1-planning-with-ai-a815d.cloudfunctions.net
 */

const { onRequest } = require('firebase-functions/v2/https');
const admin = require('firebase-admin');
const crypto = require('crypto');

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();
const GRACE_SECONDS = 120; // Allow minor network latency on auto-submit at timer end
const POINTS_PER_CORRECT = 5;

async function verifyAuth(req, res) {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method not allowed' });
    return null;
  }
  const authHeader = req.get('Authorization') || '';
  if (!authHeader.startsWith('Bearer ')) {
    res.status(401).json({ error: 'Authentication required' });
    return null;
  }
  try {
    return await admin.auth().verifyIdToken(authHeader.slice(7).trim());
  } catch {
    res.status(401).json({ error: 'Invalid or expired session' });
    return null;
  }
}

function testRefFor(subjectId, testId) {
  return db.collection('subjects').doc(subjectId).collection('tests').doc(testId);
}

/**
 * Starts a unique server-tracked test attempt and returns sanitized questions
 * (strictly stripping answer keys and explanations).
 */
exports.startTestAttempt = onRequest(
  { region: 'asia-south1', cors: true, timeoutSeconds: 20 },
  async (req, res) => {
    const decoded = await verifyAuth(req, res);
    if (!decoded) return;

    const uid = decoded.uid;
    const subjectId = String(req.body?.subjectId || '').trim();
    const testId = String(req.body?.testId || '').trim();
    if (!subjectId || !testId) {
      res.status(400).json({ error: 'Missing test reference' });
      return;
    }

    try {
      const tRef = testRefFor(subjectId, testId);
      const [testSnap, qSnap] = await Promise.all([
        tRef.get(),
        tRef.collection('questions').get(),
      ]);

      if (!testSnap.exists || testSnap.data()?.isActive !== true) {
        res.status(404).json({ error: 'This test is not currently available' });
        return;
      }

      const testData = testSnap.data();
      const questions = qSnap.docs
        .map((doc) => {
          const d = doc.data() || {};
          return {
            id: doc.id,
            prompt: String(d.prompt || ''),
            options: Array.isArray(d.options) ? d.options.map((o) => String(o)) : [],
            order: typeof d.order === 'number' ? d.order : 0,
          };
        })
        .sort((a, b) => a.order - b.order)
        .map(({ id, prompt, options }) => ({ id, prompt, options }));

      if (questions.length === 0) {
        res.status(409).json({ error: 'Questions are not ready yet' });
        return;
      }

      const declaredCount = Number(testData.questionCount || questions.length);
      if (declaredCount !== questions.length) {
        res.status(409).json({ error: 'Test configuration is being updated' });
        return;
      }

      const attemptId = `att_${Date.now()}_${crypto.randomBytes(6).toString('hex')}`;
      const attemptRef = db
        .collection('users')
        .doc(uid)
        .collection('testAttempts')
        .doc(attemptId);

      await attemptRef.set({
        attemptId,
        testId,
        subjectId,
        title: String(testData.title || 'Assessment'),
        status: 'started',
        totalQuestions: questions.length,
        durationMinutes: Number(testData.durationMinutes || 30),
        startedAt: admin.firestore.FieldValue.serverTimestamp(),
        submittedAt: null,
        completedAt: null,
        correctAnswers: 0,
        durationSeconds: 0,
        accuracy: 0,
        pointsAwarded: 0,
        evaluatedByBackend: false,
      });

      res.status(200).json({
        attemptId,
        testId,
        subjectId,
        title: String(testData.title || 'Assessment'),
        durationMinutes: Number(testData.durationMinutes || 30),
        totalQuestions: questions.length,
        questions,
      });
    } catch {
      res.status(500).json({ error: 'Could not start test right now' });
    }
  }
);

/**
 * Evaluates a submitted attempt atomically on the server using protected
 * `answerKeys`, enforces single-submission & server timestamp integrity,
 * and returns only the verified result summary.
 */
exports.submitTestAttempt = onRequest(
  { region: 'asia-south1', cors: true, timeoutSeconds: 25 },
  async (req, res) => {
    const decoded = await verifyAuth(req, res);
    if (!decoded) return;

    const uid = decoded.uid;
    const attemptId = String(req.body?.attemptId || '').trim();
    const subjectId = String(req.body?.subjectId || '').trim();
    const testId = String(req.body?.testId || '').trim();
    const rawResponses = req.body?.responses;

    if (!attemptId || !subjectId || !testId || !rawResponses || typeof rawResponses !== 'object') {
      res.status(400).json({ error: 'Invalid submission payload' });
      return;
    }

    const tRef = testRefFor(subjectId, testId);
    const attemptRef = db
      .collection('users')
      .doc(uid)
      .collection('testAttempts')
      .doc(attemptId);
    const pointEventRef = db
      .collection('users')
      .doc(uid)
      .collection('pointEvents')
      .doc(`test_${attemptId}`);

    try {
      const [testSnap, keysSnap, qSnap] = await Promise.all([
        tRef.get(),
        tRef.collection('answerKeys').get(),
        tRef.collection('questions').get(),
      ]);

      if (!testSnap.exists || testSnap.data()?.isActive !== true) {
        res.status(409).json({ error: 'This test is no longer active' });
        return;
      }

      const validOptionCounts = new Map();
      for (const doc of qSnap.docs) {
        const opts = doc.data()?.options;
        validOptionCounts.set(doc.id, Array.isArray(opts) ? opts.length : 0);
      }

      const answerMap = new Map();
      for (const doc of keysSnap.docs) {
        const idx = doc.data()?.correctIndex;
        if (typeof idx === 'number' && Number.isInteger(idx)) {
          answerMap.set(doc.id, idx);
        }
      }

      const result = await db.runTransaction(async (tx) => {
        const [attemptSnap, eventSnap] = await Promise.all([
          tx.get(attemptRef),
          tx.get(pointEventRef),
        ]);

        if (!attemptSnap.exists) {
          throw new Error('ATTEMPT_NOT_FOUND');
        }
        const attempt = attemptSnap.data() || {};
        if (attempt.testId !== testId || attempt.subjectId !== subjectId) {
          throw new Error('ATTEMPT_MISMATCH');
        }
        if (attempt.status !== 'started' || eventSnap.exists) {
          throw new Error('ALREADY_SUBMITTED');
        }

        const totalQuestions = Number(attempt.totalQuestions || 0);
        if (totalQuestions <= 0 || qSnap.size !== totalQuestions) {
          throw new Error('QUESTION_COUNT_MISMATCH');
        }

        const startedMs = attempt.startedAt?.toMillis?.() ?? 0;
        const nowMs = Date.now();
        if (startedMs <= 0 || nowMs < startedMs) {
          throw new Error('INVALID_TIMESTAMP');
        }
        const elapsedSec = Math.max(0, Math.round((nowMs - startedMs) / 1000));
        const maxAllowedSec = Number(attempt.durationMinutes || 30) * 60 + GRACE_SECONDS;
        if (elapsedSec > maxAllowedSec) {
          throw new Error('TIME_EXPIRED');
        }

        // Strict server-side evaluation (only valid question IDs & option indices)
        let correctAnswers = 0;
        for (const [qId, optCount] of validOptionCounts.entries()) {
          const picked = rawResponses[qId];
          if (typeof picked !== 'number' || !Number.isInteger(picked)) continue;
          if (picked < 0 || picked >= optCount) continue;
          if (answerMap.has(qId) && answerMap.get(qId) === picked) {
            correctAnswers++;
          }
        }

        const accuracy = totalQuestions > 0
          ? Math.round((correctAnswers / totalQuestions) * 1000) / 10
          : 0;
        const pointsAwarded = correctAnswers * POINTS_PER_CORRECT;

        tx.update(attemptRef, {
          status: 'submitted',
          correctAnswers,
          totalQuestions,
          accuracy,
          pointsAwarded,
          durationSeconds: elapsedSec,
          submittedAt: admin.firestore.FieldValue.serverTimestamp(),
          completedAt: admin.firestore.FieldValue.serverTimestamp(),
          evaluatedByBackend: true,
        });

        tx.set(pointEventRef, {
          eventId: `test_${attemptId}`,
          type: 'test_complete',
          points: pointsAwarded,
          activeDwellSeconds: elapsedSec,
          dwellRatio: 1.0,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        const activityRef = db
          .collection('users')
          .doc(uid)
          .collection('activity')
          .doc();
        tx.set(activityRef, {
          type: 'test',
          title: `Completed ${String(attempt.title || 'Assessment')}`,
          subtitle: `Scored ${correctAnswers}/${totalQuestions} (${Math.round(accuracy)}%)`,
          subjectId,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
        });

        return {
          attemptId,
          testId,
          title: String(attempt.title || 'Assessment'),
          correctAnswers,
          totalQuestions,
          accuracy,
          pointsAwarded,
          durationSeconds: elapsedSec,
        };
      });

      res.status(200).json(result);
    } catch (err) {
      const code = err?.message || '';
      if (code === 'ALREADY_SUBMITTED') {
        res.status(409).json({ error: 'This attempt was already submitted' });
        return;
      }
      if (code === 'TIME_EXPIRED') {
        res.status(409).json({ error: 'Time limit expired for this attempt' });
        return;
      }
      if (code === 'ATTEMPT_NOT_FOUND' || code === 'ATTEMPT_MISMATCH') {
        res.status(404).json({ error: 'Test attempt not found' });
        return;
      }
      if (code === 'QUESTION_COUNT_MISMATCH' || code === 'INVALID_TIMESTAMP') {
        res.status(409).json({ error: 'Unable to validate this attempt' });
        return;
      }
      res.status(500).json({ error: 'Could not evaluate test right now' });
    }
  }
);
