/**
 * AARTAV Shared Gemini API Proxy (Firebase Cloud Functions v2)
 *
 * Keeps your shared GEMINI_API_KEY strictly server-side in Google Cloud Secret
 * Manager so the key is NEVER embedded in the client APK or committed to git.
 *
 * Setup (requires Blaze plan for outbound calls):
 *   1. Copy into your Firebase Functions directory (e.g. index.js) with
 *      dependencies: firebase-admin, firebase-functions
 *   2. firebase functions:secrets:set GEMINI_API_KEY
 *   3. firebase deploy --only functions:aartavAi --project=planning-with-ai-a815d
 *   4. Pass the deployed HTTPS URL to Flutter:
 *      --dart-define=NTPS_AI_ENDPOINT=https://<region>-planning-with-ai-a815d.cloudfunctions.net/aartavAi
 */

const { onRequest } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');
const admin = require('firebase-admin');

if (!admin.apps.length) {
  admin.initializeApp();
}

const GEMINI_API_KEY = defineSecret('GEMINI_API_KEY');
const DAILY_LIMIT = Number(process.env.AI_DAILY_LIMIT || 10);
const MAX_PROMPT_CHARS = 500;
const MAX_CONTEXT_CHARS = 500;
const MAX_OUTPUT_TOKENS = 450;
const GEMINI_MODEL = process.env.GEMINI_MODEL || 'gemini-4-hydrogen';

function todayUtcKey() {
  const now = new Date();
  const y = now.getUTCFullYear();
  const m = String(now.getUTCMonth() + 1).padStart(2, '0');
  const d = String(now.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function extractText(payload) {
  if (!payload || typeof payload !== 'object') return '';
  if (typeof payload.output_text === 'string' && payload.output_text.trim()) {
    return payload.output_text.trim();
  }
  if (Array.isArray(payload.steps)) {
    for (let i = payload.steps.length - 1; i >= 0; i--) {
      const step = payload.steps[i];
      if (step && step.type === 'model_output' && Array.isArray(step.content)) {
        const joined = step.content
          .filter((item) => item && item.type === 'text' && typeof item.text === 'string')
          .map((item) => item.text)
          .join('')
          .trim();
        if (joined) return joined;
      }
    }
  }
  return '';
}

exports.aartavAi = onRequest(
  {
    region: 'asia-south1',
    cors: true,
    secrets: [GEMINI_API_KEY],
    timeoutSeconds: 30,
  },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method not allowed' });
      return;
    }

    // 1. Verify Firebase Auth ID token
    const authHeader = req.get('Authorization') || '';
    if (!authHeader.startsWith('Bearer ')) {
      res.status(401).json({ error: 'Missing Firebase Auth token' });
      return;
    }
    let decoded;
    try {
      decoded = await admin.auth().verifyIdToken(authHeader.slice(7).trim());
    } catch {
      res.status(401).json({ error: 'Invalid or expired Firebase Auth token' });
      return;
    }

    const uid = decoded.uid;
    const rawPrompt = String(req.body?.prompt || '').trim();
    if (!rawPrompt) {
      res.status(400).json({ error: 'Prompt is required' });
      return;
    }

    const prompt = rawPrompt.slice(0, MAX_PROMPT_CHARS);
    const subject = String(req.body?.subject || 'General').slice(0, 48);
    const context = String(req.body?.context || '').slice(0, MAX_CONTEXT_CHARS);

    // 2. Enforce strict server-side per-user daily UTC quota in Firestore
    const dateKey = todayUtcKey();
    const quotaRef = admin
      .firestore()
      .collection('users')
      .doc(uid)
      .collection('aiQuota')
      .doc(dateKey);

    let used = 0;
    try {
      used = await admin.firestore().runTransaction(async (tx) => {
        const snap = await tx.get(quotaRef);
        const current = snap.exists ? Number(snap.data()?.count || 0) : 0;
        const limit = snap.exists ? Number(snap.data()?.limit || DAILY_LIMIT) : DAILY_LIMIT;
        if (current >= limit) {
          throw new Error('QUOTA_EXCEEDED');
        }
        const next = current + 1;
        tx.set(
          quotaRef,
          {
            dateKey,
            count: next,
            limit,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        return next;
      });
    } catch (err) {
      if (err && err.message === 'QUOTA_EXCEEDED') {
        res.status(429).json({
          error: 'Daily shared AI quota reached. Wait until UTC midnight reset or use your own Gemini API key (BYOK).',
        });
        return;
      }
      res.status(500).json({ error: 'Failed to verify AI quota' });
      return;
    }

    // 3. Call Gemini Interactions API using Secret Manager key
    const systemInstruction =
      `You are AARTAV AI, a concise study companion (English, Hindi, or Hinglish). ` +
      `Active subject: ${subject}.` +
      (context ? `\nRecent context:\n${context}` : '');

    try {
      const apiRes = await fetch('https://generativelanguage.googleapis.com/v1/interactions', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': GEMINI_API_KEY.value(),
        },
        body: JSON.stringify({
          model: GEMINI_MODEL,
          system_instruction: systemInstruction,
          input: prompt,
          generation_config: {
            max_output_tokens: MAX_OUTPUT_TOKENS,
          },
          stream: false,
          store: false,
        }),
      });

      if (!apiRes.ok) {
        const status = apiRes.status;
        res.status(status === 429 ? 429 : 502).json({
          error: status === 429
            ? 'Shared Gemini rate limit reached temporarily. Retry shortly or add your BYOK key.'
            : `Upstream Gemini error (HTTP ${status}).`,
        });
        return;
      }

      const payload = await apiRes.json();
      const reply = extractText(payload);
      if (!reply) {
        res.status(502).json({ error: 'Empty response from Gemini.' });
        return;
      }

      res.status(200).json({ reply, used, limit: DAILY_LIMIT, dateKey });
    } catch {
      res.status(502).json({ error: 'Unable to reach Gemini API right now.' });
    }
  }
);
