"use strict";
const { FieldValue } = require('firebase-admin/firestore');
const { ManagementError } = require('./management');
const fail = (code, message) => { throw new ManagementError(code, message); };

const { shiftStart } = require('./job_expiry');

async function manageJob({ auth, db, actor, data, demoPolicy, now = Date.now() }) {
  if (!actor || actor.admin !== true) fail('permission-denied', 'Administrator access required.');
  const caller = await auth.getUser(actor.uid);
  if (caller.disabled || caller.customClaims?.admin !== true) fail('permission-denied', 'Administrator authorization is no longer valid.');
  if (!data || Array.isArray(data) || Object.keys(data).some(k => !['jobId', 'action', 'expectedStatus'].includes(k)) ||
      typeof data.jobId !== 'string' || !/^[a-zA-Z0-9_-]{1,128}$/.test(data.jobId) ||
      !['status', 'softDelete', 'restore'].includes(data.action) ||
      (data.action === 'status' && 'expectedStatus' in data) ||
      (data.action !== 'status' && (typeof data.expectedStatus !== 'string' || data.expectedStatus.length > 128)) ||
      (data.action === 'restore' && data.expectedStatus !== 'deleted'))
    fail('invalid-argument', 'Invalid job request.');
  const mutationsEnabled = demoPolicy?.jobSoftDeleteEnabled === true;
  if (data.action !== 'status') {
    if (!mutationsEnabled) fail('failed-precondition', 'Job soft deletion is disabled.');
    if (!Number.isFinite(actor.auth_time) || actor.auth_time > now / 1000 || now / 1000 - actor.auth_time > 300)
      fail('unauthenticated', 'Please sign out and sign in again before changing job status.');
  }
  const ref = db.collection('job_postings').doc(data.jobId);
  return db.runTransaction(async tx => {
    const snap = await tx.get(ref);
    if (!snap.exists) fail('not-found', 'Job posting not found.');
    const status = snap.data().status;
    if (typeof status !== 'string' || !status) fail('failed-precondition', 'Job status requires review.');
    if (data.action === 'status') return { status, mutationsEnabled };
    if (data.action === 'softDelete' && status === 'deleted') fail('failed-precondition', 'This posting is already deleted.');
    if (status !== data.expectedStatus) fail('aborted', 'Job status changed. Refresh before retrying.');
    if (data.action === 'softDelete') {
      tx.update(ref, {
        status: 'deleted', statusBeforeDelete: status,
        deletedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
      });
      return { status: 'deleted', mutationsEnabled: true };
    }

    const previousStatus = snap.data().statusBeforeDelete;
    if (status !== 'deleted' || typeof previousStatus !== 'string' || !previousStatus || previousStatus === 'deleted') {
      fail('failed-precondition', 'The previous posting status is unavailable. It was not restored.');
    }
    let restoredStatus = previousStatus;
    let expiredAt;
    if (previousStatus === 'available') {
      const applications = await tx.get(db.collection('applications').where('jobId', '==', data.jobId));
      const hasAcceptedApplication = applications.docs.some(application =>
        ['accepted', 'hired', 'completed'].includes(application.data().status));
      if (hasAcceptedApplication) restoredStatus = 'filled';
      else {
        const start = shiftStart(snap.data());
        if (!start) fail('failed-precondition', 'The posting schedule cannot be verified. It was not restored.');
        if (start.toMillis() <= now) {
          restoredStatus = 'expired';
          expiredAt = start;
        }
      }
    }
    tx.update(ref, { status: restoredStatus, ...(expiredAt ? { expiredAt } : {}), updatedAt: FieldValue.serverTimestamp() });
    return { status: restoredStatus, mutationsEnabled: true };
  });
}
module.exports = { manageJob };
