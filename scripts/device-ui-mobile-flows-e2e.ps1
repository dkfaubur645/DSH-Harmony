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
if (-not $Device) { $Device = @(& $hdc list targets | Where-Object { $_ -and $_ -notmatch 'Empty' })[0] }
if (-not $Device) { throw 'No connected device. Mobile flow checks pending.' }
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'artifacts\device-e2e\mobile-flows' }
$capture = Join-Path $OutputDir ('mobile-flows-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $capture -Force | Out-Null
$query = Join-Path $PSScriptRoot 'device-ui-layout-query.py'
$mock = Join-Path $PSScriptRoot 'device-ui-mock.ps1'
$hap = Join-Path $repo 'harmony\entry\build\mock\outputs\mock\entry-mock-signed.hap'

function Save-Step([string]$Name) {
  Start-Sleep -Milliseconds 800
  $remote = "/data/local/tmp/dsh-mobile-flows-$Name"
  & $hdc -t $Device shell "uitest dumpLayout -p $remote.json -i -b io.github.stlin256.dshharmony" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Layout failed for $Name" }
  & $hdc -t $Device shell "uitest screenCap -p $remote.jpeg" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Capture failed for $Name" }
  foreach ($ext in 'json','jpeg') {
    & $hdc -t $Device file recv "$remote.$ext" (Join-Path $capture "$Name.$ext") | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Receive failed for $Name.$ext" }
  }
  return Join-Path $capture "$Name.json"
}
function Query-Node([string]$Layout, [string]$Id) {
  $value = & python $query $Layout --find-id $Id --target text --expect-count 1
  if ($LASTEXITCODE -ne 0) { throw "Missing control $Id" }
  return (($value -join '') | ConvertFrom-Json)
}
function Invoke-Click([string]$Layout, [string]$Id) {
  $node = Query-Node $Layout $Id
  & $hdc -t $Device shell "uitest uiInput click $($node.x) $($node.y)" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Click failed for $Id" }
}
function Assert-Text([string]$Layout, [string]$Text, [int]$Count = 1) {
  $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Text)).Replace('-', '')
  & python $query $Layout --find-text-hex $hex --target text --exact-text --expect-count $Count | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Unexpected result for $Text" }
}
function Invoke-Back {
  & $hdc -t $Device shell 'uitest uiInput keyEvent Back' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Back failed' }
}
function Open-Fixture([string]$Screen, [string]$State, [string]$Theme) {
  & $mock -DevEcoHome $DevEcoHome -Device $Device -OutputDir $OutputDir -Screen $Screen -State $State -Theme $Theme -SkipBuild:$SkipBuild -SkipInstall:$SkipInstall | Out-Host
  $script:SkipBuild = $true
  $script:SkipInstall = $true
}
function Invoke-Label([string]$Layout, [string]$Label) {
  $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Label)).Replace('-', '')
  $value = & python $query $Layout --find-text-hex $hex --target text --exact-text --expect-count 1
  if ($LASTEXITCODE -ne 0) { throw "Missing dialog action $Label" }
  $node = ($value -join '') | ConvertFrom-Json
  & $hdc -t $Device shell "uitest uiInput click $($node.x) $($node.y)" | Out-Null
}
function Assert-Save([string]$Layout, [string]$Expected) {
  $save = Query-Node $Layout 'automation-save'
  if ($save.enabled -ne $Expected) { throw "Save in $Layout expected $Expected, got $($save.enabled)" }
}
function Invoke-SearchMiss([string]$Layout, [string]$Id) {
  $node = Query-Node $Layout $Id
  & $hdc -t $Device shell "uitest uiInput inputText $($node.x) $($node.y) unmatchedFixture853" | Out-Null
  Start-Sleep -Milliseconds 700
  Invoke-Back
}

Open-Fixture -Screen automation -State 'automation-list' -Theme light
Invoke-Click (Save-Step 'tasks') 'automation-create'
$create = Save-Step 'create'
Assert-Save $create 'false'
Assert-Text $create '请填写任务名称'
Invoke-Click $create 'automation-rule-picker'
Invoke-Click (Save-Step 'rules') 'automation-rule-weekly'
$weekly = Save-Step 'weekly'
Invoke-Click $weekly 'automation-day-2'
Invoke-Back
Invoke-Label (Save-Step 'discard') '继续编辑'
$kept = Save-Step 'kept'
$null = Query-Node $kept 'automation-day-2'
Invoke-Click $kept 'automation-back'
Invoke-Label (Save-Step 'discard-again') '放弃修改'
Invoke-SearchMiss (Save-Step 'list') 'automation-search'
Invoke-Click (Save-Step 'no-task') 'automation-reset'
$null = Query-Node (Save-Step 'reset') 'automation-task-automation-review'

Open-Fixture -Screen automation -State 'automation-conflict' -Theme dark
$conflict = Save-Step 'conflict'
Assert-Save $conflict 'false'
Invoke-Click $conflict 'automation-target-new'
Invoke-Click (Save-Step 'changed') 'automation-recovery'
Invoke-Label (Save-Step 'replace') '继续编辑'
$protected = Save-Step 'protected'
Assert-Save $protected 'false'
Invoke-Click $protected 'automation-recovery'
Invoke-Label (Save-Step 'replace-again') '载入最新版本'
Assert-Save (Save-Step 'reloaded') 'true'

Open-Fixture -Screen plugins -State 'plugins-list' -Theme dark
Invoke-SearchMiss (Save-Step 'plugins') 'plugin-search'
Invoke-Click (Save-Step 'no-plugin') 'plugin-search-reset'
$null = Query-Node (Save-Step 'restored') 'plugin-install-@dsh/code-search'

Open-Fixture -Screen browser -State 'completed' -Theme light
$root = Save-Step 'root'
$folder = Query-Node $root 'file-entry-docs'
# Align the tap with the trailing download column rather than the filename.
$file = Query-Node $root 'file-entry-BUILDING.md'
$edge = [int]([regex]::Matches($file.bounds,'\d+')[2].Value)
$x = $edge + [int](($folder.y - (Query-Node $root 'file-entry-config').y) * 0.65)
& $hdc -t $Device shell "uitest uiInput click $x $($folder.y)" | Out-Null
$null = Query-Node (Save-Step 'docs') 'file-entry-DESIGN.md'
Invoke-Back
$null = Query-Node (Save-Step 'returned') 'file-entry-config'

Open-Fixture -Screen more -State 'more-actions' -Theme dark
$open = Save-Step 'open'
$null = Query-Node $open 'sidebar-files'
$more = Query-Node $open 'sidebar-more'
& $hdc -t $Device shell "uitest uiInput swipe $([int]($more.x * 1.65)) $($more.y) 80 $($more.y) 750" | Out-Null
Invoke-Click (Save-Step 'closed') 'workspace-sidebar'
$again = Save-Step 'again'
$null = Query-Node $again 'sidebar-more'
& python $query $again --find-id sidebar-files --target text --expect-count 0 | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Dismissed drawer kept the expanded submenu' }
@{ generatedAt = [DateTime]::UtcNow.ToString('o'); result = 'Passed'; variant = 'mock'
  hapSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $hap).Hash
  scenarios = @('draft','conflict','filters','folder','drawer')
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'manifest.json') -Encoding utf8
Write-Output "Mobile flow checks passed in $capture"
