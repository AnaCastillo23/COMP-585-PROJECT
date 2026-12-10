import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, deleteField, doc, documentId, endBefore, getCountFromServer,
  getDoc, getDocs, orderBy, query, serverTimestamp, Timestamp, updateDoc, where, writeBatch,
} from 'firebase/firestore';

// No production config, no external host, and no clearing the demo database.
const projectId = `demo-csun-rules-${Date.now().toString(36)}`;
let env;
let testNumber = 0;

before(async () => {
  env = await initializeTestEnvironment({
    projectId,
    firestore: {
      host: '127.0.0.1',
      port: Number(process.env.CSUN_TEST_FIRESTORE_PORT ?? 8080),
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});
after(async () => env?.cleanup());

const hold = (db, unit) => doc(db, 'reservations', unit);
const slot = (db, unit) => doc(db, 'reservationSlots', unit);
const key = (db, uid, item) => doc(db, 'studentReservationKeys', uid, 'equipment', item);
const wait = (db, item, uid) => doc(db, 'waitlist', `${item}_${uid}`);
const positions = (db, item) => collection(db, 'waitlistQueues', item, 'positions');
const unitRef = (db, unit) => doc(db, 'equipmentUnits', unit);
const camera = 'Demo Camera';
const ticketA = 'AAAAAAAAAAAAAAAAAAAA';
const ticketB = 'BBBBBBBBBBBBBBBBBBBB';

async function fixture() {
  const n = ++testNumber;
  const prefix = Date.now().toString(36) + n;
  const item = `camera-${prefix}`;
  const a = `student-a-${prefix}`;
  const b = `student-b-${prefix}`;
  const staffUid = `staff-${prefix}`;
  const first = `EQ-${(1000 + n * 2).toString()}`;
  const second = `EQ-${(1001 + n * 2).toString()}`;
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const batch = writeBatch(db);
    batch.set(doc(db, 'users', a), { role: 'student' });
    batch.set(doc(db, 'users', b), { role: 'student' });
    batch.set(doc(db, 'users', staffUid), { role: 'staff' });
    batch.set(doc(db, 'equipment', item), { name: camera, category: 'Cameras' });
    for (const unit of [first, second]) {
      batch.set(unitRef(db, unit), { equipmentId: item, status: 'available' });
    }
    await batch.commit();
  });
  return {
    item, a, b, first, second, staffUid,
    student: env.authenticatedContext(a).firestore(),
    other: env.authenticatedContext(b).firestore(),
    staff: env.authenticatedContext(staffUid).firestore(),
  };
}

function stageHold(db, batch, item, unit, uid, createdAt = serverTimestamp()) {
  batch.set(hold(db, unit), {
    studentUid: uid, equipmentId: item, equipmentName: camera, unitId: unit, createdAt,
  });
  batch.set(slot(db, unit), { equipmentId: item, createdAt });
  batch.set(key(db, uid, item), { unitId: unit, createdAt });
}
function reserve(db, item, unit, uid) {
  const batch = writeBatch(db);
  stageHold(db, batch, item, unit, uid);
  return batch.commit();
}
function join(db, item, uid, ticket) {
  const batch = writeBatch(db);
  batch.set(wait(db, item, uid), {
    equipmentId: item, equipmentName: camera, studentRefId: uid,
    ticketId: ticket, createdAt: serverTimestamp(),
  });
  batch.set(doc(positions(db, item), ticket), { createdAt: serverTimestamp() });
  return batch.commit();
}
function checkout(db, item, unit, uid) {
  const batch = writeBatch(db);
  batch.update(unitRef(db, unit), { status: 'unavailable' });
  batch.delete(hold(db, unit));
  batch.delete(slot(db, unit));
  batch.set(doc(db, 'loans', `loan-${item}-${uid}`), {
    studentUid: uid, studentId: '100000001', studentName: 'Demo Student',
    equipmentId: item, equipmentName: camera, unitId: unit,
    checkedOutAt: serverTimestamp(), returnedAt: null,
  });
  return batch.commit();
}

test('holds are private, live availability is anonymous, and duplicates are refused', async () => {
  const { item, a, b, first, second, student, other, staff } = await fixture();
  await assertSucceeds(reserve(student, item, first, a));
  const mine = await assertSucceeds(getDocs(query(
    collection(student, 'reservations'), where('studentUid', '==', a),
  )));
  assert(mine.docs.some((snapshot) => snapshot.id === first));
  await assertSucceeds(getDoc(hold(staff, first)));
  await assertFails(getDoc(hold(other, first)));
  await assertFails(getDocs(collection(other, 'reservations')));
  const pub = await assertSucceeds(getDoc(slot(other, first)));
  assert.deepEqual(Object.keys(pub.data()).sort(), ['createdAt', 'equipmentId']);
  await assertFails(reserve(other, item, first, b));
  await assertFails(reserve(student, item, second, a));
  await assertFails(deleteDoc(hold(student, first)));

  const cancel = writeBatch(student);
  cancel.delete(hold(student, first));
  cancel.delete(slot(student, first));
  await assertSucceeds(cancel.commit());
  await assertSucceeds(reserve(student, item, second, a));
});

test('the 24-hour deadline releases a unit without a scheduled delete', async () => {
  const { item, a, b, first, other, staff } = await fixture();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const seed = writeBatch(db);
    stageHold(db, seed, item, first, a, Timestamp.fromMillis(Date.now() - 25 * 3600_000));
    await seed.commit();
  });
  await assertSucceeds(reserve(other, item, first, b));
  assert.equal((await getDoc(hold(staff, first))).data().studentUid, b);
});

test('pickup consumes both hold records and only staff can check out', async () => {
  const { item, a, b, first, student, staff } = await fixture();
  await assertSucceeds(reserve(student, item, first, a));
  await assertFails(checkout(student, item, first, a));
  await assertFails(checkout(staff, item, first, b));
  await assertSucceeds(checkout(staff, item, first, a));
  assert.equal((await getDoc(unitRef(staff, first))).data().status, 'unavailable');
  assert.equal((await getDoc(hold(staff, first))).exists(), false);
  assert.equal((await getDoc(slot(staff, first))).exists(), false);
});

test('student queue position uses anonymous tickets; staff can offer a pickup', async () => {
  const { item, a, b, first, student, other, staff } = await fixture();
  await assertSucceeds(join(student, item, a, ticketA));
  await assertSucceeds(join(other, item, b, ticketB));
  await assertFails(getDoc(wait(other, item, a)));
  await assertFails(getDocs(query(collection(other, 'waitlist'), where('equipmentId', '==', item))));
  const own = await assertSucceeds(getDoc(wait(other, item, b)));
  const ahead = () => getCountFromServer(query(
    positions(other, item),
    orderBy('createdAt'), orderBy(documentId()),
    endBefore(own.data().createdAt, ticketB),
  ));
  assert.equal((await assertSucceeds(ahead())).data().count + 1, 2);
  await assertFails(reserve(student, item, first, a));

  const offer = writeBatch(staff);
  stageHold(staff, offer, item, first, a);
  offer.delete(wait(staff, item, a));
  offer.delete(doc(positions(staff, item), ticketA));
  await assertSucceeds(offer.commit());
  assert.equal((await getDoc(wait(staff, item, a))).exists(), false);
  assert.equal((await getDoc(hold(student, first))).data().studentUid, a);
  assert.equal((await assertSucceeds(ahead())).data().count + 1, 1);
});

test('students and staff can edit their own appearance, name, photo, and tutorial', async () => {
  const { a, student, staff, staffUid } = await fixture();
  const studentProfile = doc(student, 'users', a);
  const staffProfile = doc(staff, 'users', staffUid); // No studentId.
  await assertSucceeds(updateDoc(studentProfile, {
    name: 'New student name', profilePhoto: 'eA==', appearance: 'dark', tutorialVersion: 2,
  }));
  await assertSucceeds(updateDoc(staffProfile, { name: 'Updated staff name', appearance: 'light' }));
  await assertSucceeds(updateDoc(studentProfile, { profilePhoto: deleteField() }));
  assert.equal((await getDoc(studentProfile)).data().profilePhoto, undefined);
  await assertFails(updateDoc(doc(staff, 'users', a), { appearance: 'light' }));
  await assertFails(updateDoc(doc(student, 'users', staffUid), { name: 'Another name' }));
});

test('profile updates cannot modify identity or accept malformed settings', async () => {
  const { a, student, staff, staffUid } = await fixture();
  const profile = doc(student, 'users', a);
  await assertFails(updateDoc(profile, { role: 'staff' }));
  await assertFails(updateDoc(profile, { studentId: '100000001' }));
  await assertFails(updateDoc(profile, { email: 'wrong@example.test' }));
  await assertFails(updateDoc(doc(staff, 'users', staffUid), { role: 'student' }));
  await assertFails(updateDoc(profile, { appearance: 'sepia' }));
  await assertFails(updateDoc(profile, { name: '   ' }));
  await assertFails(updateDoc(profile, { name: 'x'.repeat(81) }));
  await assertFails(updateDoc(profile, { profilePhoto: 'x'.repeat(81921) }));
  await assertFails(updateDoc(profile, { profilePhoto: 42 }));
});

test('only the account owner can move their notification read timestamp forward', async () => {
  const { a, student, other } = await fixture();
  const profile = doc(student, 'users', a);
  const past = Timestamp.fromMillis(Date.now() - 5000);
  await assertSucceeds(updateDoc(profile, { notificationsSeenThrough: past }));
  await assertSucceeds(updateDoc(profile, { notificationsSeenThrough: serverTimestamp() }));
  await assertFails(updateDoc(profile, { notificationsSeenThrough: past }));
  await assertFails(updateDoc(profile, {
    notificationsSeenThrough: Timestamp.fromMillis(Date.now() + 60_000),
  }));
  await assertFails(updateDoc(doc(other, 'users', a), { notificationsSeenThrough: serverTimestamp() }));
});

test('a normal new student registration can still claim a unique student ID', async () => {
  const uid = `signup-${Date.now().toString(36)}`;
  const db = env.authenticatedContext(uid).firestore();
  const registration = writeBatch(db);
  registration.set(doc(db, 'studentIds', '100000789'), { uid });
  registration.set(doc(db, 'users', uid), {
    role: 'student', name: 'New Matador', email: 'new@example.test',
    studentId: '100000789', createdAt: serverTimestamp(),
  });
  await assertSucceeds(registration.commit());
  assert.equal((await getDoc(doc(db, 'users', uid))).data().role, 'student');
});
