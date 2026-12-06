'use strict';
// Fetches the current Firestore release using the existing Firebase CLI login.
const path = require('node:path');
const fs = require('node:fs');
const root = path.join(process.env.APPDATA, 'npm', 'node_modules', 'firebase-tools', 'lib');
async function main() {
  const account = require(path.join(root, 'auth')).getGlobalDefaultAccount();
  if (!account) throw new Error('Firebase CLI login unavailable');
  await require(path.join(root, 'requireAuth')).requireAuth({ ...account });
  const rules = require(path.join(root, 'gcp', 'rules'));
  const releases = await rules.listAllReleases('optolocum-f314e');
  const release = releases.find(r => r.name === 'projects/optolocum-f314e/releases/cloud.firestore');
  if (!release) throw new Error('Default Firestore release not found');
  const files = await rules.getRulesetContent(release.rulesetName);
  if (files.length !== 1 || typeof files[0].content !== 'string') throw new Error('Unexpected rules source');
  fs.writeFileSync(path.join(__dirname, 'deployed-readiness.rules'), files[0].content, { flag: 'wx' });
  console.log(JSON.stringify({ release: release.name, ruleset: release.rulesetName, updated: release.updateTime }));
}
main().catch(e => { console.error(`Rules read failed: ${e.message}`); process.exitCode = 1; });
