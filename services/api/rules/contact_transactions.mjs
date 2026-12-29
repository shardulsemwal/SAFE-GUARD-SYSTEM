import assert from 'node:assert/strict';
import { stdout } from 'node:process';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

initializeApp({ projectId: 'demo-safeguard-rules' });
const { contactStore } = await import('../src/modules/contacts/firebase_contacts.ts');
const input = {
  name: 'Synthetic One',
  relationship: 'Friend',
  email: 'one@example.test',
  phoneE164: '+919876543210',
};
const keys = [
  'a1111111-1111-4111-8111-111111111111',
  'b2222222-2222-4222-8222-222222222222',
  'c3333333-3333-4333-8333-333333333333',
];
try {
  const simultaneous = await Promise.allSettled([
    contactStore.create('test-owner', keys[0], input),
    contactStore.create('test-owner', keys[1], input),
  ]);
  assert.equal(simultaneous.filter((x) => x.status === 'fulfilled').length, 1);
  assert.equal(
    simultaneous.filter((x) => x.status === 'rejected' && x.reason.code === 'DUPLICATE_EMAIL')
      .length,
    1,
  );
  const firstIndex = simultaneous.findIndex((x) => x.status === 'fulfilled');
  const first = simultaneous[firstIndex].value;
  const replay = await contactStore.create('test-owner', keys[firstIndex], input);
  assert.equal(replay.replay, true);
  assert.equal(replay.contact.id, first.contact.id);
  await assert.rejects(
    contactStore.create('test-owner', keys[firstIndex], { ...input, name: 'Different' }),
    { code: 'IDEMPOTENCY_KEY_REUSED' },
  );
  const second = await contactStore.create('test-owner', keys[2], {
    ...input,
    email: 'two@example.test',
  });
  assert.equal(second.sharedPhone, true);
  assert.equal(second.contact.consentStatus, 'pending');
  assert.equal(second.contact.emailReachabilityStatus, 'unverified');
  await assert.rejects(
    contactStore.update('test-owner', second.contact.id, { email: input.email }),
    { code: 'DUPLICATE_EMAIL' },
  );
  const edited = await contactStore.update('test-owner', second.contact.id, {
    email: 'three@example.test',
    name: 'Edited',
  });
  assert.equal(edited.contact.name, 'Edited');
  assert.equal(edited.contact.consentStatus, 'pending');
  assert.equal(edited.contact.emailReachabilityStatus, 'unverified');
  assert.equal(edited.contact.guardianUid, null);
  assert.equal(edited.contact.channelPreferences.email, false);
  const protectedRef = getFirestore()
    .collection('users')
    .doc('test-owner')
    .collection('contacts')
    .doc(second.contact.id);
  await protectedRef.update({ consentStatus: 'consented', guardianUid: 'synthetic-guardian' });
  await assert.rejects(contactStore.delete('test-owner', second.contact.id), {
    code: 'CONTACT_REVOKE_REQUIRED',
  });
  await assert.rejects(
    contactStore.update('test-owner', second.contact.id, { email: 'four@example.test' }),
    { code: 'CONTACT_REVOKE_REQUIRED' },
  );
  assert.equal(await contactStore.get('other-owner', first.contact.id), null);
  assert.equal(await contactStore.delete('other-owner', first.contact.id), false);
  assert.equal(await contactStore.delete('test-owner', first.contact.id), true);
  await assert.rejects(contactStore.create('test-owner', keys[firstIndex], input), {
    code: 'IDEMPOTENCY_KEY_REUSED',
  });
  stdout.write(
    'Firestore transactions: concurrent uniqueness, idempotency, shared phones and ownership passed.\n',
  );
} finally {
  await getFirestore().terminate();
}
