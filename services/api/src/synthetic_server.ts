import express from 'express';
import { randomUUID } from 'node:crypto';
import { initializeApp, deleteApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { Firestore } from 'firebase-admin/firestore';
import { SyntheticAlertStore, syntheticAlertsRouter } from './modules/alerts/synthetic_alerts.js';

function requireSafeEnvironment(env: NodeJS.ProcessEnv) {
  if (
    env.SAFEGUARD_SYNTHETIC_ONLY !== 'true' ||
    env.GCLOUD_PROJECT !== 'demo-safeguard-phase9' ||
    !/^127\.0\.0\.1:[1-9]\d{0,4}$/.test(env.FIRESTORE_EMULATOR_HOST ?? '') ||
    !/^127\.0\.0\.1:[1-9]\d{0,4}$/.test(env.FIREBASE_AUTH_EMULATOR_HOST ?? '') ||
    (env.GOOGLE_CLOUD_PROJECT && env.GOOGLE_CLOUD_PROJECT !== env.GCLOUD_PROJECT)
  ) {
    throw new Error(
      'Synthetic API requires a demo project and loopback Auth and Firestore emulators.',
    );
  }
}

export function createSyntheticApp(env: NodeJS.ProcessEnv = process.env) {
  requireSafeEnvironment(env);
  // Admin SDKs inspect process.env: do not accept a separate environment that differs.
  if (env !== process.env)
    throw new Error('Synthetic API requires the actual process environment.');
  const firebaseApp = initializeApp(
    {
      projectId: env.GCLOUD_PROJECT,
      // An explicit emulator-only credential prevents ADC discovery.
      credential: { getAccessToken: async () => ({ access_token: 'owner', expires_in: 3600 }) },
    },
    `synthetic-${randomUUID()}`,
  );
  // Explicit emulator-only loopback transport; no ADC discovery.
  const db = new Firestore({
    projectId: env.GCLOUD_PROJECT,
    host: env.FIRESTORE_EMULATOR_HOST,
    ssl: false,
  });
  const auth = getAuth(firebaseApp);
  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '8kb' }));
  app.get('/health', (_req, res) => res.json({ service: 'safeguard-synthetic-api', status: 'ok' }));
  app.use(
    '/api/v1/alerts',
    syntheticAlertsRouter(async (token) => {
      const decoded = await auth.verifyIdToken(token);
      return {
        uid: decoded.uid,
        email: decoded.email ?? '',
        email_verified: decoded.email_verified === true,
      };
    }, new SyntheticAlertStore(db)),
  );
  return {
    app,
    close: async () => {
      await db.terminate();
      await deleteApp(firebaseApp);
    },
  };
}

if (process.argv[1]?.endsWith('/synthetic_server.ts')) {
  const { app } = createSyntheticApp();
  const port = Number.parseInt(process.env.PORT ?? '3001', 10);
  if (!Number.isSafeInteger(port) || port < 1 || port > 65535) throw new Error('Invalid port');
  app.listen(port, '127.0.0.1', () =>
    console.info('Synthetic emulator API listening on loopback.'),
  );
}
