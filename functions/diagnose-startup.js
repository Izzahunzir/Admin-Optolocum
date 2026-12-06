'use strict';
// Local-only startup checks; never print credential, path, secret, or SDK errors.
const fs = require('node:fs/promises');
const path = require('node:path');
const { validateRealEnvironment } = require('./real_config');
const { parseHttpsConfig, loadTls } = require('./secure_tls');
const { validateRoot } = require('./local_document_store');
const forbidden = [path.resolve(__dirname, '..', '..')];
let failures = 0;
async function check(label, action, explain) {
  try { await action(); console.log(`PASS ${label}`); }
  catch (error) { failures++; console.log(`FAIL ${label}: ${explain(error)}`); }
}
const knownConfig = new Set([
  'Explicit real Firebase preparation mode and exact project are required.',
  'Remove emulator or endpoint overrides before starting the local Firebase server.',
  'Remove diagnostic logging settings before starting the local Firebase server.',
  'Conflicting Firebase project configuration.',
  'Local ADC credential file is unavailable. Configure an existing approved server credential in this terminal; no Firebase request was made.',
  'Invalid Firebase configuration.', 'Conflicting Firebase configuration.',
  'An absolute private document store root is required.',
]);
(async () => {
  const env = process.env;
  const forbiddenNames = Object.keys(env).filter(k => env[k] && (k.includes('EMULATOR') || k.startsWith('CLOUDSDK_API_ENDPOINT_OVERRIDES_') || ['DEBUG', 'NODE_DEBUG', 'GRPC_TRACE', 'GOOGLE_SDK_NODE_LOGGING'].includes(k)));
  if (forbiddenNames.length) console.log(`Blocked environment variable names: ${forbiddenNames.join(', ')}`);
  await check('Project, environment and credential file', () => validateRealEnvironment(), e => knownConfig.has(e.message) ? e.message : 'Configuration validation failed.');
  await check('ADC credential configuration', async () => {
    const { GoogleAuth } = require('google-auth-library');
    await new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/cloud-platform'] }).getClient();
  }, () => 'The ADC credential could not be loaded. Check the existing credential file and its permissions.');
  let config;
  await check('HTTPS configuration and passphrase length', () => { config = parseHttpsConfig(); }, () => 'Check the HTTPS settings and ensure the passphrase has at least 12 characters.');
  await check('Private document directory and ACL', () => validateRoot(env.OPT_DOCUMENT_STORE_ROOT, forbidden), () => 'Directory path or ACL validation failed. It must be outside the repository with protected permissions for your user, SYSTEM and Administrators.');
  await check('Existing document store key', async () => {
    const file = path.join(env.OPT_DOCUMENT_STORE_ROOT, '.store-key');
    const info = await fs.lstat(file);
    if (!info.isFile() || info.isSymbolicLink() || info.size !== 32) throw Error();
    await fs.access(file, require('node:fs').constants.R_OK);
  }, () => 'The existing store key is missing, unreadable, or invalid. Do not replace it; investigate the private document directory.');
  if (config) {
    await check('Private TLS directory and ACL', () => validateRoot(config.root, forbidden), () => 'Directory path or ACL validation failed. It must be outside the repository with protected permissions for your user, SYSTEM and Administrators.');
    await check('PFX, its ACL, passphrase and certificate', () => loadTls(config), e => {
      if (e.message === 'TLS key file ACL is not private.') return 'The PFX file grants access to an unexpected principal.';
      if (e.message === 'TLS certificate is expired or does not match the configured host SAN.') return 'The certificate is expired, not yet valid, or does not match localhost.';
      if (e.code === 'ENOENT') return 'The configured TLS directory or PFX file is missing.';
      if (e.message === 'Private storage Windows ACL is not restricted to the service user, SYSTEM and Administrators.') return 'The TLS directory ACL failed validation.';
      return 'PFX validation failed: check the PFX file and passphrase; no certificate was changed.';
    });
  } else console.log('SKIP TLS checks: HTTPS configuration failed.');
  await check('Backend route construction for selected mode', () => {
    const { createLocalApp } = require('./local_app');
    const enabled = env.OPT_REAL_FIREBASE_MODE === 'unified-active';
    createLocalApp({ auth: {}, db: {}, documentStore: { put() {} }, realPreparationOnly: true,
      realVerificationEnabled: enabled, realManagementEnabled: enabled,
      transport: { hosts: ['localhost:8787'], origins: ['http://localhost:5174'], allowNative: false },
      demoPolicy: { accountMutationsEnabled: enabled, jobSoftDeleteEnabled: enabled } });
  }, () => 'Backend route construction failed. Check the installed backend dependencies.');
  console.log('ADC is loaded locally; Firebase connectivity, credential validity and IAM permissions are not checked.');
  console.log('No server was started and no Firebase records were changed.');
  process.exitCode = failures ? 1 : 0;
})().catch(() => { console.error('Diagnostic could not complete.'); process.exitCode = 1; });
