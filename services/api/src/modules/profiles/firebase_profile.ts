import { getApps, initializeApp, applicationDefault } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import type { Principal, ProfileStore, TokenVerifier } from './profile.js';

const app =
  getApps()[0] ?? initializeApp({ credential: applicationDefault(), projectId: 'safeguard-f0806' });
const db = getFirestore(app);
export const verifyToken: TokenVerifier = async (token) => {
  const decoded = await getAuth(app).verifyIdToken(token, true);
  return {
    uid: decoded.uid,
    email: decoded.email ?? '',
    email_verified: decoded.email_verified === true,
    ...(typeof decoded.name === 'string' ? { name: decoded.name } : {}),
  };
};
export const profiles: ProfileStore = {
  async get(uid) {
    const doc = await db.collection('users').doc(uid).get();
    return doc.exists ? (doc.data() ?? null) : null;
  },
  async create(principal: Principal) {
    const doc = db.collection('users').doc(principal.uid);
    await db.runTransaction(async (transaction) => {
      const existing = await transaction.get(doc);
      if (!existing.exists)
        transaction.create(doc, {
          uid: principal.uid,
          email: principal.email,
          displayName: (principal.name ?? '').trim().slice(0, 100),
          accountStatus: 'active',
          phoneE164: null,
          phoneVerificationStatus: 'unverified',
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
    });
    return (await doc.get()).data()!;
  },
  async update(uid, changes) {
    const doc = db.collection('users').doc(uid);
    const exists = await db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(doc);
      if (!snapshot.exists) return false;
      const update: Record<string, unknown> = {
        ...changes,
        updatedAt: FieldValue.serverTimestamp(),
      };
      if ('phoneE164' in changes && changes.phoneE164 !== snapshot.get('phoneE164'))
        update.phoneVerificationStatus = 'unverified';
      transaction.update(doc, update);
      return true;
    });
    return exists ? ((await doc.get()).data() ?? null) : null;
  },
};
