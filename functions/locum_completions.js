'use strict';

// Each application is unique per (job, locum). Publish only the total on
// records the receiving owner already has permission to read.
function completionUpdates(docs) {
  const totals = new Map();
  const applications = docs.filter(doc => {
    const { jobId, locumId } = doc.data();
    return typeof jobId === 'string' && jobId && typeof locumId === 'string' &&
      locumId && doc.id === jobId + '_' + locumId;
  });
  for (const doc of applications) {
    const { status, locumId } = doc.data();
    if (status === 'completed') totals.set(locumId, (totals.get(locumId) ?? 0) + 1);
  }
  const changes = [];
  for (const doc of applications) {
    const { locumId, locumsCompleted } = doc.data();
    const count = totals.get(locumId) ?? 0;
    if (locumsCompleted !== count) changes.push({ doc, count });
  }
  return changes;
}

async function syncCompletions(db, docs) {
  const changes = completionUpdates(docs);
  for (let i = 0; i < changes.length; i += 300) {
    const batch = db.batch();
    for (const { doc, count } of changes.slice(i, i + 300)) {
      batch.update(doc.ref, { locumsCompleted: count }, { lastUpdateTime: doc.updateTime });
    }
    await batch.commit();
  }
  return changes.length;
}

function watchCompletions(db) {
  let unsubscribe, retry, pending;
  let running = false;
  let stopped = false;

  function restart(error) {
    if (stopped || retry) return;
    console.error('Retrying completion count sync', error.code ?? 'unknown');
    unsubscribe?.();
    pending = null;
    retry = setTimeout(listen, 10000);
  }

  async function receive(snapshot) {
    pending = snapshot;
    if (running) return;
    running = true;
    try {
      while (pending && !stopped) {
        const current = pending;
        pending = null;
        await syncCompletions(db, current.docs);
      }
    } catch (error) {
      restart(error);
    } finally {
      running = false;
    }
  }

  function listen() {
    retry = null;
    unsubscribe = db.collection('applications').onSnapshot(receive, restart);
  }
  listen();
  return () => {
    stopped = true;
    clearTimeout(retry);
    unsubscribe?.();
  };
}

module.exports = { completionUpdates, syncCompletions, watchCompletions };
