'use strict';
// Real verification writes require an explicit operator-selected mode.
const { validateRealEnvironment } = require('./real_config');
async function main() {
  let stage = 'project, environment and credential-file validation';
  try {
    const config = validateRealEnvironment();
    stage = 'HTTPS configuration';
    const { PORT, parseHttpsConfig, loadTls } = require('./secure_tls');
    const transport = parseHttpsConfig();
    stage = 'TLS directory, PFX or certificate validation';
    const tlsOptions = await loadTls(transport);
    stage = 'private document store initialization';
    const { createLocalDocumentStore } = require('./local_document_store');
    const documentStore = await createLocalDocumentStore({ root: config.root });
    stage = 'Firebase SDK initialization';
    const { initializeApp, applicationDefault } = require('firebase-admin/app');
    const { getAuth } = require('firebase-admin/auth');
    const { getFirestore } = require('firebase-admin/firestore');
    const { createLocalApp } = require('./local_app');
    const firebase = initializeApp({ projectId: config.projectId, credential: applicationDefault() });
    stage = 'backend route initialization';
    const app = createLocalApp({ auth: getAuth(firebase), db: getFirestore(firebase), documentStore,
      realPreparationOnly: true, realVerificationEnabled: config.verificationEnabled, realManagementEnabled: config.managementEnabled, transport, demoPolicy: Object.freeze({ accountMutationsEnabled: config.managementEnabled, jobSoftDeleteEnabled: config.managementEnabled }) });
    const server = require('node:https').createServer(tlsOptions, app);
    server.listen(PORT, transport.bind, () => console.log(`Real Firebase ${config.managementEnabled ? 'unified active' : config.verificationEnabled ? 'verification active' : 'preparation read-only'} HTTPS: ${transport.bind}:${PORT}`));
    if (config.managementEnabled) {
      server.once('listening', () => {
        const stop = require('./job_expiry').startJobExpiry(getFirestore(firebase));
        server.once('close', stop);
        const stopCounts = require('./locum_completions').watchCompletions(getFirestore(firebase));
        server.once('close', stopCounts);
        console.log('Job expiry checks active on startup and every five minutes.');
      });
    }
    server.requestTimeout = 30000; server.headersTimeout = 10000; server.keepAliveTimeout = 5000;
    server.on('error', () => { console.error('Preparation server failed.'); process.exitCode = 1; });
    for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)));
  } catch (_) {
    console.error(`Backend refused to start at: ${stage}. Run DiagnoseUnified or Diagnose for local checks.`);
    process.exitCode = 1;
  }
}
main();
