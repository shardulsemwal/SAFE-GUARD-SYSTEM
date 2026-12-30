import { createHash, randomUUID } from 'node:crypto';
import { Router } from 'express';
import type { Request, Response } from 'express';
import type { Firestore } from 'firebase-admin/firestore';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import type { TokenVerifier, Principal } from '../profiles/profile.js';

const digest = (value: string) => createHash('sha256').update(value).digest('hex');
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export interface SyntheticCreation {
  clientEventId: string;
  detectionType: 'test';
  activatedAt: string;
  location: SyntheticLocation | null;
}
interface SyntheticLocation {
  latitude: 1;
  longitude: 2;
  accuracyMeters: 25;
  capturedAt: string;
  source: 'current' | 'lastKnown';
  precision: 'precise' | 'approximate';
}
class Conflict extends Error {}

function validTime(value: unknown): value is string {
  return (
    typeof value === 'string' &&
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(value) &&
    Number.isFinite(Date.parse(value)) &&
    Date.parse(value) >= Date.UTC(2000, 0, 1) &&
    Date.parse(value) <= Date.now() + 300_000 &&
    new Date(value).toISOString() === value
  );
}
function validLocation(value: unknown): value is SyntheticLocation | null {
  if (value === null) return true;
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const loc = value as Record<string, unknown>;
  return (
    Object.keys(loc).sort().join(',') ===
      'accuracyMeters,capturedAt,latitude,longitude,precision,source' &&
    loc.latitude === 1 &&
    loc.longitude === 2 &&
    loc.accuracyMeters === 25 &&
    (loc.source === 'current' || loc.source === 'lastKnown') &&
    (loc.precision === 'precise' || loc.precision === 'approximate') &&
    validTime(loc.capturedAt)
  );
}
function validCreation(value: unknown): value is SyntheticCreation {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const input = value as Record<string, unknown>;
  if (Object.keys(input).sort().join(',') !== 'activatedAt,clientEventId,detectionType,location')
    return false;
  return (
    typeof input.clientEventId === 'string' &&
    uuid.test(input.clientEventId) &&
    input.detectionType === 'test' &&
    validLocation(input.location) &&
    validTime(input.activatedAt)
  );
}

export class SyntheticAlertStore {
  constructor(private readonly db: Firestore) {}

  async reconcile(uid: string, key: string, input: SyntheticCreation, resolve: boolean) {
    const ownerHash = digest(uid);
    const keyRef = this.db.collection('idempotency').doc(digest(`${ownerHash}:${key}`));
    const eventRef = this.db
      .collection('syntheticEventIndex')
      .doc(digest(`${ownerHash}:${input.clientEventId}`));
    const requestHash = digest(
      JSON.stringify({
        clientEventId: input.clientEventId,
        detectionType: input.detectionType,
        activatedAt: input.activatedAt,
        location:
          input.location === null
            ? null
            : {
                latitude: input.location.latitude,
                longitude: input.location.longitude,
                accuracyMeters: input.location.accuracyMeters,
                capturedAt: input.location.capturedAt,
                source: input.location.source,
                precision: input.location.precision,
              },
      }),
    );
    const newId = randomUUID();
    return this.db.runTransaction(async (tx) => {
      const [keyDoc, eventDoc] = await Promise.all([tx.get(keyRef), tx.get(eventRef)]);
      if (keyDoc.exists) {
        if (
          keyDoc.get('requestHash') !== requestHash ||
          !eventDoc.exists ||
          eventDoc.get('incidentId') !== keyDoc.get('incidentId') ||
          eventDoc.get('keyHash') !== digest(key)
        ) {
          throw new Conflict();
        }
        const id = keyDoc.get('incidentId') as string;
        const incidentRef = this.db.collection('incidents').doc(id);
        const jobRef = this.db.collection('notificationJobs').doc(id);
        const [incident, job] = await Promise.all([tx.get(incidentRef), tx.get(jobRef)]);
        if (
          !incident.exists ||
          incident.get('ownerUid') !== uid ||
          incident.get('testOnly') !== true
        )
          throw new Conflict();
        let status = incident.get('status') as 'active' | 'resolved';
        if (resolve && status === 'active') {
          status = 'resolved';
          tx.update(incidentRef, {
            status,
            updatedAt: FieldValue.serverTimestamp(),
            resolvedAt: FieldValue.serverTimestamp(),
          });
          if (job.exists && job.get('state') === 'queued')
            tx.update(jobRef, { state: 'cancelled', updatedAt: FieldValue.serverTimestamp() });
        }
        return { id, status, replay: true };
      }
      if (eventDoc.exists) throw new Conflict();
      const incidentRef = this.db.collection('incidents').doc(newId);
      const status = resolve ? 'resolved' : 'active';
      tx.create(keyRef, {
        ownerUid: uid,
        requestHash,
        incidentId: newId,
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.create(eventRef, {
        ownerUid: uid,
        incidentId: newId,
        keyHash: digest(key),
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.create(incidentRef, {
        ownerUid: uid,
        clientEventId: input.clientEventId,
        detectionType: 'test',
        testOnly: true,
        activatedAt: Timestamp.fromDate(new Date(input.activatedAt)),
        status,
        locationAvailability: input.location ? 'available' : 'unavailable',
        latestLocationMeta: input.location
          ? {
              accuracyMeters: input.location.accuracyMeters,
              capturedAt: Timestamp.fromDate(new Date(input.location.capturedAt)),
              source: input.location.source,
              precision: input.location.precision,
            }
          : null,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        resolvedAt: resolve ? FieldValue.serverTimestamp() : null,
      });
      if (input.location)
        tx.create(incidentRef.collection('locations').doc('synthetic-initial'), {
          ...input.location,
          capturedAt: Timestamp.fromDate(new Date(input.location.capturedAt)),
          receivedAt: FieldValue.serverTimestamp(),
        });
      if (!resolve)
        tx.create(this.db.collection('notificationJobs').doc(newId), {
          ownerUid: uid,
          incidentId: newId,
          adapter: 'mock',
          state: 'queued',
          attempts: 0,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      return { id: newId, status, replay: false };
    });
  }

  async get(uid: string, id: string) {
    const doc = await this.db.collection('incidents').doc(id).get();
    if (!doc.exists || doc.get('ownerUid') !== uid || doc.get('testOnly') !== true) return null;
    const meta = doc.get('latestLocationMeta') as {
      capturedAt?: Timestamp;
      source?: string;
    } | null;
    const capturedAt = meta?.capturedAt instanceof Timestamp ? meta.capturedAt.toDate() : null;
    const age = capturedAt ? Date.now() - capturedAt.getTime() : NaN;
    const freshness =
      Number.isFinite(age) && age >= 0 && age <= 120_000
        ? 'fresh'
        : Number.isFinite(age) && age >= 0
          ? 'stale'
          : 'unknown';
    return {
      id: doc.id,
      status: doc.get('status') as string,
      detectionType: 'test',
      locationAvailability: doc.get('locationAvailability') as string,
      locationMeta: meta
        ? { ...meta, capturedAt: capturedAt?.toISOString() ?? null, freshness }
        : null,
    };
  }

  async resolve(uid: string, id: string) {
    const incidentRef = this.db.collection('incidents').doc(id);
    const jobRef = this.db.collection('notificationJobs').doc(id);
    return this.db.runTransaction(async (tx) => {
      const [incident, job] = await Promise.all([tx.get(incidentRef), tx.get(jobRef)]);
      if (!incident.exists || incident.get('ownerUid') !== uid || incident.get('testOnly') !== true)
        return false;
      if (incident.get('status') !== 'resolved') {
        tx.update(incidentRef, {
          status: 'resolved',
          updatedAt: FieldValue.serverTimestamp(),
          resolvedAt: FieldValue.serverTimestamp(),
        });
        if (job.exists && job.get('state') === 'queued')
          tx.update(jobRef, { state: 'cancelled', updatedAt: FieldValue.serverTimestamp() });
      }
      return true;
    });
  }
}

export function syntheticAlertsRouter(verify: TokenVerifier, store: SyntheticAlertStore): Router {
  const router = Router();
  router.use(async (req, res, next) => {
    const match = /^Bearer ([^\s]+)$/.exec(req.get('authorization') ?? '');
    if (!match?.[1]) {
      res.status(401).json({ error: { code: 'UNAUTHENTICATED' } });
      return;
    }
    try {
      const principal = await verify(match[1]);
      if (!principal.uid || !principal.email_verified || !principal.email) {
        res.status(403).json({ error: { code: 'EMAIL_VERIFICATION_REQUIRED' } });
        return;
      }
      res.locals.principal = principal;
      next();
    } catch {
      res.status(401).json({ error: { code: 'UNAUTHENTICATED' } });
    }
  });

  const post = (reconcile: boolean) => async (req: Request, res: Response) => {
    const key = req.get('idempotency-key') ?? '';
    const body: unknown = req.body;
    let creation: unknown = body;
    let resolve = false;
    if (reconcile) {
      if (
        !body ||
        typeof body !== 'object' ||
        Array.isArray(body) ||
        Object.keys(body).sort().join(',') !== 'creation,resolve' ||
        (body as Record<string, unknown>).resolve !== true
      ) {
        res.status(422).json({ error: { code: 'INVALID_INPUT' } });
        return;
      }
      creation = (body as Record<string, unknown>).creation;
      resolve = true;
    }
    if (!uuid.test(key) || !validCreation(creation)) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    try {
      const result = await store.reconcile(
        (res.locals.principal as Principal).uid,
        key,
        creation,
        resolve,
      );
      res.status(202).json({
        alert: { id: result.id, status: result.status, detectionType: 'test' },
        idempotentReplay: result.replay,
      });
    } catch (error) {
      if (error instanceof Conflict)
        res.status(409).json({ error: { code: 'IDEMPOTENCY_KEY_REUSED' } });
      else res.status(503).json({ error: { code: 'SERVICE_UNAVAILABLE' } });
    }
  };
  router.post('/reconcile', post(true));
  router.post('/', post(false));
  router.get('/:id', async (req, res) => {
    if (!uuid.test(req.params.id ?? '')) {
      res.status(404).json({ error: { code: 'NOT_FOUND' } });
      return;
    }
    try {
      const incident = await store.get((res.locals.principal as Principal).uid, req.params.id!);
      if (!incident) {
        res.status(404).json({ error: { code: 'NOT_FOUND' } });
        return;
      }
      res.json({ alert: incident });
    } catch {
      res.status(503).json({ error: { code: 'SERVICE_UNAVAILABLE' } });
    }
  });
  router.patch('/:id/status', async (req, res) => {
    const body: unknown = req.body;
    if (
      !uuid.test(req.params.id ?? '') ||
      !body ||
      typeof body !== 'object' ||
      Array.isArray(body) ||
      Object.keys(body).join(',') !== 'status' ||
      (body as Record<string, unknown>).status !== 'resolved'
    ) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    try {
      if (!(await store.resolve((res.locals.principal as Principal).uid, req.params.id!))) {
        res.status(404).json({ error: { code: 'NOT_FOUND' } });
        return;
      }
      res.json({ alert: { id: req.params.id, status: 'resolved', detectionType: 'test' } });
    } catch {
      res.status(503).json({ error: { code: 'SERVICE_UNAVAILABLE' } });
    }
  });
  return router;
}
