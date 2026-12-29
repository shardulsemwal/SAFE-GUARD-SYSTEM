import { readFile } from 'node:fs/promises';
import { stdout } from 'node:process';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-safeguard-rules',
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
  await assertFails(
    setDoc(doc(alice, 'users/alice/contactCreateRequests/other'), { contactId: 'contact1' }),
  );
  stdout.write(
    'Firestore rules: owner read allowed; unauthorized reads and all client contact writes denied.\n',
  );
} finally {
  await env.cleanup();
}
