// Debug-only LAN bridge for the demo Firebase emulators. No cloud credentials.
import {
  randomBytes,
  randomInt,
  createHash,
  timingSafeEqual,
  X509Certificate,
  createPrivateKey,
} from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { createServer as createHttpsServer } from 'node:https';
import { request as httpRequest, type ServerResponse, type IncomingMessage } from 'node:http';
import { isIP } from 'node:net';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

const project = 'demo-safeguard-phase9';
const uid = 'synthetic-device-owner';
const email = 'synthetic-device@example.invalid';
const hash = (value: string) => createHash('sha256').update(value).digest();
const equal = (a: string, b: string) => timingSafeEqual(hash(a), hash(b));

export function privateIp(value: string): boolean {
  if (isIP(value) !== 4) return false;
  const parts = value.split('.').map(Number);
  return (
    parts[0] === 10 ||
    (parts[0] === 172 && (parts[1] ?? 0) >= 16 && (parts[1] ?? 0) <= 31) ||
    (parts[0] === 192 && parts[1] === 168)
  );
}

export class SyntheticPairingGate {
  private attempts = 0;
  private session = '';
  private expires = 0;
  private readonly pairingExpires: number;
  constructor(
    private readonly code: string,
    private readonly clock: () => number = Date.now,
  ) {
    this.pairingExpires = clock() + 5 * 60_000;
  }
  pair(code: unknown): string | null {
    this.attempts++;
    if (
      this.session ||
      this.attempts > 5 ||
      this.clock() > this.pairingExpires ||
      typeof code !== 'string' ||
      !equal(code, this.code)
    )
      return null;
    this.session = randomBytes(32).toString('base64url');
    this.expires = this.clock() + 30 * 60_000;
    return this.session;
  }
  authorize(value: unknown): boolean {
    return (
      !!this.session &&
      typeof value === 'string' &&
      this.clock() < this.expires &&
      equal(value, this.session)
    );
  }
}

async function body(req: IncomingMessage): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  let length = 0;
  for await (const chunk of req) {
    const data = Buffer.from(chunk as Buffer);
    length += data.length;
    if (length > 8192) throw new Error('body limit');
    chunks.push(data);
  }
  const value: unknown = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  if (value === null || typeof value !== 'object' || Array.isArray(value)) throw new Error('body');
  return value as Record<string, unknown>;
}

function respond(res: ServerResponse, code: number, value: object) {
  res.writeHead(code, { 'content-type': 'application/json', 'cache-control': 'no-store' });
  res.end(JSON.stringify(value));
}

export async function startSyntheticDeviceProxy(env: NodeJS.ProcessEnv = process.env) {
  const ip = env.SAFEGUARD_LAN_IP ?? '';
  const device = env.SAFEGUARD_DEVICE_IP ?? '';
  const secretFile = env.SAFEGUARD_PAIRING_FILE ?? '';
  if (
    env !== process.env ||
    env.SAFEGUARD_SYNTHETIC_ONLY !== 'true' ||
    env.GCLOUD_PROJECT !== project ||
    env.GOOGLE_CLOUD_PROJECT !== project ||
    env.FIREBASE_AUTH_EMULATOR_HOST !== '127.0.0.1:9099' ||
    env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8089' ||
    env.GOOGLE_APPLICATION_CREDENTIALS !== '/dev/null' ||
    !privateIp(ip) ||
    !privateIp(device) ||
    ip.split('.').slice(0, 3).join('.') !== device.split('.').slice(0, 3).join('.') ||
    ip === device ||
    !secretFile.startsWith('/private/tmp/')
  ) {
    throw new Error('Synthetic device proxy configuration rejected');
  }
  const cert = readFileSync(env.SAFEGUARD_TLS_CERT ?? '');
  const key = readFileSync(env.SAFEGUARD_TLS_KEY ?? '');
  const ca = new X509Certificate(readFileSync(env.SAFEGUARD_TLS_CA ?? ''));
  const leaf = new X509Certificate(cert);
  const now = Date.now();
  if (
    ca.fingerprint256 !==
      '01:73:76:7A:56:4C:F2:D9:48:2E:31:73:DE:8C:33:CD:90:6C:AA:F7:20:9A:FA:BD:A1:0A:85:25:CA:0D:62:48' ||
    !ca.ca ||
    !ca.verify(ca.publicKey) ||
    !leaf.verify(ca.publicKey) ||
    !leaf.checkIssued(ca) ||
    !leaf.checkIP(ip) ||
    !leaf.checkPrivateKey(createPrivateKey(key)) ||
    now < Date.parse(leaf.validFrom) ||
    now >= Date.parse(leaf.validTo) ||
    now < Date.parse(ca.validFrom) ||
    now >= Date.parse(ca.validTo) ||
    Date.parse(leaf.validTo) > Date.parse(ca.validTo)
  )
    throw new Error('TLS configuration rejected');

  const app = initializeApp(
    {
      projectId: project,
      credential: { getAccessToken: async () => ({ access_token: 'owner', expires_in: 3600 }) },
    },
    'synthetic-device-broker',
  );
  const auth = getAuth(app);
  const password = randomBytes(32).toString('base64url');
  try {
    await auth.getUser(uid);
    await auth.updateUser(uid, { email, password, emailVerified: true });
  } catch (error) {
    if ((error as { code?: string }).code !== 'auth/user-not-found')
      throw new Error('Synthetic account setup failed', { cause: error });
    await auth.createUser({ uid, email, password, emailVerified: true });
  }
  const pairingCode = Array.from({ length: 12 }, () => randomInt(10)).join('');
  writeFileSync(secretFile, pairingCode + '\n', { mode: 0o600, flag: 'wx' });
  const gate = new SyntheticPairingGate(pairingCode);
  let issuedToken = '';

  const server = createHttpsServer({ cert, key, minVersion: 'TLSv1.2' }, async (req, res) => {
    try {
      const remote = req.socket.remoteAddress?.replace(/^::ffff:/, '');
      if (remote !== device || Date.now() >= Date.parse(leaf.validTo))
        return respond(res, 403, { error: 'unavailable' });
      const path = req.url ?? '';
      if (req.method === 'POST' && path === '/pair') {
        const input = await body(req);
        const session = gate.pair(input.code);
        if (session == null) return respond(res, 403, { error: 'unavailable' });
        return respond(res, 200, { session });
      }
      const provided = req.headers['x-safeguard-test-session'];
      if (!gate.authorize(provided)) return respond(res, 403, { error: 'unavailable' });
      if (req.method === 'POST' && path === '/session') {
        const response = await fetch(
          'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=synthetic',
          {
            method: 'POST',
            headers: { 'content-type': 'application/json' },
            body: JSON.stringify({ email, password, returnSecureToken: true }),
            signal: AbortSignal.timeout(5000),
          },
        );
        const result = (await response.json()) as { idToken?: unknown; localId?: unknown };
        if (!response.ok || typeof result.idToken !== 'string' || result.localId !== uid)
          return respond(res, 503, { error: 'unavailable' });
        issuedToken = result.idToken;
        return respond(res, 200, { token: result.idToken });
      }
      const allowed =
        (req.method === 'GET' &&
          (path === '/health' || /^\/api\/v1\/alerts\/[a-zA-Z0-9-]+$/.test(path))) ||
        (req.method === 'POST' &&
          (path === '/api/v1/alerts' || path === '/api/v1/alerts/reconcile')) ||
        (req.method === 'PATCH' && /^\/api\/v1\/alerts\/[a-zA-Z0-9-]+\/status$/.test(path));
      if (!allowed) return respond(res, 404, { error: 'unavailable' });
      if (path !== '/health') {
        const authorization = req.headers.authorization;
        if (
          !issuedToken ||
          typeof authorization !== 'string' ||
          !equal(authorization, `Bearer ${issuedToken}`)
        ) {
          return respond(res, 401, { error: 'unavailable' });
        }
      }
      const payload = req.method === 'GET' ? undefined : JSON.stringify(await body(req));
      const headers: Record<string, string> = {};
      for (const name of ['authorization', 'idempotency-key', 'content-type']) {
        const value = req.headers[name];
        if (typeof value === 'string') headers[name] = value;
      }
      const upstream = httpRequest(
        { hostname: '127.0.0.1', port: 3001, method: req.method, path, headers, timeout: 5000 },
        (response) => {
          res.writeHead(response.statusCode ?? 502, {
            'content-type': 'application/json',
            'cache-control': 'no-store',
            ...(typeof response.headers['retry-after'] === 'string'
              ? { 'retry-after': response.headers['retry-after'] }
              : {}),
          });
          response.pipe(res);
        },
      );
      upstream.on('error', () => {
        if (!res.headersSent) respond(res, 503, { error: 'unavailable' });
        else res.destroy();
      });
      upstream.on('timeout', () => upstream.destroy());
      upstream.end(payload);
    } catch {
      if (!res.headersSent) respond(res, 503, { error: 'unavailable' });
      else res.destroy();
    }
  });
  server.listen(8444, ip);
  return server;
}

if (process.argv[1]?.endsWith('/synthetic_device_proxy.ts')) {
  startSyntheticDeviceProxy().catch(() => {
    console.error('Synthetic device proxy failed to start.');
    process.exitCode = 1;
  });
}
