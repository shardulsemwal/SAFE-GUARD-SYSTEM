import express from 'express';

import healthRouter from './routes/health.js';
import { profileRouter } from './modules/profiles/profile.js';
import type { ProfileStore, TokenVerifier } from './modules/profiles/profile.js';

export const app = express();

app.disable('x-powered-by');
app.use(express.json({ limit: '16kb' }));
app.use('/health', healthRouter);

export function mountProfiles(verify: TokenVerifier, store: ProfileStore) {
  app.use('/api/v1/profile/me', profileRouter(verify, store));
}
