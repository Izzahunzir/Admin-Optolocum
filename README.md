# Admin-Optolocum

Flutter admin dashboard for the Optolocum FYP, with Dashboard, Locum Accounts,
Practice Owner Accounts, Job Postings and Reports pages.

Locum and Practice Owner accounts support supervised Disable/Enable through a
local Node.js backend and Firebase Authentication. Account tables show status and
have no Delete button. Search, pagination and verification workflows are retained.

See [functions/FYP_DEMO.md](functions/FYP_DEMO.md) for the local demo workflow and
[functions/README.md](functions/README.md) for backend entry points and tests.
Credentials and actual account selectors belong outside source control.

Run flutter test and flutter analyze for Flutter validation. Run npm.cmd test in
functions for offline backend tests. The isolated emulator suite is documented in
[functions/emulator/README.md](functions/emulator/README.md).

Job Posting soft deletion is implemented behind separate default-OFF gates.
It retains the job and application history. See
[functions/JOB_SOFT_DELETE.md](functions/JOB_SOFT_DELETE.md) for validation and
undeployed rules proposals.

The seven approved obsolete files were removed after dependency review.
See [functions/FYP_CLEANUP_REVIEW.md](functions/FYP_CLEANUP_REVIEW.md) for the
cleanup record and retained dependencies.

## Real Firebase unified startup

`start-admin.ps1` uses the existing private TLS certificate, private document
store and application-default credentials. It defaults to
`$env:USERPROFILE\PrivateOptolocumDocuments`,
`$env:USERPROFILE\PrivateOptolocumTLS`, and `server.pfx`. Set
`GOOGLE_APPLICATION_CREDENTIALS` only if the existing ADC requires it. These
paths and credentials must remain outside the repository. The certificate must
be trusted by Chrome and valid for localhost. See
[secure local connectivity](functions/SECURE_LOCAL_CONNECTIVITY.md) for TLS
and credential prerequisites.

In the backend PowerShell window:

```powershell
cd C:\Users\unzir\Desktop\MobileApp\Admin-Optolocum
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\start-admin.ps1 BackendReadOnly
```

The script does not create credentials or configure Firebase permissions. The
process-scoped execution policy applies only to this invocation.

Start the read-only server with the command above.
After explicit approval of live activation and verification of the effective
rules and account records, replace `BackendReadOnly` with `BackendUnified`.
Unified mode enables verification, account transitions and job soft deletion
at once. It also retains the existing enrollment and applicant routes from
verification-active mode. In a second PowerShell window run
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\start-admin.ps1 Dashboard`. The script prompts for the TLS passphrase;
it does not store it. Optional USB native clients require setting
`OPT_HTTPS_ALLOW_NATIVE=true` before starting the backend.

The dashboard counts profile documents, available jobs and pending applications;
account counts are not enabled-account counts. Recent Job Postings is a list of
postings, not an audit trail of administrative actions. Offline tests do not
establish deployed rules, IAM permissions, live account readiness or Main app
configuration. Confirm these before live activation.

Main Optolocum must be built with `OPT_REAL_BACKEND=true` and an
`OPT_BACKEND_URL` reachable over trusted HTTPS by that device. Its session
validation and application transaction are present in the checked-out source,
but a client check alone does not protect direct Firestore requests or existing
sessions. The recorded job rules release protects job deletion and application
creation, but its account-access enforcement is not established. Review the
actual deployed rules and require trusted active access on every relevant
client operation before relying on account disablement. Rules changes and live
activation require separate approval; do not deploy a complete candidate rules
file without merging and reviewing the current production rules.
