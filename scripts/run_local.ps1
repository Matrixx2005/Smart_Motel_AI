param([int]$Port=8080,[string]$Flutter='')
$ErrorActionPreference='Stop'
$projectRoot=Split-Path $PSScriptRoot -Parent
if (-not $Flutter) {
  $installedFlutter='F:\Flutter SDK\flutter\bin\flutter.bat'
  $Flutter=if(Test-Path -LiteralPath $installedFlutter){$installedFlutter}else{'flutter'}
}
Push-Location $projectRoot
try {
  $config='config/production.json'
  if (-not (Test-Path -LiteralPath $config)) { throw 'Copy config/production.example.json to config/production.json and enter the public client settings first.' }
  Write-Host "Starting local app at http://127.0.0.1:$Port (no public deployment)."
  Write-Host 'Database feature SQL must already be applied to the connected Supabase project.'
  & $Flutter run -d web-server --web-hostname=127.0.0.1 --web-port=$Port "--dart-define-from-file=$config"
  exit $LASTEXITCODE
}finally{Pop-Location}
