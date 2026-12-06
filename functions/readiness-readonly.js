'use strict';
// Read-only readiness checks. Never prints identifiers or credentials.
const { initializeApp, applicationDefault } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { validAccess } = require('./access_schema');
async function main() {
  const app = initializeApp({ projectId: 'optolocum-f314e', credential: applicationDefault() });
  const auth = getAuth(app), db = getFirestore(app);
  const [users, locums, owners, assignments, access] = await Promise.all([
    auth.listUsers(1000), db.collection('locum_profiles').select().get(),
    db.collection('practice_owner_profiles').select().get(),
    db.collection('account_management').get(), db.collection('account_access').get(),
  ]);
  const identities = new Map(users.users.map(u => [u.uid, u]));
  const assigned = new Map(assignments.docs.map(d => [d.id, d.data()]));
  const records = new Map(access.docs.map(d => [d.id, d.data()]));
  const counts = { locum: locums.size, practiceOwner: owners.size, ready: 0, requiresReview: 0 };
  for (const [kind, profiles] of [['locum', locums], ['practice_owner', owners]]) {
    for (const profile of profiles.docs) {
      const user = identities.get(profile.id), assignment = assigned.get(profile.id), record = records.get(profile.id);
      if (user && !user.customClaims?.admin && assignment?.trustedAccountType === kind && record && validAccess(record) &&
          !record.operation && record.state === (user.disabled ? 'disabled' : 'active')) counts.ready++;
      else counts.requiresReview++;
    }
  }
  console.log(JSON.stringify({ firestoreAndAuthRead: 'ok', usersPageComplete: !users.pageToken, counts }));
  const { GoogleAuth } = require('google-auth-library');
  const client = await new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/cloud-platform'] }).getClient();
  const requested = ['datastore.entities.get', 'datastore.entities.list', 'datastore.entities.update',
    'firebaseauth.users.get', 'firebaseauth.users.update'];
  try {
    const response = await client.request({ url: 'https://cloudresourcemanager.googleapis.com/v1/projects/optolocum-f314e:testIamPermissions',
      method: 'POST', data: { permissions: requested } });
    const granted = response.data.permissions || [];
    console.log(JSON.stringify({ permissionProbe: Object.fromEntries(requested.map(p => [p, granted.includes(p)])) }));
  } catch (e) { console.log(JSON.stringify({ permissionProbe: 'unavailable', status: e.response?.status || null })); }
  await db.terminate();
}
main().catch(e => { console.error(`Read-only readiness check failed: ${e.code || 'unavailable'}`); process.exitCode = 1; });
