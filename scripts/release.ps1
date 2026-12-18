param(
  [string]$Flutter = 'flutter',
  [string]$Config = 'config/production.json',
  [switch]$SkipBuild
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
Push-Location $projectRoot
try {
  function Invoke-Check([string]$Program, [string[]]$Arguments) {
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Check failed: $Program ($LASTEXITCODE)" }
  }
  Invoke-Check $Flutter @('pub', 'get', '--enforce-lockfile')
  Invoke-Check $Flutter @('analyze', '--no-fatal-infos')
  Invoke-Check $Flutter @('test', '--no-pub')
  Invoke-Check 'npm' @('--prefix', 'test/sql', 'ci', '--ignore-scripts')
  Invoke-Check 'npm' @('--prefix', 'test/sql', 'test')
  if (-not $SkipBuild) {
    if (-not (Test-Path -LiteralPath $Config)) { throw "Missing local configuration: $Config" }
    $settings = Get-Content -LiteralPath $Config -Raw | ConvertFrom-Json
    if ($settings.SUPABASE_URL -notmatch '^https://[^/]+$' -or
        [string]::IsNullOrWhiteSpace($settings.SUPABASE_ANON_KEY) -or
        $settings.SUPABASE_URL -match 'YOUR_PROJECT_REF') { throw 'Invalid production configuration.' }
    # Only public client values may enter Flutter build artifacts.
    if ($settings.PSObject.Properties.Name | Where-Object { $_ -match 'SERVICE_ROLE|SECRET|PASSWORD|ACCESS_TOKEN' }) {
      throw 'Production client config contains a server secret.'
    }
    Invoke-Check $Flutter @('build', 'web', '--release', '--no-pub', '--no-wasm-dry-run', '--pwa-strategy=none', "--dart-define-from-file=$Config")
    Write-Host 'Build ready in build/web. Backend verification and acceptance must pass before publishing.'
  }
} finally { Pop-Location }
