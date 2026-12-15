param([Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
if (-not $env:MOTEL_DATABASE_URL -or -not $env:MOTEL_SUPABASE_URL -or -not $env:MOTEL_SERVICE_ROLE_KEY) {
  throw 'Set database URL, Supabase URL and service-role environment values securely on the admin machine.'
}
Get-Command pg_dump,pg_restore,node -ErrorAction Stop | Out-Null
if (Test-Path -LiteralPath $OutputDirectory) { throw 'Choose a NEW backup directory on protected/encrypted storage.' }
$target=[System.IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Path $target | Out-Null
$oldPgDatabase=$env:PGDATABASE
try {
  $env:PGDATABASE=$env:MOTEL_DATABASE_URL
  & pg_dump --format=custom --no-owner --no-acl --file=(Join-Path $target 'database.dump')
  if ($LASTEXITCODE -ne 0) { throw 'Database backup failed. Directory is incomplete.' }
  & pg_restore --list (Join-Path $target 'database.dump') | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Cannot read database archive.' }
  & node (Join-Path $PSScriptRoot 'storage-backup.mjs') backup (Join-Path $target 'storage')
  if ($LASTEXITCODE -ne 0) { throw 'Storage backup failed. Directory is incomplete.' }
  & node (Join-Path $PSScriptRoot 'storage-backup.mjs') verify (Join-Path $target 'storage')
  if ($LASTEXITCODE -ne 0) { throw 'Storage checksum verification failed.' }
  [System.IO.File]::WriteAllText((Join-Path $target 'BACKUP_COMPLETE.txt'),[DateTime]::UtcNow.ToString('o'))
  Write-Host 'Backup archive and Storage checksums verified. Test a full restore separately.'
} finally { $env:PGDATABASE=$oldPgDatabase }
