param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('BackendReadOnly', 'BackendUnified', 'Dashboard', 'Diagnose', 'DiagnoseUnified')]
  [string]$Component
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
if ($Component -eq 'Dashboard') {
  # Leave port 5174 available for the main Optolocum web app on macOS.
  $dashboardPort = if ($IsMacOS) { 5175 } else { 5174 }
  flutter run -d chrome --web-port=$dashboardPort --dart-define=ADMIN_BACKEND_URL=https://localhost:8787 --dart-define=FYP_DEMO_PROJECT=optolocum-f314e --dart-define=FYP_DEMO_MUTATIONS=true --dart-define=FYP_JOB_SOFT_DELETE=true
  exit $LASTEXITCODE
}
# Use the existing private locations by default; environment overrides remain available.
if (-not $env:OPT_DOCUMENT_STORE_ROOT) { $env:OPT_DOCUMENT_STORE_ROOT = Join-Path $HOME 'PrivateOptolocumDocuments' }
if (-not $env:OPT_TLS_ROOT) { $env:OPT_TLS_ROOT = Join-Path $HOME 'PrivateOptolocumTLS' }
if (-not $env:OPT_TLS_PFX) { $env:OPT_TLS_PFX = 'server.pfx' }
foreach ($name in @('OPT_DOCUMENT_STORE_ROOT', 'OPT_TLS_ROOT', 'OPT_TLS_PFX')) {
  if (-not [Environment]::GetEnvironmentVariable($name, 'Process')) { throw "Set $name in this PowerShell session first." }
}
$env:OPT_REAL_PROJECT = 'optolocum-f314e'
$env:OPT_REAL_FIREBASE_MODE = if ($Component -in @('BackendUnified', 'DiagnoseUnified')) { 'unified-active' } else { 'prepare-read-only' }
$env:OPT_HTTPS_BIND = '127.0.0.1'
$env:OPT_HTTPS_HOST = 'localhost'
$env:OPT_HTTPS_ORIGINS = 'http://localhost:5174,http://localhost:5175'
if (-not $env:OPT_HTTPS_ALLOW_NATIVE) { $env:OPT_HTTPS_ALLOW_NATIVE = 'false' }
$secret = Read-Host 'TLS PFX passphrase' -AsSecureString
$secretPtr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
try {
  $env:OPT_TLS_PASSPHRASE = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($secretPtr)
  Push-Location functions
  try {
    if ($Component -in @('Diagnose', 'DiagnoseUnified')) { node diagnose-startup.js } else { node real_server.js }
    $nodeExitCode = $LASTEXITCODE
  } finally { Pop-Location }
} finally {
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secretPtr)
  Remove-Item Env:OPT_TLS_PASSPHRASE -ErrorAction SilentlyContinue
}
exit $nodeExitCode
