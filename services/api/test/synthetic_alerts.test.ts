import { randomUUID } from 'node:crypto';
import { initializeApp, deleteApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { Firestore } from 'firebase-admin/firestore';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createSyntheticApp } from '../src/synthetic_server.js';
import { MockOutboxWorker } from '../src/modules/alerts/mock_outbox.js';

describe('synthetic server configuration', () => {
  it('rejects production and missing emulator settings before initialization', () => {
    expect(() =>
      createSyntheticApp({ SAFEGUARD_SYNTHETIC_ONLY: 'true', GCLOUD_PROJECT: 'safeguard-f0806' }),
    ).toThrow();
    expect(() =>
      createSyntheticApp({
        SAFEGUARD_SYNTHETIC_ONLY: 'true',
        GCLOUD_PROJECT: 'demo-test',
        FIRESTORE_EMULATOR_HOST: 'example.com:8080',
        FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099',
      }),
    ).toThrow();
  });

  it('rejects other demo projects even with loopback emulator hosts', () => {
    expect(() =>
      createSyntheticApp({
        SAFEGUARD_SYNTHETIC_ONLY: 'true',
        GCLOUD_PROJECT: 'demo-unapproved',
        FIRESTORE_EMULATOR_HOST: '127.0.0.1:8089',
        FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099',
      }),
    ).toThrow('Synthetic API requires a demo project and loopback Auth and Firestore emulators.');
  });
});

const enabled =
  process.env.SAFEGUARD_SYNTHETIC_ONLY === 'true' &&
  process.env.GCLOUD_PROJECT === 'demo-safeguard-phase9' &&
  !!process.env.FIRESTORE_EMULATOR_HOST &&
  !!process.env.FIREBASE_AUTH_EMULATOR_HOST;

describe.skipIf(!enabled)('synthetic API with Auth and Firestore emulators', () => {
  let api: ReturnType<typeof createSyntheticApp>;
  let admin: ReturnType<typeof initializeApp>;
  let aliceToken = '';
  let bobToken = '';
  let aliceUid = '';
  let bobUid = '';
  let db: Firestore;
  const authUrl = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts`;
  const credentials = {
    credential: { getAccessToken: async () => ({ access_token: 'owner', expires_in: 3600 }) },
  };

  async function makeUser() {
    const email = `synthetic-${randomUUID()}@example.invalid`;
    const password = 'Synthetic-only-password1!';
    const signup = await fetch(`${authUrl}:signUp?key=emulator`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    });
    if (!signup.ok) throw new Error('Emulator signup failed');
    const created = (await signup.json()) as { localId: string };
    await getAuth(admin).updateUser(created.localId, { emailVerified: true });
    const signin = await fetch(`${authUrl}:signInWithPassword?key=emulator`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    });
    if (!signin.ok) throw new Error('Emulator signin failed');
    return { uid: created.localId, token: ((await signin.json()) as { idToken: string }).idToken };
  }

  beforeAll(async () => {
    api = createSyntheticApp();
    admin = initializeApp(
      { projectId: 'demo-safeguard-phase9', ...credentials },
      `fixture-${randomUUID()}`,
    );
    db = new Firestore({
      projectId: 'demo-safeguard-phase9',
      host: process.env.FIRESTORE_EMULATOR_HOST,
      ssl: false,
    });
    const alice = await makeUser();
    const bob = await makeUser();
    aliceUid = alice.uid;
    aliceToken = alice.token;
    bobUid = bob.uid;
    bobToken = bob.token;
  });
  afterAll(async () => {
    if (admin) {
      for (const collection of [
        'incidents',
        'notificationJobs',
        'idempotency',
        'syntheticEventIndex',
      ]) {
        for (const uid of [aliceUid, bobUid]) {
          if (!uid) continue;
          const docs = await db.collection(collection).where('ownerUid', '==', uid).get();
          for (const doc of docs.docs) {
            if (collection === 'incidents') await db.recursiveDelete(doc.ref);
            else await doc.ref.delete();
          }
        }
      }
      for (const uid of [aliceUid, bobUid]) if (uid) await getAuth(admin).deleteUser(uid);
      await db.terminate();
      await deleteApp(admin);
    }
    if (api) await api.close();
  });

  const fixture = () => ({
    clientEventId: randomUUID(),
    detectionType: 'test',
    activatedAt: new Date().toISOString(),
    location: null,
  });
  it('rejects invalid identity, unsafe inputs and other owners', async () => {
    const body = fixture();
    const key = randomUUID();
    await request(api.app).post('/api/v1/alerts').send(body).expect(401);
    await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', 'Bearer invalid')
      .set('Idempotency-Key', key)
      .send(body)
      .expect(401);
    await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send({ ...body, detectionType: 'manual' })
      .expect(422);
    await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send({ ...body, location: { latitude: 1, longitude: 2 } })
      .expect(422);
    const created = await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send(body)
      .expect(202);
    await request(api.app)
      .get(`/api/v1/alerts/${created.body.alert.id}`)
      .set('Authorization', `Bearer ${bobToken}`)
      .expect(404);
    await request(api.app)
      .patch(`/api/v1/alerts/${created.body.alert.id}/status`)
      .set('Authorization', `Bearer ${bobToken}`)
      .send({ status: 'resolved' })
      .expect(404);
  });
  it('deduplicates concurrent submissions and rejects conflicts', async () => {
    const body = fixture();
    const key = randomUUID();
    const submit = () =>
      request(api.app)
        .post('/api/v1/alerts')
        .set('Authorization', `Bearer ${aliceToken}`)
        .set('Idempotency-Key', key)
        .send(body);
    const results = await Promise.all([submit(), submit(), submit()]);
    expect(results.every((r) => r.status === 202)).toBe(true);
    expect(new Set(results.map((r) => r.body.alert.id)).size).toBe(1);
    await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send({ ...body, clientEventId: randomUUID() })
      .expect(409);
    await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', randomUUID())
      .send(body)
      .expect(409);
    const jobs = await db
      .collection('notificationJobs')
      .where('incidentId', '==', results[0]!.body.alert.id)
      .get();
    expect(jobs.size).toBe(1);
    expect(jobs.docs[0]!.get('adapter')).toBe('mock');
  });
  it('reconciles offline resolution without creating an initial job', async () => {
    const body = fixture();
    const key = randomUUID();
    const result = await request(api.app)
      .post('/api/v1/alerts/reconcile')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send({ creation: body, resolve: true })
      .expect(202);
    expect(result.body.alert.status).toBe('resolved');
    expect(
      (
        await db
          .collection('notificationJobs')
          .doc(result.body.alert.id as string)
          .get()
      ).exists,
    ).toBe(false);
    const replay = await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send(body)
      .expect(202);
    expect(replay.body.alert.status).toBe('resolved');
    expect(replay.body.idempotentReplay).toBe(true);
  });
  it('runs only the mock outbox once and resolves idempotently', async () => {
    const body = fixture();
    const key = randomUUID();
    const created = await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send(body)
      .expect(202);
    const id = created.body.alert.id as string;
    const worker = new MockOutboxWorker(db);
    const attempts = await Promise.all([
      worker.simulate(id, new Date()),
      worker.simulate(id, new Date()),
    ]);
    expect(attempts.filter(Boolean)).toHaveLength(1);
    expect((await db.collection('notificationJobs').doc(id).get()).get('state')).toBe('simulated');
    await request(api.app)
      .patch(`/api/v1/alerts/${id}/status`)
      .set('Authorization', `Bearer ${aliceToken}`)
      .send({ status: 'resolved' })
      .expect(200);
    await request(api.app)
      .patch(`/api/v1/alerts/${id}/status`)
      .set('Authorization', `Bearer ${aliceToken}`)
      .send({ status: 'resolved' })
      .expect(200);
    expect((await db.collection('incidents').doc(id).get()).get('status')).toBe('resolved');
  });
  it('accepts only the fixed synthetic location and returns freshness metadata', async () => {
    const body = fixture();
    const key = randomUUID();
    const location = {
      latitude: 1,
      longitude: 2,
      accuracyMeters: 25,
      capturedAt: new Date().toISOString(),
      source: 'lastKnown',
      precision: 'approximate',
    };
    const created = await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', key)
      .send({ ...body, location })
      .expect(202);
    const read = await request(api.app)
      .get(`/api/v1/alerts/${created.body.alert.id}`)
      .set('Authorization', `Bearer ${aliceToken}`)
      .expect(200);
    expect(read.body.alert.locationAvailability).toBe('available');
    expect(read.body.alert.locationMeta).toMatchObject({
      source: 'lastKnown',
      precision: 'approximate',
      accuracyMeters: 25,
      freshness: 'fresh',
    });
    expect(read.body.alert.locationMeta.latitude).toBeUndefined();
    await request(api.app)
      .post('/api/v1/alerts')
      .set('Authorization', `Bearer ${aliceToken}`)
      .set('Idempotency-Key', randomUUID())
      .send({ ...fixture(), location: { ...location, latitude: 3 } })
      .expect(422);
  });
});
