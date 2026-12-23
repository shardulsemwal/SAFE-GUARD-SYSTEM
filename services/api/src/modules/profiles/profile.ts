import { Router } from 'express';
import type { RequestHandler } from 'express';

export interface Principal {
  uid: string;
  email: string;
  email_verified: boolean;
  name?: string;
}
export interface ProfileStore {
  get(uid: string): Promise<Record<string, unknown> | null>;
  create(principal: Principal): Promise<Record<string, unknown>>;
  update(
    uid: string,
    changes: { displayName?: string; phoneE164?: string | null },
  ): Promise<Record<string, unknown> | null>;
}
export type TokenVerifier = (token: string) => Promise<Principal>;

export function profileRouter(verify: TokenVerifier, store: ProfileStore): Router {
  const router = Router();
  const authenticate: RequestHandler = async (req, res, next) => {
    const header = req.get('authorization') ?? '';
    const match = /^Bearer ([^\s]+)$/.exec(header);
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
  router.get('/', async (_req, res) => {
    try {
      const profile = await store.get((res.locals.principal as Principal).uid);
      if (!profile) {
        res.status(404).json({ error: { code: 'PROFILE_NOT_FOUND' } });
        return;
      }
      res.json({ profile });
    } catch {
      res.status(503).json({ error: { code: 'SERVICE_UNAVAILABLE' } });
    }
  });
  router.post('/', async (req, res) => {
    if (
      !req.body ||
      typeof req.body !== 'object' ||
      Array.isArray(req.body) ||
      Object.keys(req.body).length !== 0
    ) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    try {
      res.status(200).json({ profile: await store.create(res.locals.principal as Principal) });
    } catch {
      res.status(503).json({ error: { code: 'SERVICE_UNAVAILABLE' } });
    }
  });
  router.patch('/', async (req, res) => {
    const body: unknown = req.body;
    if (!body || typeof body !== 'object' || Array.isArray(body)) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    const fields = body as Record<string, unknown>;
    if (
      Object.keys(fields).length === 0 ||
      Object.keys(fields).some((k) => !['displayName', 'phoneE164'].includes(k)) ||
      ('displayName' in fields &&
        (typeof fields.displayName !== 'string' ||
          fields.displayName.trim().length < 2 ||
          fields.displayName.trim().length > 100)) ||
      ('phoneE164' in fields &&
        fields.phoneE164 !== null &&
        (typeof fields.phoneE164 !== 'string' || !/^\+91[6-9]\d{9}$/.test(fields.phoneE164)))
    ) {
      res.status(422).json({ error: { code: 'INVALID_INPUT' } });
      return;
    }
    const changes: { displayName?: string; phoneE164?: string | null } = {};
    if (typeof fields.displayName === 'string') changes.displayName = fields.displayName.trim();
    if ('phoneE164' in fields) changes.phoneE164 = fields.phoneE164 as string | null;
    try {
      const profile = await store.update((res.locals.principal as Principal).uid, changes);
      if (!profile) {
        res.status(404).json({ error: { code: 'PROFILE_NOT_FOUND' } });
        return;
      }
      res.json({ profile });
    } catch {
      res.status(503).json({ error: { code: 'SERVICE_UNAVAILABLE' } });
    }
  });
  return router;
}
