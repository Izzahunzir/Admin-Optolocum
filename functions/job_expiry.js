'use strict';
const { FieldValue, Timestamp } = require('firebase-admin/firestore');

function shiftStart(job) {
  const date = job.jobDate instanceof Timestamp ? job.jobDate.toDate() : job.jobDate;
  if (!(date instanceof Date) || !Number.isFinite(date.getTime()) ||
      typeof job.startTime !== 'string' || !/^([01]?\d|2[0-3]):[0-5]\d$/.test(job.startTime)) return null;
  const offset = 8 * 3600000;
  const day = new Date(date.getTime() + offset);
  const [hour, minute] = job.startTime.split(':').map(Number);
  day.setUTCHours(hour, minute, 0, 0);
  return Timestamp.fromMillis(day.getTime() - offset);
}

function dueStart(job, now) {
  if (job?.status !== 'available' || typeof job.clinicOwnerId !== 'string' || !job.clinicOwnerId) return null;
  const start = shiftStart(job);
  return start && start.toMillis() <= now ? start : null;
}

function jobTitle(job) {
  const role = typeof job.role === 'string' ? job.role.trim() : '';
  const place = typeof job.placeName === 'string' ? job.placeName.trim() : '';
  return [role, place].filter(Boolean).join(' at ');
}

async function expireJob(db, ref, now) {
  return db.runTransaction(async tx => {
    // A concurrent hire, edit or deletion may have changed the posting.
    const job = (await tx.get(ref)).data();
    const start = dueStart(job, now);
    if (!start) return;
    const notice = db.collection('notifications').doc('job_expired_' + ref.id);
    const previous = await tx.get(notice);
    tx.update(ref, { status: 'expired', expiredAt: start, updatedAt: FieldValue.serverTimestamp() });
    if (previous.exists) return;
    const title = jobTitle(job);
    tx.create(notice, {
      type: 'job_expired', recipientId: job.clinicOwnerId, senderId: 'system',
      jobId: ref.id, applicationId: '', isRead: false, readAt: null, createdAt: start,
      text: 'Your job posting' + (title ? ' for ' + title : '') +
        ' has expired because the shift has started. It’s no longer accepting applications.',
    });
  });
}

async function expireApplication(db, ref) {
  return db.runTransaction(async tx => {
    const application = (await tx.get(ref)).data();
    if (application?.status !== 'pending') return;
    const { jobId, locumId, clinicOwnerId } = application;
    if (typeof jobId !== 'string' || !jobId || jobId.includes('/') ||
        typeof locumId !== 'string' || !locumId || !clinicOwnerId ||
        ref.id !== jobId + '_' + locumId) return;
    const job = (await tx.get(db.collection('job_postings').doc(jobId))).data();
    if (job?.status !== 'expired' || job.clinicOwnerId !== clinicOwnerId) return;

    const notice = db.collection('notifications').doc('application_expired_' + ref.id);
    const previous = await tx.get(notice);
    const timestamp = FieldValue.serverTimestamp();
    tx.update(ref, {
      status: 'expired', expiredAt: job.expiredAt ?? shiftStart(job) ?? timestamp,
      updatedAt: timestamp,
    });
    if (previous.exists) return;
    const title = jobTitle(job);
    tx.create(notice, {
      type: 'application_expired', recipientId: locumId, senderId: 'system',
      jobId, applicationId: ref.id, isRead: false, readAt: null, createdAt: timestamp,
      text: 'Your application' + (title ? ' for ' + title : '') +
        ' has expired because the shift started before a hiring decision was made.',
    });
  });
}

// Scan pending records independently to catch earlier expiries and interrupted runs.
async function expirePendingApplications(db) {
  const pending = db.collection('applications').where('status', '==', 'pending');
  let cursor;
  do {
    const page = await (cursor ? pending.startAfter(cursor) : pending).limit(100).get();
    const byJob = new Map();
    for (const doc of page.docs) {
      const id = doc.get('jobId');
      if (typeof id !== 'string' || !id || id.includes('/')) continue;
      if (!byJob.has(id)) byJob.set(id, []);
      byJob.get(id).push(doc.ref);
    }
    if (byJob.size) {
      const jobs = await db.getAll(...Array.from(byJob.keys(), id => db.collection('job_postings').doc(id)));
      const refs = jobs.filter(job => job.get('status') === 'expired').flatMap(job => byJob.get(job.id));
      for (let i = 0; i < refs.length; i += 10) {
        await Promise.all(refs.slice(i, i + 10).map(ref => expireApplication(db, ref)));
      }
    }
    cursor = page.size === 100 ? page.docs[99] : null;
  } while (cursor);
}

async function expireOpenJobs(db, now = Date.now()) {
  const open = db.collection('job_postings').where('status', '==', 'available');
  let cursor;
  do {
    const page = await (cursor ? open.startAfter(cursor) : open).limit(100).get();
    const due = page.docs.filter(doc => dueStart(doc.data(), now));
    for (let i = 0; i < due.length; i += 10) {
      await Promise.all(due.slice(i, i + 10).map(doc => expireJob(db, doc.ref, now)));
    }
    cursor = page.size === 100 ? page.docs[99] : null;
  } while (cursor);
  await expirePendingApplications(db);
}

// Start only after the unified server has bound its port. Skip overlapping scans.
function startJobExpiry(db, scan = expireOpenJobs, intervalMs = 300000) {
  let running = false;
  async function tick() {
    if (running) return;
    running = true;
    try {
      await scan(db);
    } catch (error) {
      console.error('Job expiry check failed. Retrying on the next interval.', error.code ?? 'unknown');
    } finally {
      running = false;
    }
  }
  const timer = setInterval(tick, intervalMs);
  timer.unref();
  void tick();
  return () => clearInterval(timer);
}

module.exports = { expireApplication, expirePendingApplications, startJobExpiry, shiftStart, dueStart, expireJob, expireOpenJobs };
