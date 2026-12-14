import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, deleteField, doc, documentId,
  getDoc, getDocFromServer, getDocs, orderBy, query, runTransaction,
  serverTimestamp, setDoc, Timestamp, updateDoc, where, writeBatch,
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
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const batch = writeBatch(db);
    batch.set(doc(db, 'lendingPolicy/config'), { version: 1 });
    await batch.commit();
  });
});
after(async () => env?.cleanup());

const hold = (db, unit) => doc(db, 'reservations', unit);
const slot = (db, unit) => doc(db, 'reservationSlots', unit);
const lock = (db, uid, category) => doc(db, 'studentLending', uid, 'categories', category);
const pass = (db, id) => doc(db, 'waitlistPasses', id);
const wait = (db, item, uid) => doc(db, 'waitlist', `${item}_${uid}`);
const positions = (db, item) => collection(db, 'waitlistQueues', item, 'positions');
const unitRef = (db, unit) => doc(db, 'equipmentUnits', unit);
const loanRef = (db, unit, uid) => doc(db, 'loans', `loan-${unit}-${uid}`);
const camera = 'Demo Camera';
const passA = 'AAAAAAAAAAAAAAAAAAAA';
const passB = 'BBBBBBBBBBBBBBBBBBBB';
const passAudio = 'CCCCCCCCCCCCCCCCCCCC';
const newPass = 'DDDDDDDDDDDDDDDDDDDD';
const ticket1 = '11111111111111111111';
const ticket2 = '22222222222222222222';
const ticket3 = '33333333333333333333';

async function fixture() {
  const n = ++testNumber;
  const prefix = Date.now().toString(36) + n;
  const item = `camera-${prefix}`;
  const alternate = `other-camera-${prefix}`;
  const sound = `sound-${prefix}`;
  const a = `student-a-${prefix}`;
  const b = `student-b-${prefix}`;
  const staffUid = `staff-${prefix}`;
  const [first, second, otherCamera, audio] = [0, 1, 2, 3].map(
    (offset) => `EQ-${1000 + n * 8 + offset}`,
  );
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const batch = writeBatch(db);
    batch.set(doc(db, 'users', a), { role: 'student' });
    batch.set(doc(db, 'users', b), { role: 'student' });
    batch.set(doc(db, 'users', staffUid), { role: 'staff' });
    for (const [model, category] of [
      [item, 'Cameras'], [alternate, 'Cameras'], [sound, 'Audio'],
    ]) {
      batch.set(doc(db, 'equipment', model), { name: camera, category });
    }
    for (const [unit, equipmentId] of [
      [first, item], [second, item], [otherCamera, alternate], [audio, sound],
    ]) {
      batch.set(unitRef(db, unit), { equipmentId, status: 'available' });
    }
    await batch.commit();
  });
  return {
    item, alternate, sound, a, b, first, second, otherCamera, audio, staffUid,
    student: env.authenticatedContext(a).firestore(),
    other: env.authenticatedContext(b).firestore(),
    staff: env.authenticatedContext(staffUid).firestore(),
  };
}

function setLock(writer, db, uid, category, kind, targetId, changedAt = serverTimestamp()) {
  writer.set(lock(db, uid, category), { kind, targetId, changedAt });
}
function stageHold(db, batch, item, unit, uid, { category = 'Cameras', createdAt = serverTimestamp() } = {}) {
  batch.set(hold(db, unit), {
    studentUid: uid, equipmentId: item, equipmentName: camera, category, unitId: unit, createdAt,
  });
  batch.set(slot(db, unit), { equipmentId: item, createdAt });
  setLock(batch, db, uid, category, 'hold', unit, createdAt);
}
function reserve(db, item, unit, uid, { category, revoke } = {}) {
  const batch = writeBatch(db);
  if (revoke) batch.update(pass(db, revoke), { revokedAt: serverTimestamp() });
  stageHold(db, batch, item, unit, uid, { category });
  return batch.commit();
}
function cancel(db, unit) {
  const batch = writeBatch(db);
  batch.delete(hold(db, unit));
  batch.delete(slot(db, unit));
  return batch.commit();
}
function join(db, item, uid, ticketId, passId, { category = 'Cameras', warm = false, replaceTicket } = {}) {
  const batch = writeBatch(db);
  if (!warm) {
    setLock(batch, db, uid, category, 'queue', passId);
    batch.set(pass(db, passId), { category, createdAt: serverTimestamp(), revokedAt: null });
  }
  if (replaceTicket) batch.delete(doc(positions(db, item), replaceTicket));
  batch.set(wait(db, item, uid), {
    equipmentId: item, equipmentName: camera, studentRefId: uid, category,
    ticketId, passId, createdAt: serverTimestamp(),
  });
  batch.set(doc(positions(db, item), ticketId), { passId, createdAt: serverTimestamp() });
  return batch.commit();
}
function stageCheckout(db, writer, item, unit, uid, {
  category = 'Cameras', consumeHold = false, revoke,
} = {}) {
  writer.update(unitRef(db, unit), { status: 'unavailable' });
  if (consumeHold) {
    writer.delete(hold(db, unit));
    writer.delete(slot(db, unit));
  }
  const loan = loanRef(db, unit, uid);
  writer.set(loan, {
    studentUid: uid, studentId: '100000001', studentName: 'Demo Student',
    equipmentId: item, equipmentName: camera, category, unitId: unit,
    checkedOutAt: serverTimestamp(), returnedAt: null,
  });
  setLock(writer, db, uid, category, 'loan', loan.id);
  if (revoke) writer.update(pass(db, revoke), { revokedAt: serverTimestamp() });
  writer.set(doc(db, 'activity', `activity-${unit}-${uid}`), {
    type: 'Checkout', title: camera, detail: 'Test checkout',
    status: 'Checked out', unitId: unit, at: serverTimestamp(),
  });
}
function checkout(db, item, unit, uid, options) {
  const batch = writeBatch(db);
  stageCheckout(db, batch, item, unit, uid, options);
  return batch.commit();
}
async function activeTickets(db, item) {
  const tickets = (await getDocs(query(
    positions(db, item), orderBy('createdAt'), orderBy(documentId()),
  ))).docs;
  const active = await Promise.all(tickets.map((ticket) => getDoc(pass(db, ticket.data().passId))));
  return tickets.filter((_, i) => active[i].data()?.revokedAt === null).map((ticket) => ticket.id);
}

test('holds are private; one Camera hold blocks another model but not Audio', async () => {
  const { item, alternate, sound, a, b, first, otherCamera, audio, student, other, staff } = await fixture();
  await assertSucceeds(reserve(student, item, first, a));
  const mine = await assertSucceeds(getDocs(query(
    collection(student, 'reservations'), where('studentUid', '==', a),
  )));
  assert(mine.docs.some((snapshot) => snapshot.id === first));
  await assertSucceeds(getDoc(hold(staff, first)));
  await assertFails(getDoc(hold(other, first)));
  await assertFails(getDoc(lock(other, a, 'Cameras')));
  await assertFails(getDocs(collection(other, 'reservations')));
  const pub = await assertSucceeds(getDoc(slot(other, first)));
  assert.deepEqual(Object.keys(pub.data()).sort(), ['createdAt', 'equipmentId']);
  await assertFails(reserve(other, item, first, b));
  await assertFails(reserve(student, alternate, otherCamera, a));
  await assertSucceeds(reserve(student, sound, audio, a, { category: 'Audio Equipment' }));
  await assertFails(deleteDoc(hold(student, first)));
  await assertFails(deleteDoc(slot(staff, first)));
  await assertSucceeds(cancel(student, first));
  await assertSucceeds(reserve(student, alternate, otherCamera, a));
});

test('simultaneous reservations on different camera models cannot both succeed', async () => {
  const { item, alternate, a, first, otherCamera, student } = await fixture();
  const attempts = await Promise.allSettled([
    reserve(student, item, first, a),
    reserve(student, alternate, otherCamera, a),
  ]);
  assert.equal(attempts.filter((attempt) => attempt.status === 'fulfilled').length, 1);
  assert.equal(attempts.find((attempt) => attempt.status === 'rejected').reason.code, 'permission-denied');
});

test('the 24-hour deadline releases the unit and the category', async () => {
  const { item, alternate, a, b, first, otherCamera, student, other, staff } = await fixture();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const seed = writeBatch(db);
    stageHold(db, seed, item, first, a, { createdAt: Timestamp.fromMillis(Date.now() - 25 * 3600_000) });
    await seed.commit();
  });
  await assertSucceeds(reserve(student, alternate, otherCamera, a));
  await assertSucceeds(reserve(other, item, first, b));
  assert.equal((await getDoc(hold(staff, first))).data().studentUid, b);
});

test('pickup consumes both hold records and only staff can check out', async () => {
  const { item, alternate, a, b, first, otherCamera, student, staff } = await fixture();
  await assertSucceeds(reserve(student, item, first, a));
  await assertFails(checkout(student, item, first, a, { consumeHold: true }));
  await assertFails(checkout(staff, item, first, b, { consumeHold: true }));
  await assertFails(checkout(staff, alternate, otherCamera, a));
  await assertSucceeds(checkout(staff, item, first, a, { consumeHold: true }));
  assert.equal((await getDoc(unitRef(staff, first))).data().status, 'unavailable');
  assert.equal((await getDoc(hold(staff, first))).exists(), false);
  assert.equal((await getDoc(slot(staff, first))).exists(), false);
});

test('two different categories check out atomically without taking another student’s hold', async () => {
  const { item, sound, a, b, first, audio, student, other, staff } = await fixture();
  await assertSucceeds(reserve(student, item, first, a));
  await assertSucceeds(reserve(other, sound, audio, b, { category: 'Audio Equipment' }));
  const checkoutBoth = () => runTransaction(staff, async (tx) => {
    const selections = [[item, first, 'Cameras'], [sound, audio, 'Audio Equipment']];
    const held = [];
    for (const [, unit] of selections) {
      assert.equal((await tx.get(unitRef(staff, unit))).data().status, 'available');
      held.push((await tx.get(hold(staff, unit))).exists());
    }
    for (const [i, [model, unit, category]] of selections.entries()) {
      stageCheckout(staff, tx, model, unit, a, { category, consumeHold: held[i] });
    }
  });
  await assertFails(checkoutBoth());
  assert.equal((await getDoc(unitRef(staff, first))).data().status, 'available');
  assert.equal((await getDoc(hold(staff, first))).exists(), true);
  assert.equal((await getDoc(loanRef(staff, first, a))).exists(), false);
  await assertSucceeds(cancel(staff, audio));
  await assertSucceeds(reserve(student, sound, audio, a, { category: 'Audio Equipment' }));
  await assertSucceeds(checkoutBoth());
  for (const unit of [first, audio]) {
    assert.equal((await getDoc(unitRef(staff, unit))).data().status, 'unavailable');
    assert.equal((await getDoc(hold(staff, unit))).exists(), false);
    assert.equal((await getDoc(slot(staff, unit))).exists(), false);
    assert.equal((await getDoc(loanRef(staff, unit, a))).data().studentUid, a);
  }
});

test('same-category basket and a second walk-in are refused until return', async () => {
  const { item, alternate, sound, a, first, otherCamera, audio, student, staff } = await fixture();
  const basket = writeBatch(staff);
  stageCheckout(staff, basket, item, first, a);
  stageCheckout(staff, basket, alternate, otherCamera, a);
  await assertFails(basket.commit());
  assert.equal((await getDoc(loanRef(staff, first, a))).exists(), false);
  await assertFails(checkout(staff, item, first, a, { category: 'Tripods' }));
  await assertSucceeds(checkout(staff, item, first, a));
  await assertFails(reserve(student, alternate, otherCamera, a));
  await assertFails(join(student, alternate, a, ticket1, passA));
  await assertFails(checkout(staff, alternate, otherCamera, a));
  await assertSucceeds(reserve(student, sound, audio, a, { category: 'Audio Equipment' }));
  const returned = writeBatch(staff);
  returned.update(loanRef(staff, first, a), { returnedAt: serverTimestamp() });
  returned.update(unitRef(staff, first), { status: 'available' });
  await assertSucceeds(returned.commit());
  await assertSucceeds(reserve(student, alternate, otherCamera, a));
});

test('an offered Camera forfeits both camera-model waits, not Audio; cancellation cannot restore them', async () => {
  const { item, alternate, sound, a, b, first, student, other, staff } = await fixture();
  // Pass IDs are globally unique in one database.
  const [camA, camB, micA, camNext] = [passA, passB, passAudio, newPass];
  await assertSucceeds(join(student, item, a, ticket1, camA));
  await assertSucceeds(join(student, alternate, a, ticket1, camA, { warm: true }));
  await assertSucceeds(join(other, alternate, b, ticket2, camB));
  await assertSucceeds(join(student, sound, a, ticket1, micA, { category: 'Audio Equipment' }));
  await assertFails(getDoc(wait(other, item, a)));
  await assertFails(getDocs(query(collection(other, 'waitlist'), where('equipmentId', '==', item))));
  assert.deepEqual(await activeTickets(other, alternate), [ticket1, ticket2]);
  await assertFails(reserve(staff, item, first, a)); // Cannot leave the pass active.
  await assertSucceeds(reserve(staff, item, first, a, { revoke: camA }));
  assert.deepEqual(await activeTickets(other, item), []);
  assert.deepEqual(await activeTickets(other, alternate), [ticket2]);
  assert.deepEqual(await activeTickets(other, sound), [ticket1]);
  assert.deepEqual(Object.keys((await getDoc(pass(other, camA))).data()).sort(),
    ['category', 'createdAt', 'revokedAt']);
  await assertSucceeds(cancel(staff, first));
  await assertFails(updateDoc(pass(student, camA), { revokedAt: null }));
  assert.deepEqual(await activeTickets(other, alternate), [ticket2]);
  await assertSucceeds(join(student, alternate, a, ticket3, camNext, { replaceTicket: ticket1 }));
  assert.deepEqual(await activeTickets(other, alternate), [ticket2, ticket3]);
  const remove = writeBatch(staff);
  remove.delete(wait(staff, alternate, a));
  remove.delete(doc(positions(staff, alternate), ticket3));
  await assertSucceeds(remove.commit());
  assert.deepEqual(await activeTickets(other, alternate), [ticket2]);
});

test('walk-in checkout revokes queue positions in both selected categories', async () => {
  const { item, sound, a, first, audio, student, staff } = await fixture();
  const cam = 'EEEEEEEEEEEEEEEEEEEE';
  const mic = 'FFFFFFFFFFFFFFFFFFFF';
  await assertSucceeds(join(student, item, a, ticket1, cam));
  await assertSucceeds(join(student, sound, a, ticket1, mic, { category: 'Audio Equipment' }));
  const basket = writeBatch(staff);
  stageCheckout(staff, basket, item, first, a, { revoke: cam });
  stageCheckout(staff, basket, sound, audio, a, { category: 'Audio Equipment', revoke: mic });
  await assertSucceeds(basket.commit());
  assert.deepEqual(await activeTickets(student, item), []);
  assert.deepEqual(await activeTickets(student, sound), []);
});

test('a student’s direct reservation forfeits their own category pass', async () => {
  const { item, alternate, a, first, otherCamera, student, other } = await fixture();
  const cam = 'GGGGGGGGGGGGGGGGGGGG';
  await assertSucceeds(join(student, alternate, a, ticket1, cam));
  await assertFails(reserve(student, alternate, otherCamera, a, { revoke: cam }));
  await assertFails(updateDoc(pass(other, cam), { revokedAt: serverTimestamp() }));
  await assertSucceeds(reserve(student, item, first, a, { revoke: cam }));
  assert.deepEqual(await activeTickets(student, item), []);
  assert.deepEqual(await activeTickets(student, alternate), []);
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

test('staff theme and notification cursor persist without a student ID', async () => {
  const { staff, staffUid } = await fixture();
  const profile = doc(staff, 'users', staffUid);
  const seen = Timestamp.fromMillis(Date.now() - 5000);
  await assertSucceeds(updateDoc(profile, { appearance: 'dark' }));
  await assertSucceeds(updateDoc(profile, { notificationsSeenThrough: seen }));
  const reloaded = env.authenticatedContext(staffUid).firestore();
  const saved = await getDocFromServer(doc(reloaded, 'users', staffUid));
  assert.equal(saved.data().appearance, 'dark');
  assert(saved.data().notificationsSeenThrough.isEqual(seen));
  assert.equal(saved.data().studentId, undefined);
});

test('notification dismissals sync privately for both staff and students', async () => {
  const { student, a, other, b, staff, staffUid } = await fixture();
  const inbox = (db, uid) => collection(db, 'users', uid, 'notificationDismissals');
  const entry = (db, uid) => doc(inbox(db, uid), 'event_same_notification');
  const cursor = (db, uid) => doc(inbox(db, uid), 'clearAll');
  const time = Timestamp.fromMillis(Date.now() - 3000);

  for (const [account, uid] of [[student, a], [staff, staffUid]]) {
    await assertSucceeds(setDoc(entry(account, uid), { dismissed: true }));
    await assertSucceeds(setDoc(entry(account, uid), { dismissed: true }));
    await assertSucceeds(setDoc(cursor(account, uid), { through: time }));
    const reloaded = env.authenticatedContext(uid).firestore();
    assert.equal((await getDocs(inbox(reloaded, uid))).size, 2);
    assert.equal((await getDocFromServer(entry(reloaded, uid))).data().dismissed, true);
    assert((await getDocFromServer(cursor(reloaded, uid))).data().through.isEqual(time));
  }

  // Staff can read student profiles, but never their private dismissal state.
  await assertFails(getDocs(inbox(staff, a)));
  await assertFails(getDoc(entry(student, staffUid)));
  await assertFails(setDoc(entry(staff, a), { dismissed: true }));
  await assertFails(setDoc(entry(other, a), { dismissed: true }));
  await assertFails(setDoc(cursor(student, b), { through: time }));
  await assertFails(getDocs(inbox(env.unauthenticatedContext().firestore(), a)));
});

test('clear-all cursors can only advance to a real, non-future timestamp', async () => {
  const { student, a } = await fixture();
  const inbox = collection(student, 'users', a, 'notificationDismissals');
  const cursor = doc(inbox, 'clearAll');
  const now = Date.now();
  const earlier = Timestamp.fromMillis(now - 10_000);
  const newer = Timestamp.fromMillis(now - 5000);
  await assertSucceeds(setDoc(cursor, { through: earlier }));
  await assertSucceeds(setDoc(cursor, { through: newer }));
  await assertFails(setDoc(cursor, { through: earlier }));
  await assertFails(setDoc(cursor, { through: Timestamp.fromMillis(now + 60_000) }));
  await assertFails(setDoc(cursor, { through: 'today' }));
  await assertFails(setDoc(doc(inbox, 'event_invalid'), { dismissed: false }));
  await assertFails(setDoc(doc(inbox, 'event_invalid'), { dismissed: true, loanId: 'unrelated' }));
  await assertFails(setDoc(doc(inbox, 'unknown'), { dismissed: true }));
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
