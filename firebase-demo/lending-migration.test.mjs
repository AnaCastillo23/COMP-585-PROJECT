import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Firestore, Timestamp } from '@google-cloud/firestore';
import { migrateLendingCategories } from './migrate-lending-categories.mjs';

// This integration test is always loopback; it never uses application-default credentials.
process.env.FIRESTORE_EMULATOR_HOST = `127.0.0.1:${Number(process.env.CSUN_TEST_FIRESTORE_PORT ?? 8080)}`;
function demoDatabase(t, suffix) {
  const db = new Firestore({ projectId: `demo-migration-${Date.now().toString(36)}-${suffix}` });
  t.after(() => db.terminate());
  return db;
}

test('migration is read-only by default and preserves existing loans and cross-category waits', async (t) => {
  const db = demoDatabase(t, 'valid');
  const date = Timestamp.now();
  const legacy = db.batch();
  legacy.set(db.doc('equipment/camera'), { category: 'Cameras' });
  legacy.set(db.doc('equipment/mirrorless'), { category: 'Cameras' });
  legacy.set(db.doc('equipment/tripod'), { category: 'Tripods' });
  legacy.set(db.doc('equipment/mic'), { category: 'Audio' });
  legacy.set(db.doc('equipmentUnits/EQ-0001'), { equipmentId: 'camera', status: 'unavailable' });
  legacy.set(db.doc('equipmentUnits/EQ-0002'), { equipmentId: 'mic', status: 'available' });
  legacy.set(db.doc('loans/current'), {
    studentUid: 'borrower', unitId: 'EQ-0001', equipmentId: 'camera', checkedOutAt: date, returnedAt: null,
  });
  legacy.set(db.doc('loans/history'), { category: 'Historical label', returnedAt: date });
  legacy.set(db.doc('reservations/EQ-0002'), { studentUid: 'borrower', equipmentId: 'mic', createdAt: date });
  legacy.set(db.doc('waitlist/mirrorless_borrower'), {
    studentRefId: 'borrower', equipmentId: 'mirrorless', equipmentName: 'Mirrorless', createdAt: date,
  });
  legacy.set(db.doc('waitlist/tripod_borrower'), {
    studentRefId: 'borrower', equipmentId: 'tripod', equipmentName: 'Tripod',
    createdAt: date, ticketId: 'AAAAAAAAAAAAAAAAAAAA',
  });
  legacy.set(db.doc('waitlistQueues/tripod/positions/AAAAAAAAAAAAAAAAAAAA'), { createdAt: date });
  legacy.set(db.doc('waitlistQueues/mirrorless/positions/BBBBBBBBBBBBBBBBBBBB'), { createdAt: date });
  await legacy.commit();

  const audit = await migrateLendingCategories(db);
  assert.deepEqual(audit.issues, []);
  assert.equal(audit.activeLoans, 1);
  assert.equal(audit.activeHolds, 1);
  assert.equal(audit.keptWaitlistEntries, 1);
  assert.equal(audit.forfeitedWaitlistEntries, 1);
  assert.equal(audit.applied, false);
  assert.equal((await db.doc('lendingPolicy/config').get()).exists, false);
  assert.equal((await db.doc('waitlist/mirrorless_borrower').get()).exists, true);

  assert.equal((await migrateLendingCategories(db, { apply: true })).applied, true);
  assert.equal((await db.doc('loans/current').get()).get('category'), 'Cameras');
  assert.equal((await db.doc('loans/history').get()).get('category'), 'Historical label');
  assert.equal((await db.doc('studentLending/borrower/categories/Cameras').get()).get('targetId'), 'current');
  assert.equal((await db.doc('studentLending/borrower/categories/Audio Equipment').get()).get('kind'), 'hold');
  assert.equal((await db.doc('reservationSlots/EQ-0002').get()).get('equipmentId'), 'mic');
  assert.equal((await db.doc('waitlist/mirrorless_borrower').get()).exists, false);
  assert.equal((await db.doc('waitlistQueues/mirrorless/positions/BBBBBBBBBBBBBBBBBBBB').get()).exists, false);
  const kept = (await db.doc('waitlist/tripod_borrower').get()).data();
  assert.equal(kept.ticketId, 'AAAAAAAAAAAAAAAAAAAA');
  const anonymous = (await db.doc(`waitlistPasses/${kept.passId}`).get()).data();
  assert.deepEqual(Object.keys(anonymous).sort(), ['category', 'createdAt', 'revokedAt']);
  assert.deepEqual(await migrateLendingCategories(db, { apply: true }), { alreadyEnabled: true });
});

test('migration refuses two open Camera loans for a single borrower without writing', async (t) => {
  const db = demoDatabase(t, 'dup');
  const seed = db.batch();
  for (const [item, unit] of [['dslr', 'EQ-0001'], ['mirrorless', 'EQ-0002']]) {
    seed.set(db.doc(`equipment/${item}`), { category: 'Cameras' });
    seed.set(db.doc(`equipmentUnits/${unit}`), { equipmentId: item, status: 'unavailable' });
    seed.set(db.doc(`loans/${item}`), {
      studentUid: 'borrower', equipmentId: item, unitId: unit, returnedAt: null, checkedOutAt: Timestamp.now(),
    });
  }
  await seed.commit();
  const result = await migrateLendingCategories(db, { apply: true });
  assert.equal(result.applied, false);
  assert.match(result.issues.join(' '), /conflicts with .* in Cameras/);
  assert.equal((await db.doc('lendingPolicy/config').get()).exists, false);
  assert.equal((await db.doc('loans/dslr').get()).get('category'), undefined);
});
