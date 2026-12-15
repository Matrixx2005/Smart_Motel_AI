param(
  [ValidateSet('Plan','Fresh','Upgrade')][string]$Mode = 'Plan',
  [string]$DatabaseUrl = $env:MOTEL_DATABASE_URL,
  [switch]$BackupConfirmed
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$dbRoot = Join-Path $projectRoot 'database'
$manifest = Get-Content (Join-Path $dbRoot 'migration_manifest.json') -Raw | ConvertFrom-Json
if ($Mode -eq 'Plan') {
  Write-Host "Release $($manifest.version)"
  Write-Host 'Fresh database order:'
  $manifest.fresh_install | ForEach-Object { Write-Host "  $_" }
  Write-Host 'Existing tenant_accounts installation upgrade: upgrade_from_tenant_accounts manifest route.'
  exit 0
}
if (-not $BackupConfirmed) { throw 'Create and verify a DB + Storage backup, then supply -BackupConfirmed.' }
if ([string]::IsNullOrWhiteSpace($DatabaseUrl)) { throw 'Set MOTEL_DATABASE_URL to a PostgreSQL connection string; do not put passwords in scripts.' }
Get-Command psql -ErrorAction Stop | Out-Null
$files = if ($Mode -eq 'Fresh') { $manifest.fresh_install } else { $manifest.upgrade_from_tenant_accounts }
# Connection string stays in child environment, outside process argument listings/logs.
$previousPgDatabase = $env:PGDATABASE
$env:PGDATABASE = $DatabaseUrl
try {
  & psql -X --set=ON_ERROR_STOP=1 -c "create table if not exists public.app_schema_migrations(version text primary key, checksum text not null, applied_at timestamptz not null default now()); revoke all on public.app_schema_migrations from anon,authenticated;"
  if ($LASTEXITCODE -ne 0) { throw 'Cannot initialize migration ledger.' }
  foreach ($file in $files) {
    $key = "$($manifest.version)/$file"
    $filePath = Join-Path $dbRoot $file
    $checksum = (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $done = & psql -X -t -A --set=ON_ERROR_STOP=1 -c "select checksum from public.app_schema_migrations where version='$key';"
    if ($LASTEXITCODE -ne 0) { throw 'Cannot read migration ledger.' }
    $storedHash = ($done | Out-String).Trim()
    if ($storedHash) {
      if ($storedHash -ne $checksum) { throw "Applied migration changed: $file. Create a NEW migration; do not edit deployed files." }
      Write-Host "Already applied: $file"; continue
    }
    Write-Host "Applying $file"
    # File changes and ledger entry commit together. Remove only top-level wrappers;
    # PL/pgSQL BEGIN has no semicolon and is preserved.
    $sql = Get-Content -LiteralPath $filePath -Raw
    $sql = [regex]::Replace($sql, '(?im)^\s*(begin|commit);\s*$', '')
    $script = "begin;`n$sql`ninsert into public.app_schema_migrations(version,checksum) values('$key','$checksum');`ncommit;"
    $temporarySql = [System.IO.Path]::GetTempFileName()
    try {
      [System.IO.File]::WriteAllText($temporarySql,$script,[System.Text.UTF8Encoding]::new($false))
      & psql -X --set=ON_ERROR_STOP=1 --file=$temporarySql
      if ($LASTEXITCODE -ne 0) { throw "Migration failed and was rolled back: $file." }
    } finally { Remove-Item -LiteralPath $temporarySql -ErrorAction SilentlyContinue }
  }
  & psql -X --set=ON_ERROR_STOP=1 --file=(Join-Path $dbRoot 'verify_release.sql')
  if ($LASTEXITCODE -ne 0) { throw 'Database verification failed.' }
} finally { $env:PGDATABASE = $previousPgDatabase }
