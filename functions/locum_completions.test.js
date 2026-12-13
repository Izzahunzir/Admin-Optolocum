'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { completionUpdates, syncCompletions } = require('./locum_completions');

function application(jobId, locumId, status, locumsCompleted) {
  const id = jobId + '_' + locumId;
  return { id, ref: id, updateTime: 10, data: () => ({ jobId, locumId, status, locumsCompleted }) };
}

test('counts only completed jobs across clinics and isolates locums', () => {
  const docs = ['completed', 'completed', 'pending', 'expired', 'rejected', 'hired']
    .map((status, i) => application('clinic' + i, 'a', status));
  docs.push(application('other', 'b', 'pending'));
  assert.deepEqual(completionUpdates(docs).map(x => x.count), [2, 2, 2, 2, 2, 2, 0]);
});

test('new applications inherit the total and subsequent syncs do not double count', async () => {
  const writes = [];
  const db = { batch: () => ({ update: (...args) => writes.push(args), commit: async () => {} }) };
  const done = application('one', 'a', 'completed', 1);
  await syncCompletions(db, [done, application('two', 'a', 'pending')]);
  assert.deepEqual(writes, [['two_a', { locumsCompleted: 1 }, { lastUpdateTime: 10 }]]);
  assert.equal(await syncCompletions(db, [done, application('two', 'a', 'pending', 1)]), 0);
  assert.equal(await syncCompletions(db, [done, application('two', 'a', 'completed', 1)]), 2);
});
