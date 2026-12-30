import { readFile } from 'node:fs/promises';
import { stdout } from 'node:process';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-safeguard-phase9',
  firestore: { rules: await readFile('../../firebase/firestore.rules', 'utf8') },
});
try {
  const path = 'users/alice/contacts/contact1';
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), path), { name: 'Synthetic', consentStatus: 'pending' });
    await setDoc(doc(context.firestore(), 'users/alice/contactEmailIndex/hash'), {
      contactId: 'contact1',
    });
    await setDoc(doc(context.firestore(), 'users/alice/contactCreateRequests/hash'), {
      contactId: 'contact1',
    });
    await setDoc(doc(context.firestore(), 'incidents/synthetic-incident'), {
      ownerUid: 'alice',
      testOnly: true,
    });
    await setDoc(doc(context.firestore(), 'notificationJobs/synthetic-incident'), {
      ownerUid: 'alice',
      adapter: 'mock',
    });
    await setDoc(doc(context.firestore(), 'idempotency/synthetic-key'), {
      ownerUid: 'alice',
    });
    await setDoc(doc(context.firestore(), 'syntheticEventIndex/synthetic-event'), {
      ownerUid: 'alice',
    });
  });
  const alice = env.authenticatedContext('alice').firestore();
  const bob = env.authenticatedContext('bob').firestore();
  const anonymous = env.unauthenticatedContext().firestore();
  await assertSucceeds(getDoc(doc(alice, path)));
  await assertFails(getDoc(doc(bob, path)));
  await assertFails(getDoc(doc(anonymous, path)));
  await assertFails(setDoc(doc(alice, 'users/alice/contacts/new'), { name: 'Synthetic' }));
  await assertFails(updateDoc(doc(alice, path), { consentStatus: 'consented' }));
  await assertFails(deleteDoc(doc(alice, path)));
  await assertFails(getDoc(doc(alice, 'users/alice/contactEmailIndex/hash')));
  await assertFails(getDoc(doc(alice, 'users/alice/contactCreateRequests/hash')));
  await assertFails(
    setDoc(doc(alice, 'users/alice/contactEmailIndex/other'), { contactId: 'contact1' }),
  );
  await assertSucceeds(getDoc(doc(alice, 'incidents/synthetic-incident')));
  await assertFails(getDoc(doc(bob, 'incidents/synthetic-incident')));
  await assertFails(getDoc(doc(anonymous, 'incidents/synthetic-incident')));
  await assertFails(setDoc(doc(alice, 'incidents/forged'), { ownerUid: 'alice' }));
  await assertFails(updateDoc(doc(alice, 'incidents/synthetic-incident'), { status: 'resolved' }));
  for (const collection of ['notificationJobs', 'idempotency', 'syntheticEventIndex']) {
    const key =
      collection === 'notificationJobs'
        ? 'synthetic-incident'
        : collection === 'idempotency'
          ? 'synthetic-key'
          : 'synthetic-event';
    await assertFails(getDoc(doc(alice, collection, key)));
    await assertFails(setDoc(doc(alice, collection, 'forged'), { ownerUid: 'alice' }));
  }
  await assertFails(
    setDoc(doc(alice, 'users/alice/contactCreateRequests/other'), { contactId: 'contact1' }),
  );
  stdout.write(
    'Firestore rules: owner read allowed; unauthorized reads and all client contact writes denied.\n',
  );
} finally {
  await env.cleanup();
}
