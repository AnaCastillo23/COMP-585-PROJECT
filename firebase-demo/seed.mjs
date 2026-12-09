import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { initializeApp, deleteApp } from 'firebase/app';
import {
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  getAuth,
  signInWithEmailAndPassword,
} from 'firebase/auth';
import { doc, getDoc, writeBatch, Timestamp } from 'firebase/firestore';

// Fixed loopback endpoints and a demo-only project. No production credentials.
const projectId = 'demo-csun-lending';
const password = 'DemoOnly585!';
const accounts = [
  { email: 'local-demo-staff@csun.edu', role: 'staff', name: 'Demo Staff' },
  { email: 'local-demo-borrower@my.csun.edu', role: 'student', name: 'Returning Matador', studentId: '100000001' },
  { email: 'local-demo-new@my.csun.edu', role: 'student', name: 'New Matador', studentId: '100000002' },
];

const app = initializeApp({ projectId, apiKey: 'local-emulator-only' });
const auth = getAuth(app);
connectAuthEmulator(auth, 'http://127.0.0.1:9099');
const env = await initializeTestEnvironment({
  projectId,
  firestore: { host: '127.0.0.1', port: 8080 },
});

try {
  for (const account of accounts) {
    const credential = await createUserWithEmailAndPassword(auth, account.email, password)
      .catch((error) => {
        if (error.code !== 'auth/email-already-in-use') throw error;
        return signInWithEmailAndPassword(auth, account.email, password);
      });
    account.uid = credential.user.uid;
  }

  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const batch = writeBatch(db);
    const records = {
      'equipment/demo-camera': {
        name: 'Demo Camera', category: 'Cameras', description: 'Local demo camera kit.',
      },
      'equipment/demo-recorder': {
        name: 'Demo Audio Recorder', category: 'Audio Equipment', description: 'Local demo recorder.',
      },
      'equipmentUnits/EQ-1001': { equipmentId: 'demo-camera', status: 'available' },
      'equipmentUnits/EQ-1002': { equipmentId: 'demo-camera', status: 'available' },
      'equipmentUnits/EQ-2001': { equipmentId: 'demo-recorder', status: 'unavailable' },
    };
    for (const { uid, ...profile } of accounts) {
      records[`users/${uid}`] = {
        ...profile, createdAt: Timestamp.now(), hasSeenTutorial: true,
      };
      if (profile.studentId) records[`studentIds/${profile.studentId}`] = { uid };
    }
    records['loans/demo-existing-loan'] = {
      studentUid: accounts[1].uid,
      studentId: accounts[1].studentId,
      studentName: accounts[1].name,
      equipmentId: 'demo-recorder',
      equipmentName: 'Demo Audio Recorder',
      unitId: 'EQ-2001',
      checkedOutAt: Timestamp.now(),
      dueAt: Timestamp.fromMillis(Date.now() + 14 * 24 * 60 * 60 * 1000),
      returnedAt: null,
    };
    for (const [path, data] of Object.entries(records)) {
      const ref = doc(db, path);
      // Reruns do not reset any demo loans or overwrite existing demo records.
      if (!(await getDoc(ref)).exists()) batch.set(ref, data);
    }
    await batch.commit();
  });

  console.log('Local demo accounts only (all use DemoOnly585!):');
  for (const { email, studentId } of accounts) {
    console.log(studentId ? `${email} — ID ${studentId}` : email);
  }
} finally {
  await env.cleanup();
  await deleteApp(app);
}
