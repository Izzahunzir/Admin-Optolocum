$ErrorActionPreference = 'Stop'
$root = Join-Path $env:USERPROFILE 'PrivateOptolocumTLS'
$openssl = 'C:\Program Files\Git\usr\bin\openssl.exe'
$certificate = Join-Path $root 'server.crt'
$key = Join-Path $root 'server.key'
$ca = Join-Path $root 'local-ca.crt'
$pfx = Join-Path $root 'server.pfx'
$temporary = Join-Path $root ('.server-pfx-' + [guid]::NewGuid().ToString('N') + '.tmp')
$backup = Join-Path $root ('server-backup-' + [guid]::NewGuid().ToString('N') + '.pfx')

foreach ($file in @($openssl, $certificate, $key, $ca, $pfx)) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw 'A required existing TLS file is missing.' }
}
$acl = Get-Acl -LiteralPath $root
$userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$allowed = @($userSid, 'S-1-5-18', 'S-1-5-32-544')
if (-not $acl.AreAccessRulesProtected) { throw 'The TLS directory ACL must be protected before proceeding.' }
foreach ($entry in $acl.Access) {
  if ($entry.AccessControlType -eq 'Allow' -and $entry.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -notin $allowed) {
    throw 'The TLS directory grants access to an unexpected principal. Correct its ACL before proceeding.'
  }
}
if (-not ($acl.Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq $userSid -and (($_.FileSystemRights -band [Security.AccessControl.FileSystemRights]::FullControl) -eq [Security.AccessControl.FileSystemRights]::FullControl) })) { throw 'Your Windows user needs full control of the TLS directory.' }

& $openssl verify -CAfile $ca $certificate
if ($LASTEXITCODE -ne 0) { throw 'The server certificate is not verified by the existing CA.' }
$certPublic = & $openssl x509 -in $certificate -pubkey -noout
if ($LASTEXITCODE -ne 0) { throw 'Cannot read server certificate.' }
$keyPublic = & $openssl pkey -in $key -pubout
if ($LASTEXITCODE -ne 0 -or ($certPublic -join '') -ne ($keyPublic -join '')) { throw 'The server private key does not match the certificate.' }

try {
  Write-Host 'Enter and confirm a new PFX passphrase at the OpenSSL prompts.'
  & $openssl pkcs12 -export -inkey $key -in $certificate -certfile $ca -out $temporary
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $temporary)) { throw 'PFX export failed; the original was not replaced.' }
  Write-Host 'Enter the new passphrase again to verify the exported PFX.'
  & $openssl pkcs12 -in $temporary -noout
  if ($LASTEXITCODE -ne 0) { throw 'PFX verification failed; the original was not replaced.' }
  Copy-Item -LiteralPath $pfx -Destination $backup -ErrorAction Stop
  Move-Item -LiteralPath $temporary -Destination $pfx -Force -ErrorAction Stop
  Write-Host "PFX replaced. Previous PFX backup: $backup"
} finally {
  if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
}
