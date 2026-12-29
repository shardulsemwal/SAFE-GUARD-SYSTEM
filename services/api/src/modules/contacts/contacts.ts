import { randomUUID } from 'node:crypto';
import { Router } from 'express';
import type { RequestHandler, Response } from 'express';
import type { Principal, TokenVerifier } from '../profiles/profile.js';

export type ContactInput = {
  name: string;
  relationship: string;
  email: string;
  phoneE164: string | null;
};
export type Contact = ContactInput & {
  id: string;
  consentStatus: 'pending' | 'consented' | 'revoked';
  emailReachabilityStatus: 'unverified' | 'verified' | 'unknown' | 'bounced';
  guardianUid: string | null;
  locationSharingConsent: boolean;
  channelPreferences: { email: boolean; androidPush: boolean };
  createdAt: string;
  updatedAt: string;
};
export type ContactResult = { contact: Contact; sharedPhone: boolean };
export interface ContactStore {
  create(
    uid: string,
    key: string,
    input: ContactInput,
  ): Promise<ContactResult & { replay: boolean }>;
  list(
    uid: string,
    pageSize: number,
    cursor?: string,
  ): Promise<{ contacts: Contact[]; nextPageToken: string | null }>;
  get(uid: string, id: string): Promise<Contact | null>;
  update(uid: string, id: string, changes: Partial<ContactInput>): Promise<ContactResult | null>;
  delete(uid: string, id: string): Promise<boolean>;
}
export class ContactConflict extends Error {
  constructor(
    readonly code: 'DUPLICATE_EMAIL' | 'IDEMPOTENCY_KEY_REUSED' | 'CONTACT_REVOKE_REQUIRED',
  ) {
    super(code);
  }
}

const emailPattern = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const phonePattern = /^\+[1-9]\d{1,14}$/;
const idPattern = /^[A-Za-z0-9]{20}$/;
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function input(value: unknown, partial: boolean): Partial<ContactInput> | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const data = value as Record<string, unknown>;
  const keys = Object.keys(data);
  if (
    !keys.length ||
    keys.some((key) => !['name', 'relationship', 'email', 'phoneE164'].includes(key))
  )
    return null;
  if (!partial && !['name', 'relationship', 'email'].every((key) => key in data)) return null;
  const result: Partial<ContactInput> = {};
  for (const field of ['name', 'relationship'] as const) {
    if (field in data) {
      const v = data[field];
      if (typeof v !== 'string' || v.trim().length < 1 || v.trim().length > 100) return null;
      result[field] = v.trim();
    }
  }
  if ('email' in data) {
    if (typeof data.email !== 'string') return null;
    const email = data.email.trim().toLowerCase();
    if (email.length > 254 || !emailPattern.test(email)) return null;
    result.email = email;
  }
  if ('phoneE164' in data) {
    const phone = data.phoneE164;
    if (phone !== null && (typeof phone !== 'string' || !phonePattern.test(phone))) return null;
    result.phoneE164 = phone as string | null;
  } else if (!partial) result.phoneE164 = null;
  return result;
}

export function contactRouter(verify: TokenVerifier, store: ContactStore): Router {
  const router = Router();
  router.use((req, res, next) => {
    const supplied = req.get('x-request-id');
    if (supplied !== undefined && !/^[A-Za-z0-9_-]{1,64}$/.test(supplied)) {
      res.status(422).json({ error: { code: 'INVALID_REQUEST_ID' } });
      return;
    }
    res.set('X-Request-Id', supplied ?? randomUUID());
    next();
  });
  const authenticate: RequestHandler = async (req, res, next) => {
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
  };
  router.use(authenticate);
  const uid = (locals: Record<string, unknown>) => (locals.principal as Principal).uid;
  const fail = (res: Response, error: unknown) => {
    if (error instanceof ContactConflict) res.status(409).json({ error: { code: error.code } });
    else res.status(503).json({ error: { code: 'SERVICE_UNAVAILABLE' } });
  };
  router.post('/', async (req, res) => {
    const key = req.get('idempotency-key') ?? '';
    const data = input(req.body, false);
    if (!data || !uuidPattern.test(key)) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    try {
      const result = await store.create(uid(res.locals), key.toLowerCase(), data as ContactInput);
      res.status(result.replay ? 200 : 201).json(result);
    } catch (error) {
      fail(res, error);
    }
  });
  router.get('/', async (req, res) => {
    const size = req.query.pageSize === undefined ? 30 : Number(req.query.pageSize);
    const cursor = req.query.pageToken;
    if (
      !Number.isInteger(size) ||
      size < 1 ||
      size > 50 ||
      (cursor !== undefined && (typeof cursor !== 'string' || !idPattern.test(cursor)))
    ) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    try {
      res.json(await store.list(uid(res.locals), size, cursor as string | undefined));
    } catch (error) {
      fail(res, error);
    }
  });
  router.get('/:id', async (req, res) => {
    if (!idPattern.test(req.params.id as string)) {
      res.status(404).json({ error: { code: 'CONTACT_NOT_FOUND' } });
      return;
    }
    try {
      const contact = await store.get(uid(res.locals), req.params.id as string);
      if (!contact) {
        res.status(404).json({ error: { code: 'CONTACT_NOT_FOUND' } });
        return;
      }
      res.json({ contact });
    } catch (error) {
      fail(res, error);
    }
  });
  router.patch('/:id', async (req, res) => {
    if (!idPattern.test(req.params.id as string)) {
      res.status(404).json({ error: { code: 'CONTACT_NOT_FOUND' } });
      return;
    }
    const changes = input(req.body, true);
    if (!changes) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    try {
      const result = await store.update(uid(res.locals), req.params.id as string, changes);
      if (!result) {
        res.status(404).json({ error: { code: 'CONTACT_NOT_FOUND' } });
        return;
      }
      res.json(result);
    } catch (error) {
      fail(res, error);
    }
  });
  router.delete('/:id', async (req, res) => {
    if (!idPattern.test(req.params.id as string)) {
      res.status(404).json({ error: { code: 'CONTACT_NOT_FOUND' } });
      return;
    }
    try {
      if (!(await store.delete(uid(res.locals), req.params.id as string))) {
        res.status(404).json({ error: { code: 'CONTACT_NOT_FOUND' } });
        return;
      }
      res.status(204).end();
    } catch (error) {
      fail(res, error);
    }
  });
  return router;
}
