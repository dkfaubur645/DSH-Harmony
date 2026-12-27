param(
  [string]$DevEcoHome = '',
  [string]$Device = '',
  [string]$OutputDir = '',
  [switch]$SkipBuild,
  [switch]$SkipInstall
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $PSScriptRoot 'resolve-deveco-home.ps1')
$DevEcoHome = Resolve-DevEcoHome -ExplicitHome $DevEcoHome
$hdc = Join-Path $DevEcoHome 'sdk\default\openharmony\toolchains\hdc.exe'
if (-not (Test-Path -LiteralPath $hdc)) { throw "HDC not found: $hdc" }
if (-not $OutputDir) {
  $OutputDir = Join-Path $repo 'artifacts\device-ui-sidebar-attention-e2e'
}
$captureDir = Join-Path $OutputDir 'sidebar-attention'
New-Item -ItemType Directory -Force -Path $captureDir | Out-Null
Get-ChildItem -LiteralPath $captureDir -File | Remove-Item -Force

if (-not $Device) {
  $ready = @(& $hdc list targets -v | Where-Object {
    $_ -match '\tUSB\t(?:Ready|Connected)\t' -and $_ -notmatch '\tOffline\t'
  })
  if ($ready.Count -eq 0) { throw 'No ready USB HarmonyOS device is available.' }
  $Device = ($ready[0] -split "`t")[0]
}

$queryScript = Join-Path $PSScriptRoot 'device-ui-layout-query.py'
$mockScript = Join-Path $PSScriptRoot 'device-ui-mock.ps1'
$bundle = 'io.github.stlin256.dshharmony'

function Launch-Fixture {
  $arguments = @{
    DevEcoHome = $DevEcoHome
    Device = $Device
    Screen = 'sidebar'
    State = 'sidebar-attention'
    Theme = 'dark'
    OutputDir = $OutputDir
    ResetData = $true
  }
  if ($SkipBuild) { $arguments.SkipBuild = $true }
  if ($SkipInstall) { $arguments.SkipInstall = $true }
  & $mockScript @arguments | Out-Host
}

function Dump-Layout {
  param([string]$Name)
  $remote = "/data/local/tmp/dsh-attention-$Name.json"
  $local = Join-Path $captureDir "$Name.json"
  & $hdc -t $Device shell "uitest dumpLayout -p $remote -i -b $bundle" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Layout dump failed: $Name" }
  & $hdc -t $Device file recv $remote $local | Out-Null
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $local)) {
    throw "Layout receive failed: $Name"
  }
  return $local
}

function Capture-Screen {
  param([string]$Name)
  $remote = "/data/local/tmp/dsh-attention-$Name.jpeg"
  $local = Join-Path $captureDir "$Name.jpeg"
  & $hdc -t $Device shell "uitest screenCap -p $remote" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Screen capture failed: $Name" }
  & $hdc -t $Device file recv $remote $local | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Screen receive failed: $Name" }
}

function Query-Node-ById {
  param(
    [string]$Layout,
    [string]$Id,
    [ValidateSet('text', 'clickable')]
    [string]$Target = 'text',
    [int]$ExpectCount = 1
  )
  $raw = & python $queryScript $Layout --find-id $Id --target $Target `
    --expect-count $ExpectCount 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw "Layout id query failed for '$Id': $($raw -join [Environment]::NewLine)"
  }
  return (($raw -join '') | ConvertFrom-Json)
}

function Invoke-Click {
  param([object]$Node)
  if ($null -eq $Node.x -or $null -eq $Node.y) {
    throw 'Cannot click a node without bounds.'
  }
  & $hdc -t $Device shell "uitest uiInput click $($Node.x) $($Node.y)" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Input click failed at $($Node.x),$($Node.y)" }
  Start-Sleep -Milliseconds 700
}

function Wait-Query-ById {
  param(
    [string]$Name,
    [string]$Id,
    [string]$Target = 'text',
    [int]$TimeoutMs = 15000
  )
  $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
  $lastError = ''
  while ((Get-Date) -lt $deadline) {
    try {
      $layout = Dump-Layout $Name
      return Query-Node-ById $layout $Id $Target 1
    } catch {
      $lastError = $_.Exception.Message
      Start-Sleep -Milliseconds 350
    }
  }
  throw "Timed out waiting for layout id '$Id': $lastError"
}

Launch-Fixture
for ($pass = 0; $pass -lt 2; $pass++) {
  & $hdc -t $Device shell 'uitest uiInput swipe 540 1250 540 2350 350' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Unable to return the lazy drawer list to its top.' }
  Start-Sleep -Milliseconds 350
}
$header = Wait-Query-ById 'initial' 'sidebar-attention'
$initial = Dump-Layout 'initial'
$null = Query-Node-ById $initial 'sidebar-attention'
$null = Query-Node-ById $initial 'sidebar-session-showcase-streaming'
$null = Query-Node-ById $initial 'sidebar-session-showcase-files'
Capture-Screen 'initial'

Invoke-Click $header
$collapsed = Dump-Layout 'collapsed'
$null = Query-Node-ById $collapsed 'sidebar-attention'
$null = Query-Node-ById $collapsed 'sidebar-session-showcase-streaming' 'text' 0
$null = Query-Node-ById $collapsed 'sidebar-session-showcase-files' 'text' 0

$expandedHeader = Query-Node-ById $collapsed 'sidebar-attention'
Invoke-Click $expandedHeader
$expanded = Dump-Layout 'expanded'
$null = Query-Node-ById $expanded 'sidebar-session-showcase-streaming'
$completed = Query-Node-ById $expanded 'sidebar-session-showcase-files'
Invoke-Click $completed

$null = Wait-Query-ById 'completion-opened' 'composer-input'
$opened = Dump-Layout 'completion-opened'
Capture-Screen 'completion-opened'
$sidebar = Query-Node-ById $opened 'workspace-sidebar' 'clickable'
Invoke-Click $sidebar
$afterOpen = Dump-Layout 'after-open'
$null = Query-Node-ById $afterOpen 'sidebar-attention'
$null = Query-Node-ById $afterOpen 'sidebar-session-showcase-streaming'
$acknowledged = Query-Node-ById $afterOpen 'sidebar-session-showcase-files'
$workspaceMobile = Query-Node-ById $afterOpen 'sidebar-workspace-workspace-mobile'
if ($acknowledged.y -le $workspaceMobile.y) {
  throw 'The acknowledged completion is still rendered inside the current-task group.'
}
Capture-Screen 'after-open'

$processId = ((& $hdc -t $Device shell "pidof $bundle") -join ' ').Trim()
if (-not $processId) { throw 'The application process exited during the sidebar attention E2E.' }

$hapPath = Join-Path $repo 'harmony\entry\build\mock\outputs\mock\entry-mock-signed.hap'
$manifest = [ordered]@{
  generatedAt = (Get-Date).ToUniversalTime().ToString('o')
  device = $Device
  processId = $processId
  variant = 'mock'
  hapSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $hapPath).Hash
  result = 'Passed'
  checked = [ordered]@{
    runningAndCompletedRowsPresent = $true
    headerCollapsesAndRestoresGroup = $true
    completedConversationOpens = $true
    acknowledgedCompletionLeavesGroup = $true
    runningConversationRemainsVisible = $true
    processAliveAfterInteraction = $true
  }
}
$manifest | ConvertTo-Json -Depth 5 |
  Set-Content -LiteralPath (Join-Path $captureDir 'manifest.json') -Encoding utf8

Write-Output "Sidebar attention Mock E2E passed. Evidence: $captureDir"
