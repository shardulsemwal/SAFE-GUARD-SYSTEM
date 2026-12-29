import express from 'express';
import request from 'supertest';
import { describe, expect, it } from 'vitest';
import { contactRouter, ContactConflict } from '../src/modules/contacts/contacts.js';
import type { Contact, ContactInput, ContactStore } from '../src/modules/contacts/contacts.js';

function fixture() {
  const records = new Map<string, Map<string, Contact>>();
  const requests = new Map<string, { payload: string; id: string }>();
  let count = 0;
  const all = (uid: string) => {
    if (!records.has(uid)) records.set(uid, new Map());
    return records.get(uid)!;
  };
  const store: ContactStore = {
    async create(uid, key, input) {
      const requestKey = `${uid}:${key}`;
      const previous = requests.get(requestKey);
      if (previous) {
        if (previous.payload !== JSON.stringify(input) || !all(uid).has(previous.id))
          throw new ContactConflict('IDEMPOTENCY_KEY_REUSED');
        return { contact: all(uid).get(previous.id)!, sharedPhone: false, replay: true };
      }
      if ([...all(uid).values()].some((v) => v.email === input.email))
        throw new ContactConflict('DUPLICATE_EMAIL');
      const sharedPhone =
        input.phoneE164 != null &&
        [...all(uid).values()].some((v) => v.phoneE164 === input.phoneE164);
      const id = `${++count}`.padStart(20, '0');
      const contact: Contact = {
        ...input,
        id,
        consentStatus: 'pending',
        emailReachabilityStatus: 'unverified',
        guardianUid: null,
        locationSharingConsent: false,
        channelPreferences: { email: false, androidPush: false },
        createdAt: '',
        updatedAt: '',
      };
      all(uid).set(id, contact);
      requests.set(requestKey, { id, payload: JSON.stringify(input) });
      return { contact, sharedPhone, replay: false };
    },
    async list(uid) {
      return { contacts: [...all(uid).values()], nextPageToken: null };
    },
    async get(uid, id) {
      return all(uid).get(id) ?? null;
    },
    async update(uid, id, changes: Partial<ContactInput>) {
      const previous = all(uid).get(id);
      if (!previous) return null;
      const contact = { ...previous, ...changes };
      all(uid).set(id, contact);
      return { contact, sharedPhone: false };
    },
    async delete(uid, id) {
      return all(uid).delete(id);
    },
  };
  const app = express();
  app.use(express.json());
  app.use(
    '/api/v1/contacts',
    contactRouter(async (token) => {
      if (token === 'invalid' || token === 'expired') throw Error('invalid');
      return { uid: token, email: 'test@example.test', email_verified: token !== 'unverified' };
    }, store),
  );
  return app;
}
const path = '/api/v1/contacts';
const key = 'a1111111-1111-4111-8111-111111111111';
const body = {
  name: 'Test Person',
  relationship: 'Friend',
  email: 'TEST@example.test',
  phoneE164: '+919876543210',
};

describe('contacts API', () => {
  it('validates and echoes request correlation IDs', async () => {
    const app = fixture();
    const ok = await request(app)
      .get(path)
      .set('Authorization', 'Bearer alice')
      .set('X-Request-Id', 'test-request-1');
    expect(ok.headers['x-request-id']).toBe('test-request-1');
    expect(
      (
        await request(app)
          .get(path)
          .set('Authorization', 'Bearer alice')
          .set('X-Request-Id', 'invalid value')
      ).status,
    ).toBe(422);
  });
  it('rejects missing, invalid, expired and unverified identity', async () => {
    const app = fixture();
    expect((await request(app).get(path)).status).toBe(401);
    for (const token of ['invalid', 'expired'])
      expect((await request(app).get(path).set('Authorization', `Bearer ${token}`)).status).toBe(
        401,
      );
    expect((await request(app).get(path).set('Authorization', 'Bearer unverified')).status).toBe(
      403,
    );
  });
  it('rejects privileged or malformed fields and missing idempotency', async () => {
    const app = fixture();
    for (const payload of [
      { ...body, ownerUid: 'bob' },
      { ...body, consentStatus: 'consented' },
      { ...body, emailReachabilityStatus: 'verified' },
      { ...body, guardianUid: 'bob' },
      { ...body, locationSharingConsent: true },
      { ...body, phoneE164: 'invalid' },
    ]) {
      expect(
        (
          await request(app)
            .post(path)
            .set('Authorization', 'Bearer alice')
            .set('Idempotency-Key', key)
            .send(payload)
        ).status,
      ).toBe(422);
    }
    expect(
      (await request(app).post(path).set('Authorization', 'Bearer alice').send(body)).status,
    ).toBe(422);
  });
  it('normalizes email, replays requests, isolates owners and warns for shared phones', async () => {
    const app = fixture();
    const create = () =>
      request(app)
        .post(path)
        .set('Authorization', 'Bearer alice')
        .set('Idempotency-Key', key)
        .send(body);
    const first = await create();
    expect(first.status).toBe(201);
    expect(first.body.contact.email).toBe('test@example.test');
    expect(first.body.contact.consentStatus).toBe('pending');
    expect(first.body.contact.emailReachabilityStatus).toBe('unverified');
    expect((await create()).body.replay).toBe(true);
    expect(
      (
        await request(app)
          .get(`${path}/${first.body.contact.id}`)
          .set('Authorization', 'Bearer bob')
      ).status,
    ).toBe(404);
    expect(
      (
        await request(app)
          .delete(`${path}/${first.body.contact.id}`)
          .set('Authorization', 'Bearer bob')
      ).status,
    ).toBe(404);
    expect(
      (
        await request(app)
          .post(path)
          .set('Authorization', 'Bearer alice')
          .set('Idempotency-Key', 'b2222222-2222-4222-8222-222222222222')
          .send(body)
      ).status,
    ).toBe(409);
    const shared = await request(app)
      .post(path)
      .set('Authorization', 'Bearer alice')
      .set('Idempotency-Key', 'c3333333-3333-4333-8333-333333333333')
      .send({ ...body, email: 'other@example.test' });
    expect(shared.status).toBe(201);
    expect(shared.body.sharedPhone).toBe(true);
    expect(
      (
        await request(app)
          .patch(`${path}/${first.body.contact.id}`)
          .set('Authorization', 'Bearer alice')
          .send({ name: 'Changed' })
      ).status,
    ).toBe(200);
    expect(
      (
        await request(app)
          .delete(`${path}/${first.body.contact.id}`)
          .set('Authorization', 'Bearer alice')
      ).status,
    ).toBe(204);
  });
});
