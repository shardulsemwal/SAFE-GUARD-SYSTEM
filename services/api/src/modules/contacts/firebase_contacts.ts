import { createHash } from 'node:crypto';
import { FieldPath, FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { ContactConflict } from './contacts.js';
import type { Contact, ContactStore } from './contacts.js';

const db = getFirestore();
const digest = (s: string) => createHash('sha256').update(s).digest('hex');
const contacts = (uid: string) => db.collection('users').doc(uid).collection('contacts');
const emailIndex = (uid: string, email: string) =>
  db.collection('users').doc(uid).collection('contactEmailIndex').doc(digest(email));
const requestIndex = (uid: string, key: string) =>
  db.collection('users').doc(uid).collection('contactCreateRequests').doc(digest(key));

function present(id: string, value: FirebaseFirestore.DocumentData): Contact {
  const iso = (t: unknown) => (t instanceof Timestamp ? t.toDate().toISOString() : '');
  return {
    id,
    name: value.name as string,
    relationship: value.relationship as string,
    email: value.email as string,
    phoneE164: (value.phoneE164 as string | null) ?? null,
    consentStatus: value.consentStatus as Contact['consentStatus'],
    emailReachabilityStatus: value.emailReachabilityStatus as Contact['emailReachabilityStatus'],
    guardianUid: (value.guardianUid as string | null) ?? null,
    locationSharingConsent: value.locationSharingConsent === true,
    channelPreferences: {
      email: value.channelPreferences?.email === true,
      androidPush: value.channelPreferences?.androidPush === true,
    },
    createdAt: iso(value.createdAt),
    updatedAt: iso(value.updatedAt),
  };
}
function ensureNoExistingGrant(data: FirebaseFirestore.DocumentData) {
  // A later revocation workflow must revoke grants before removing a consented contact.
  if (
    data.consentStatus === 'consented' ||
    data.guardianUid != null ||
    data.locationSharingConsent === true
  )
    throw new ContactConflict('CONTACT_REVOKE_REQUIRED');
}
async function sharedPhone(uid: string, phone: string | null, excludeId: string): Promise<boolean> {
  if (!phone) return false;
  const results = await contacts(uid).where('phoneE164', '==', phone).limit(2).get();
  return results.docs.some((doc) => doc.id !== excludeId);
}

export const contactStore: ContactStore = {
  async create(uid, key, input) {
    const contact = contacts(uid).doc();
    const index = emailIndex(uid, input.email);
    const request = requestIndex(uid, key);
    const requestHash = digest(JSON.stringify(input));
    const result = await db.runTransaction(async (transaction) => {
      const [prior, duplicate] = await Promise.all([
        transaction.get(request),
        transaction.get(index),
      ]);
      if (prior.exists) {
        if (prior.get('requestHash') !== requestHash)
          throw new ContactConflict('IDEMPOTENCY_KEY_REUSED');
        const id = prior.get('contactId') as string;
        const existing = await transaction.get(contacts(uid).doc(id));
        if (!existing.exists) throw new ContactConflict('IDEMPOTENCY_KEY_REUSED');
        return { id, replay: true };
      }
      if (duplicate.exists) throw new ContactConflict('DUPLICATE_EMAIL');
      transaction.create(index, { contactId: contact.id });
      transaction.create(request, {
        contactId: contact.id,
        requestHash,
        createdAt: FieldValue.serverTimestamp(),
      });
      transaction.create(contact, {
        ...input,
        ownerUid: uid,
        consentStatus: 'pending',
        emailReachabilityStatus: 'unverified',
        guardianUid: null,
        locationSharingConsent: false,
        channelPreferences: { email: false, androidPush: false },
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        revokedAt: null,
      });
      return { id: contact.id, replay: false };
    });
    const saved = await contacts(uid).doc(result.id).get();
    if (!saved.exists) throw new ContactConflict('IDEMPOTENCY_KEY_REUSED');
    const data = present(saved.id, saved.data()!);
    return {
      contact: data,
      replay: result.replay,
      sharedPhone: await sharedPhone(uid, data.phoneE164, data.id),
    };
  },
  async list(uid, pageSize, cursor) {
    let query = contacts(uid)
      .orderBy(FieldPath.documentId())
      .limit(pageSize + 1);
    if (cursor) query = query.startAfter(cursor);
    const result = await query.get();
    const page = result.docs.slice(0, pageSize);
    return {
      contacts: page.map((doc) => present(doc.id, doc.data())),
      nextPageToken: result.docs.length > pageSize ? page[page.length - 1]!.id : null,
    };
  },
  async get(uid, id) {
    const doc = await contacts(uid).doc(id).get();
    return doc.exists ? present(id, doc.data()!) : null;
  },
  async update(uid, id, changes) {
    const ref = contacts(uid).doc(id);
    const exists = await db.runTransaction(async (transaction) => {
      const doc = await transaction.get(ref);
      if (!doc.exists) return false;
      const previous = doc.data()!;
      if (changes.email !== undefined && changes.email !== previous.email) {
        ensureNoExistingGrant(previous);
        const nextIndex = emailIndex(uid, changes.email);
        if ((await transaction.get(nextIndex)).exists) throw new ContactConflict('DUPLICATE_EMAIL');
        transaction.delete(emailIndex(uid, previous.email as string));
        transaction.create(nextIndex, { contactId: id });
        transaction.update(ref, {
          ...changes,
          consentStatus: 'pending',
          emailReachabilityStatus: 'unverified',
          guardianUid: null,
          locationSharingConsent: false,
          channelPreferences: { email: false, androidPush: false },
          updatedAt: FieldValue.serverTimestamp(),
        });
      } else transaction.update(ref, { ...changes, updatedAt: FieldValue.serverTimestamp() });
      return true;
    });
    if (!exists) return null;
    const doc = await ref.get();
    if (!doc.exists) return null;
    const data = present(id, doc.data()!);
    return { contact: data, sharedPhone: await sharedPhone(uid, data.phoneE164, id) };
  },
  async delete(uid, id) {
    const ref = contacts(uid).doc(id);
    return db.runTransaction(async (transaction) => {
      const doc = await transaction.get(ref);
      if (!doc.exists) return false;
      ensureNoExistingGrant(doc.data()!);
      transaction.delete(emailIndex(uid, doc.get('email') as string));
      transaction.delete(ref);
      return true;
    });
  },
};
