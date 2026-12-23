import express from 'express';
import request from 'supertest';
import { describe, expect, it } from 'vitest';
import { profileRouter } from '../src/modules/profiles/profile.js';
import type { ProfileStore, Principal } from '../src/modules/profiles/profile.js';

function fixture() {
  const records = new Map<string, Record<string, unknown>>();
  const store: ProfileStore = {
    async get(uid) {
      return records.get(uid) ?? null;
    },
    async create(p) {
      if (!records.has(p.uid))
        records.set(p.uid, { uid: p.uid, email: p.email, phoneVerificationStatus: 'unverified' });
      return records.get(p.uid)!;
    },
    async update(uid, changes) {
      const old = records.get(uid);
      if (!old) return null;
      const updated = { ...old, ...changes, phoneVerificationStatus: 'unverified' };
      records.set(uid, updated);
      return updated;
    },
  };
  const app = express();
  app.use(express.json());
  app.use(
    '/api/v1/profile/me',
    profileRouter(async (token) => {
      if (token === 'invalid' || token === 'expired') throw Error('invalid token');
      return {
        uid: token,
        email: 'test@example.com',
        email_verified: token !== 'unverified',
      } as Principal;
    }, store),
  );
  return app;
}
describe('profile API', () => {
  it('rejects missing, invalid, expired and unverified tokens', async () => {
    const app = fixture();
    expect((await request(app).get('/api/v1/profile/me')).status).toBe(401);
    for (const token of ['invalid', 'expired'])
      expect(
        (await request(app).get('/api/v1/profile/me').set('Authorization', `Bearer ${token}`))
          .status,
      ).toBe(401);
    expect(
      (await request(app).get('/api/v1/profile/me').set('Authorization', 'Bearer unverified'))
        .status,
    ).toBe(403);
  });
  it('creates idempotently, isolates users, and rejects privileged fields', async () => {
    const app = fixture();
    const path = '/api/v1/profile/me';
    const create = () => request(app).post(path).set('Authorization', 'Bearer alice').send({});
    expect((await create()).body).toEqual((await create()).body);
    expect((await request(app).get(path).set('Authorization', 'Bearer bob')).status).toBe(404);
    for (const body of [{ uid: 'bob' }, { role: 'admin' }, { phoneVerificationStatus: 'verified' }])
      expect(
        (await request(app).patch(path).set('Authorization', 'Bearer alice').send(body)).status,
      ).toBe(422);
    expect(
      (
        await request(app)
          .patch(path)
          .set('Authorization', 'Bearer alice')
          .send({ phoneE164: '+919876543210' })
      ).body.profile.phoneVerificationStatus,
    ).toBe('unverified');
  });
});
