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
if (-not $Device) { throw 'No connected device. Navigation checks pending.' }
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'artifacts\device-e2e\navigation' }
$capture = Join-Path $OutputDir ('navigation-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $capture -Force | Out-Null
$query = Join-Path $PSScriptRoot 'device-ui-layout-query.py'
$mock = Join-Path $PSScriptRoot 'device-ui-mock.ps1'
$hap = Join-Path $repo 'harmony\entry\build\mock\outputs\mock\entry-mock-signed.hap'

function Save-Step([string]$Name) {
  Start-Sleep -Milliseconds 800
  $remote = "/data/local/tmp/dsh-navigation-$Name"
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

function Get-Edges($Node) {
  return @([regex]::Matches($Node.bounds, '-?\d+') | ForEach-Object { [int]$_.Value })
}
function Assert-Within($Node, $Box) {
  $b = Get-Edges $Node
  if ($b.Count -ne 4 -or $b[0] -lt $Box[0] -or $b[1] -lt $Box[1] -or
      $b[2] -gt $Box[2] -or $b[3] -gt $Box[3] -or $b[3] -le $b[1]) {
    throw "$($Node.id) $($Node.bounds) outside $Box"
  }
}

foreach ($theme in 'dark','light') {
  Open-Fixture -Screen sidebar -State 'completed' -Theme $theme
  $drawer = Save-Step "$theme-drawer"
  # Use a fully visible row, not the first clipped row of the virtual list.
  $viewport = Get-Edges (Query-Node $drawer 'sidebar-session-list')
  $action = Query-Node $drawer 'session-actions-showcase-preview'
  Assert-Within $action $viewport
  Invoke-Click $drawer $action.id
  Invoke-Label (Save-Step "$theme-menu") '重命名'
  $rename = Save-Step "$theme-rename"
  # The main conversation header and composer mark the usable vertical boundaries.
  $header = Get-Edges (Query-Node $rename 'workspace-sidebar')
  $composer = Get-Edges (Query-Node $rename 'conversation-composer')
  $safe = @($header[0], $header[1], $composer[2], $composer[3])
  foreach ($id in 'session-tools-title','session-rename-input','session-rename-save') {
    Assert-Within (Query-Node $rename $id) $safe
  }
  Assert-Text $rename '重命名'
  Invoke-Click $rename 'session-rename-input'
  $editing = Save-Step "$theme-editing"
  Assert-Within (Query-Node $editing 'session-rename-save') $safe
  Invoke-Back
  $after = Save-Step "$theme-dismiss"
  if ((Get-Content -LiteralPath $after -Raw) -match 'session-rename-input') {
    Invoke-Back
    $after = Save-Step "$theme-back"
  }
  Assert-Text $after '重命名' 0
  Invoke-Click $after 'sidebar-new-session'
  $picker = Save-Step "$theme-picker"
  Assert-Text $picker '选择工作区'
  $pickerRight = (Get-Edges (Query-Node $picker 'workspace-picker-add'))[2]
  Assert-Within (Query-Node $picker 'workspace-picker-title') @($safe[0], $safe[1], $pickerRight, $safe[3])
  $null = Query-Node $picker 'workspace-picker-workspace-mobile'
  Invoke-Back
  $null = Query-Node (Save-Step "$theme-picker-back") 'sidebar-new-session'

  Open-Fixture -Screen plugins -State 'plugins-install-approval' -Theme $theme
  $install = Save-Step "$theme-inspected"
  Assert-Text $install '添加插件'
  $title = Query-Node $install 'plugin-page-title'
  Assert-Within $title $safe
  $scroll = Get-Edges (Query-Node $install 'plugin-install-scroll')
  Assert-Within (Query-Node $install 'plugin-install-confirm') $scroll
  Invoke-Click $install 'plugin-install-confirm'
  $pending = Save-Step "$theme-pending"
  Assert-Text $pending '需要允许构建脚本'
  $x = [int](($scroll[0] + $scroll[2]) / 2)
  $start = [int]($scroll[3] - ($scroll[3] - $scroll[1]) * 0.1)
  $end = [int]($scroll[1] + ($scroll[3] - $scroll[1]) * 0.1)
  Assert-Text $pending '48 项构建请求待确认'
  Assert-Text $pending 'build-approval-required' 0
  & python $query $pending --find-id plugin-install-confirm --target text --expect-count 0 | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Install action still visible during approval' }
  $initialApproval = & python $query $pending --find-id plugin-install-approve --target text --expect-count 0 2>$null
  if ($LASTEXITCODE -ne 0) {
    $bounds = Get-Edges (Query-Node $pending 'plugin-install-approve')
    if ($bounds[3] -le $scroll[3]) { throw 'Fixture does not exercise overflow' }
  }
  for ($i = 0; $i -lt 3; $i++) {
    & $hdc -t $Device shell "uitest uiInput swipe $x $start $x $end 1400" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Scroll failed' }
    $bottom = Save-Step "$theme-scroll-$i"
    try {
      $approve = Query-Node $bottom 'plugin-install-approve'
      Assert-Within $approve $scroll
      break
    } catch {
      if ($i -eq 2) { throw }
    }
  }
  if ((Query-Node $bottom 'plugin-page-title').bounds -ne $title.bounds) { throw 'Header moved' }
  if ($approve.enabled -ne 'true') { throw 'Approval is disabled' }
  Invoke-Click $bottom 'plugin-install-approve'
  $done = Save-Step "$theme-approved"
  $null = Query-Node $done 'plugin-search'
  Assert-Text $done '添加插件' 0
}
@{ generatedAt = [DateTime]::UtcNow.ToString('o'); result = 'Passed'; variant = 'mock'
  hapSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $hap).Hash
  themes = @('dark','light'); scenarios = @('rename','keyboard','picker','fixed-header','scroll','mock-retry')
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $capture 'manifest.json') -Encoding utf8
Write-Output "Navigation checks passed in $capture"
