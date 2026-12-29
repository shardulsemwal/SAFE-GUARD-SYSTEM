import { app, mountContacts, mountProfiles } from './app.js';
import { profiles, verifyToken } from './modules/profiles/firebase_profile.js';
import { contactStore } from './modules/contacts/firebase_contacts.js';

mountProfiles(verifyToken, profiles);
mountContacts(verifyToken, contactStore);

const port = Number.parseInt(process.env.PORT ?? '3000', 10);

if (!Number.isSafeInteger(port) || port < 1 || port > 65535) {
  throw new Error('PORT must be an integer between 1 and 65535.');
}

app.listen(port, '127.0.0.1', () => {
  console.info(`SafeGuard API listening on http://127.0.0.1:${port}`);
});
