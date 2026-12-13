'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { Timestamp } = require('firebase-admin/firestore');
const { dueStart, expireJob } = require('./job_expiry');

const start = Date.parse('2026-12-13T09:05:00+08:00');
const job = {
  clinicOwnerId: 'owner', status: 'available', role: 'Optometrist', placeName: 'Vision Care',
  jobDate: Timestamp.fromMillis(Date.parse('2026-12-13T00:00:00+08:00')), startTime: '09:05',
};

test('only open jobs with valid schedules expire at the Malaysian start time', () => {
  assert.equal(dueStart(job, start - 1), null);
  assert.equal(dueStart(job, start).toMillis(), start);
  for (const status of ['deleted', 'filled', 'expired']) {
    assert.equal(dueStart({ ...job, status }, start), null);
  }
  assert.equal(dueStart({ ...job, startTime: '24:00' }, start), null);
});

test('rechecks status and writes one owner notification across retries', async () => {
  const ref = { id: 'job1' };
  let current = { ...job, status: 'filled' };
  const notices = [];
  const db = {
    collection: name => ({ doc: id => name + '/' + id }),
    runTransaction: fn => fn({
      get: key => key === ref ? { data: () => current } : { exists: notices.length > 0 },
      update: (key, fields) => { assert.equal(key, ref); Object.assign(current, fields); },
      create: (key, data) => { assert.equal(key, 'notifications/job_expired_job1'); notices.push(data); },
    }),
  };
  await expireJob(db, ref, start);
  assert.equal(notices.length, 0);
  current.status = 'available';
  await expireJob(db, ref, start);
  await expireJob(db, ref, start);
  assert.equal(current.status, 'expired');
  assert.equal(notices.length, 1);
  assert.equal(notices[0].recipientId, 'owner');
  assert.equal(notices[0].isRead, false);
  assert.match(notices[0].text, /Optometrist at Vision Care has expired because the shift has started/);
});

test('startup scan, periodic checks, overlap prevention and shutdown', async t => {
  t.mock.timers.enable({ apis: ['setInterval'] });
  let scans = 0;
  const stop = require('./job_expiry').startJobExpiry({}, async () => { scans++; });
  assert.equal(scans, 1);
  t.mock.timers.tick(300000);
  assert.equal(scans, 1);
  await Promise.resolve();
  t.mock.timers.tick(300000);
  assert.equal(scans, 2);
  await Promise.resolve();
  stop();
  t.mock.timers.tick(300000);
  assert.equal(scans, 2);
});

test('only pending applications on expired jobs close, with one notice per application', async () => {
  const { expireApplication } = require('./job_expiry');
  const ref = { id: 'job1_locum1' };
  const application = { locumId: 'locum1', jobId: 'job1', clinicOwnerId: 'owner' };
  const posting = { ...job, status: 'expired' };
  const notices = new Map();
  const db = {
    collection: name => ({ doc: id => name + '/' + id }),
    runTransaction: fn => fn({
      get: key => key === ref ? { data: () => application } :
        key === 'job_postings/job1' ? { data: () => posting } : { exists: notices.has(key) },
      update: (key, fields) => { assert.equal(key, ref); Object.assign(application, fields); },
      create: (key, data) => { assert.equal(notices.has(key), false); notices.set(key, data); },
    }),
  };
  for (const status of ['hired', 'rejected', 'completed', 'expired']) {
    application.status = status;
    await expireApplication(db, ref);
    assert.equal(application.status, status);
  }
  application.status = 'pending';
  for (const status of ['available', 'deleted', 'filled']) {
    posting.status = status;
    await expireApplication(db, ref);
    assert.equal(application.status, 'pending');
  }
  assert.equal(notices.size, 0);
  posting.status = 'expired';
  await expireApplication(db, ref);
  await expireApplication(db, ref);
  assert.equal(application.status, 'expired');
  assert.equal(application.expiredAt.toMillis(), start);
  assert.equal(notices.size, 1);
  const notice = notices.get('notifications/application_expired_job1_locum1');
  assert.equal(notice.recipientId, 'locum1');
  assert.equal(notice.applicationId, ref.id);
  assert.equal(notice.type, 'application_expired');
  assert.equal(notice.isRead, false);
  assert.match(notice.text, /Optometrist at Vision Care has expired/);
});
