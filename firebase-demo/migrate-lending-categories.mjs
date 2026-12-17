import { Firestore, Timestamp } from '@google-cloud/firestore';
import { pathToFileURL } from 'node:url';

const groups = new Set([
  'Cameras', 'Camera Accessories', 'Accessory Kits', 'Audio Equipment',
  'Lighting Equipment', 'Tripods', 'Green/Black Screens', 'Adapters',
  'Sewing/Fiber Crafts', 'Virtual Reality', 'Stabilizers', 'Computers',
]);
const categoryOf = (category) =>
  category === 'Audio' ? 'Audio Equipment' : category === 'Lighting' ? 'Lighting Equipment' : category;
const identifier = (value) => typeof value === 'string' && value.length > 0 && !value.includes('/');
const ticketId = (value) => typeof value === 'string' && /^[A-Za-z0-9]{20}$/.test(value);
const validTime = (value) => value instanceof Timestamp;
const expiryMs = 24 * 60 * 60 * 1000;

/**
 * Backfill existing Firestore records before the clients can make new claims.
 * Read-only unless apply is explicitly selected. No history is rewritten.
 */
export async function migrateLendingCategories(db, { apply = false } = {}) {
  // Analyze inside the write transaction too, so concurrent changes cannot
  // sneak between the preflight and the policy marker.
  const migrate = async (tx) => {
    const read = (ref) => tx ? tx.get(ref) : ref.get();
    const config = db.doc('lendingPolicy/config');
    const prior = await read(config);
    if (prior.exists) {
      if (prior.get('version') !== 1) throw new Error('Unexpected lending policy version. Nothing was changed.');
      return { alreadyEnabled: true };
    }

    const [models, units, loans, holds, slots, waitlist, tickets] = await Promise.all([
      read(db.collection('equipment').select('category')),
      read(db.collection('equipmentUnits').select('equipmentId', 'status')),
      read(db.collection('loans').where('returnedAt', '==', null)),
      read(db.collection('reservations')),
      read(db.collection('reservationSlots')),
      read(db.collection('waitlist')),
      read(db.collectionGroup('positions')),
    ]);
    const now = Date.now();
    const groupByModel = new Map(models.docs.map((row) => [row.id, categoryOf(row.get('category'))]));
    const unitById = new Map(units.docs.map((row) => [row.id, row.data()]));
    const slotById = new Map(slots.docs.map((row) => [row.id, row]));
    const writes = new Map();
    const occupied = new Map();
    const currentPasses = new Map();
    const keptTickets = new Set();
    const diagnostics = [];
    const stats = { activeLoans: 0, activeHolds: 0, keptWaitlistEntries: 0,
      forfeitedWaitlistEntries: 0, orphanedTickets: 0, writes: 0 };
    const issue = (row, reason) => diagnostics.push(`${row.ref.path}: ${reason}`);
    const stage = (ref, data, merge = false) => writes.set(ref.path, { ref, data, merge });
    const groupLock = (uid, category) => db.collection('studentLending').doc(uid)
      .collection('categories').doc(category.replaceAll('/', '-'));

    const claim = (row, kind, targetId, data, timestamp) => {
      const category = groupByModel.get(data.equipmentId);
      if (!identifier(data.studentUid) || !groups.has(category) || !validTime(timestamp)) {
        issue(row, 'missing a valid borrower, catalog category, or timestamp.');
        return;
      }
      const ref = groupLock(data.studentUid, category);
      if (occupied.has(ref.path)) {
        issue(row, `conflicts with ${occupied.get(ref.path)} in ${category}. Resolve the active records first.`);
        return;
      }
      occupied.set(ref.path, row.ref.path);
      stage(row.ref, { category }, true);
      stage(ref, { kind, targetId, changedAt: timestamp });
    };

    for (const row of loans.docs) {
      const data = row.data();
      const unit = unitById.get(data.unitId);
      if (!unit || unit.equipmentId !== data.equipmentId ||
          !['unavailable', 'maintenance'].includes(unit.status)) {
        issue(row, 'open loan has no matching checked-out/maintenance unit.');
        continue;
      }
      stats.activeLoans++;
      claim(row, 'loan', row.id, data, data.checkedOutAt);
    }
    for (const row of holds.docs) {
      const data = row.data();
      if (!validTime(data.createdAt)) {
        issue(row, 'reservation has no valid creation timestamp.');
        continue;
      }
      if (data.createdAt.toMillis() + expiryMs <= now) continue;
      const unit = unitById.get(row.id);
      if (!unit || unit.status !== 'available' || unit.equipmentId !== data.equipmentId) {
        issue(row, 'live reservation has no matching available unit.');
        continue;
      }
      const slot = slotById.get(row.id);
      if (slot && (slot.get('equipmentId') !== data.equipmentId ||
          !validTime(slot.get('createdAt')) ||
          !data.createdAt.isEqual(slot.get('createdAt')))) {
        issue(row, 'reservation and its availability slot disagree.');
        continue;
      }
      if (!slot) stage(db.doc(`reservationSlots/${row.id}`), {
        equipmentId: data.equipmentId, createdAt: data.createdAt,
      });
      stats.activeHolds++;
      claim(row, 'hold', row.id, data, data.createdAt);
    }

    for (const row of waitlist.docs) {
      const data = row.data();
      const category = groupByModel.get(data.equipmentId);
      if (!identifier(data.studentRefId) || !groups.has(category) || !validTime(data.createdAt)
          || row.id !== `${data.equipmentId}_${data.studentRefId}`) {
        issue(row, 'waitlist entry has no valid model, borrower, timestamp, or matching ID.');
        continue;
      }
      const ref = groupLock(data.studentRefId, category);
      if (occupied.has(ref.path)) {
        stats.forfeitedWaitlistEntries++;
        stage(row.ref, null);
        continue;
      }
      let pass = currentPasses.get(ref.path);
      if (!pass) {
        pass = db.collection('waitlistPasses').doc();
        currentPasses.set(ref.path, pass);
        stage(pass, { category, createdAt: Timestamp.now(), revokedAt: null });
        stage(ref, { kind: 'queue', targetId: pass.id, changedAt: Timestamp.now() });
      }
      const queue = db.collection('waitlistQueues').doc(data.equipmentId).collection('positions');
      const existingTicket = ticketId(data.ticketId) ? queue.doc(data.ticketId) : null;
      const ticket = existingTicket && !keptTickets.has(existingTicket.path) ? existingTicket : queue.doc();
      keptTickets.add(ticket.path);
      stats.keptWaitlistEntries++;
      stage(row.ref, {
        equipmentId: data.equipmentId, equipmentName: data.equipmentName ?? data.equipmentId,
        studentRefId: data.studentRefId, category, createdAt: data.createdAt,
        passId: pass.id, ticketId: ticket.id,
      });
      stage(ticket, { createdAt: data.createdAt, passId: pass.id });
    }

    for (const ticket of tickets.docs) {
      if (!/^waitlistQueues\/[^/]+\/positions\/[^/]+$/.test(ticket.ref.path)
          || keptTickets.has(ticket.ref.path)) continue;
      stats.orphanedTickets++;
      stage(ticket.ref, null);
    }

    stage(config, { version: 1 });
    stats.writes = writes.size;
    if (writes.size > 400) {
      diagnostics.push('More than 400 writes would be needed. This tool will not split a live migration.');
    }
    if (tx && !diagnostics.length) {
      for (const { ref, data, merge } of writes.values()) {
        if (data === null) tx.delete(ref);
        else tx.set(ref, data, { merge });
      }
    }
    return { ...stats, issues: diagnostics, applied: apply && diagnostics.length === 0 };
  };

  return apply ? db.runTransaction(migrate) : migrate(null);
}

async function main() {
  const args = process.argv.slice(2);
  const project = args.find((arg) => arg.startsWith('--project='))?.slice('--project='.length);
  const confirm = args.find((arg) => arg.startsWith('--confirm-project='))?.slice('--confirm-project='.length);
  const apply = args.includes('--apply');
  const emulator = process.env.FIRESTORE_EMULATOR_HOST;
  if (!project || !/^[a-z][a-z0-9-]{4,29}$/.test(project)
      || args.some((arg) => !['--apply', `--project=${project}`, `--confirm-project=${confirm}`].includes(arg))
      || (apply && confirm !== project)) {
    throw new Error('Use --project=PROJECT_ID for a read-only audit. Writes additionally require --apply --confirm-project=PROJECT_ID.');
  }
  if ((emulator && (!/^127\.0\.0\.1:[0-9]+$/.test(emulator) || !project.startsWith('demo-')))
      || (!emulator && project.startsWith('demo-'))) {
    throw new Error('Use only a loopback Firestore emulator with a demo-* project, or an explicitly named cloud project.');
  }
  console.log(`${apply ? 'Migration' : 'Read-only audit'} for ${project}${emulator ? ' (emulator)' : ''}.`);
  const db = new Firestore({ projectId: project });
  try {
    const result = await migrateLendingCategories(db, { apply });
    console.log(JSON.stringify(result, null, 2));
    if (result.issues?.length) {
      console.error('Resolve these items before migration. Nothing was changed.');
      process.exitCode = 1;
    }
  } finally {
    await db.terminate();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
