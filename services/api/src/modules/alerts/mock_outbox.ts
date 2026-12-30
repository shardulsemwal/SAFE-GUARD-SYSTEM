import { randomUUID } from 'node:crypto';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import type { Firestore } from 'firebase-admin/firestore';

// Only instantiated by isolated emulator tests; it has no network transport.
export class MockOutboxWorker {
  constructor(private readonly db: Firestore) {}

  async simulate(id: string, now: Date): Promise<boolean> {
    const lease = randomUUID();
    const jobRef = this.db.collection('notificationJobs').doc(id);
    const incidentRef = this.db.collection('incidents').doc(id);
    const claimed = await this.db.runTransaction(async (tx) => {
      const [job, incident] = await Promise.all([tx.get(jobRef), tx.get(incidentRef)]);
      if (
        !job.exists ||
        job.get('adapter') !== 'mock' ||
        !incident.exists ||
        incident.get('testOnly') !== true ||
        incident.get('ownerUid') !== job.get('ownerUid')
      )
        return false;
      const state = job.get('state') as string;
      const expiredLease =
        state === 'leased' &&
        job.get('leaseExpiresAt') instanceof Timestamp &&
        (job.get('leaseExpiresAt') as Timestamp).toMillis() <= now.getTime();
      if (state !== 'queued' && !expiredLease) return false;
      if (incident.get('status') !== 'active') {
        tx.update(jobRef, { state: 'cancelled', updatedAt: FieldValue.serverTimestamp() });
        return false;
      }
      tx.update(jobRef, {
        state: 'leased',
        lease,
        leaseExpiresAt: Timestamp.fromMillis(now.getTime() + 30000),
        attempts: FieldValue.increment(1),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (!claimed) return false;
    return this.db.runTransaction(async (tx) => {
      const [job, incident] = await Promise.all([tx.get(jobRef), tx.get(incidentRef)]);
      if (
        !job.exists ||
        job.get('state') !== 'leased' ||
        job.get('lease') !== lease ||
        job.get('adapter') !== 'mock' ||
        !incident.exists ||
        incident.get('testOnly') !== true
      )
        return false;
      tx.update(jobRef, {
        state: incident.get('status') === 'active' ? 'simulated' : 'cancelled',
        lease: FieldValue.delete(),
        leaseExpiresAt: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return true;
    });
  }
}
