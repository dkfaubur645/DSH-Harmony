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
if (-not $Device) { throw 'No connected device. Session search checks pending.' }
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'artifacts\device-e2e\session-search' }
$capture = Join-Path $OutputDir ('session-search-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force -Path $capture | Out-Null
$query = Join-Path $PSScriptRoot 'device-ui-layout-query.py'
$mock = Join-Path $PSScriptRoot 'device-ui-mock.ps1'
$hap = Join-Path $repo 'harmony\entry\build\mock\outputs\mock\entry-mock-signed.hap'

function Save-SearchStep([string]$Name) {
  Start-Sleep -Milliseconds 800
  $remote = "/data/local/tmp/dsh-session-search-$Name"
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
function Query-SearchNode([string]$Layout, [string]$Id) {
  $value = & python $query $Layout --find-id $Id --target clickable --expect-count 1
  if ($LASTEXITCODE -ne 0) { throw "Missing control $Id" }
  return (($value -join '') | ConvertFrom-Json)
}
function Invoke-Click([string]$Layout, [string]$Id) {
  $node = Query-SearchNode $Layout $Id
  & $hdc -t $Device shell "uitest uiInput click $($node.x) $($node.y)" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Click failed for $Id" }
}
function Assert-MissingSearchNode([string]$Layout, [string]$Id) {
  & python $query $Layout --find-id $Id --target clickable --expect-count 0 | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Unexpected control $Id" }
}
function Assert-SearchText([string]$Layout, [string]$Text, [int]$Count = 1) {
  $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Text)).Replace('-', '')
  & python $query $Layout --find-text-hex $hex --target text --exact-text --expect-count $Count | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Unexpected result for $Text" }
}
function Wait-SearchText([string]$Name, [string]$Text, [int]$TimeoutMs = 12000) {
  $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Text)).Replace('-', '')
  $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
  do {
    $layout = Save-SearchStep $Name
    & python $query $layout --find-text-hex $hex --target text --exact-text --expect-count 1 | Out-Null
    if ($LASTEXITCODE -eq 0) { return $layout }
  } while ((Get-Date) -lt $deadline)
  throw "Timed out waiting for search result: $Text"
}
$plainFixtureState = 'session-search'
$emptyFixtureState = 'session-search-empty'
$unavailableFixtureState = 'session-search-unavailable'
$indexingFixtureState = 'session-search-indexing'
$errorFixtureState = 'session-search-error'
$passed = @()
foreach ($theme in 'dark','light') {
  foreach ($state in $plainFixtureState,$emptyFixtureState,$unavailableFixtureState,$indexingFixtureState,$errorFixtureState) {
    & $mock -DevEcoHome $DevEcoHome -Device $Device -OutputDir $OutputDir -Screen sidebar -State $state -Theme $theme -SkipBuild:$SkipBuild -SkipInstall:$SkipInstall -ReduceMotion:($theme -eq 'light') | Out-Host
    $SkipBuild = $true
    $SkipInstall = $true
    $initial = Save-SearchStep "$theme-$state"
    if ($state -eq $plainFixtureState) {
      Assert-SearchText $initial '匹配会话'
      Assert-SearchText $initial '已归档' 0
      Assert-SearchText $initial '发布截图与桌面卡片' 0
      Invoke-Click $initial 'session-search-more'
      $more = Save-SearchStep "$theme-more"
      Assert-SearchText $more '发布截图与桌面卡片'
      Invoke-Click $more 'session-search-include'
      $included = Save-SearchStep "$theme-included"
      Assert-SearchText $included '已归档'
      Invoke-Click $included 'session-search-only'
      $archived = Save-SearchStep "$theme-archived"
      Assert-SearchText $archived '恢复并打开'
      Invoke-Click $archived 'session-search-restore-showcase-notify'
      $opened = Save-SearchStep "$theme-restored"
      Query-SearchNode $opened 'composer-input' | Out-Null
      Invoke-Click $opened 'workspace-sidebar'
      Invoke-Click (Save-SearchStep "$theme-drawer") 'sidebar-search'
      $fields = Query-SearchNode (Save-SearchStep "$theme-query") 'session-search-query'
      & $hdc -t $Device shell "uitest uiInput inputText $($fields.x) $($fields.y) 文件" | Out-Null
      Assert-SearchText (Wait-SearchText "$theme-local" '工作区文件预览与下载') '工作区文件预览与下载'
      Invoke-Click (Save-SearchStep "$theme-ready") 'sidebar-search'
      Assert-MissingSearchNode (Save-SearchStep "$theme-closed") 'session-search-query'
    } elseif ($state -eq $unavailableFixtureState) {
      Assert-SearchText $initial '正文索引不可用'
    } elseif ($state -eq $indexingFixtureState) {
      Assert-SearchText $initial '索引构建中'
    } elseif ($state -eq $errorFixtureState) {
      Assert-SearchText $initial '正文搜索失败'
      Invoke-Click $initial 'session-search-retry'
      Assert-SearchText (Save-SearchStep "$theme-retry") '匹配会话'
    } else {
      Assert-SearchText $initial '未找到匹配会话'
    }
    $passed += [pscustomobject]@{ state = $state; theme = $theme; reducedMotion = ($theme -eq 'light') }
  }
}
@{ generatedAt = [DateTime]::UtcNow.ToString('o'); result = 'Passed'; variant = 'mock'
  hapSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $hap).Hash
  apiVersion = ((& $hdc -t $Device shell 'param get const.ohos.apiversion') -join '').Trim()
  scenarios = $passed } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $capture 'manifest.json') -Encoding utf8
