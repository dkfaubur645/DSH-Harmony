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
if (-not $Device) { throw 'No connected device. File search checks pending.' }
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'artifacts\device-e2e\file-search' }
$capture = Join-Path $OutputDir ('file-search-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $capture -Force | Out-Null
$query = Join-Path $PSScriptRoot 'device-ui-layout-query.py'
$mock = Join-Path $PSScriptRoot 'device-ui-mock.ps1'
$hap = Join-Path $repo 'harmony\entry\build\mock\outputs\mock\entry-mock-signed.hap'

function Save-SearchStep([string]$Name) {
  Start-Sleep -Milliseconds 800
  $remote = "/data/local/tmp/dsh-file-search-$Name"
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
function Assert-SearchText([string]$Layout, [string]$Text, [int]$Count = 1) {
  $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Text)).Replace('-', '')
  & python $query $Layout --find-text-hex $hex --target text --exact-text --expect-count $Count | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Unexpected result for $Text" }
}
function Invoke-SearchBack {
  & $hdc -t $Device shell 'uitest uiInput keyEvent Back' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Back failed' }
}
$foundFixtureState = 'file-search'
$emptyFixtureState = 'file-search-empty'
$partialFixtureState = 'file-search-partial'
$errorFixtureState = 'file-search-error'
$passed = @()
foreach ($theme in 'dark','light') {
  foreach ($state in $foundFixtureState,$emptyFixtureState,$partialFixtureState,$errorFixtureState) {
    & $mock -DevEcoHome $DevEcoHome -Device $Device -OutputDir $OutputDir -Screen browser -State $state -Theme $theme -SkipBuild:$SkipBuild -SkipInstall:$SkipInstall -ReduceMotion:($theme -eq 'light') | Out-Host
    $SkipBuild = $true
    $SkipInstall = $true
    $initial = Save-SearchStep "$theme-$state"
    if ($state -eq $foundFixtureState) {
      Assert-SearchText $initial 'docs/BUILDING.md'
      Assert-SearchText $initial 'docs/.draft.md' 0
      Assert-SearchText $initial 'docs/generated.md' 0
      Assert-SearchText $initial '包含隐藏文件'
      Assert-SearchText $initial '✓ 遵守忽略规则'
      Assert-SearchText $initial '✓ 默认排除规则'
      Invoke-Click $initial 'file-search-hidden'
      $hidden = Save-SearchStep "$theme-hidden"
      Assert-SearchText $hidden 'docs/.draft.md'
      Assert-SearchText $hidden '✓ 包含隐藏文件'
      Assert-SearchText $hidden '✓ 遵守忽略规则'
      Invoke-Click $hidden 'file-search-ignore'
      $visible = Save-SearchStep "$theme-ignored"
      Assert-SearchText $visible 'docs/generated.md'
      Assert-SearchText $visible 'docs/dist/bundle.js' 0
      Assert-SearchText $visible '✓ 包含隐藏文件'
      Assert-SearchText $visible '遵守忽略规则'
      Assert-SearchText $visible '✓ 默认排除规则'
      Invoke-Click $visible 'file-search-exclusions'
      $unfiltered = Save-SearchStep "$theme-unfiltered"
      Assert-SearchText $unfiltered 'docs/dist/bundle.js'
      Assert-SearchText $unfiltered '✓ 包含隐藏文件'
      Assert-SearchText $unfiltered '遵守忽略规则'
      Assert-SearchText $unfiltered '默认排除规则'
      Invoke-Click $unfiltered 'file-search-match-docs/BUILDING.md'
      $null = Query-Node (Save-SearchStep "$theme-preview") 'document-close'
      Invoke-SearchBack
      $restored = Save-SearchStep "$theme-restored"
      Assert-SearchText $restored 'docs/generated.md'
      Invoke-Click $restored 'file-search-match-docs'
      $null = Query-Node (Save-SearchStep "$theme-directory") 'file-entry-BUILDING.md'
      Invoke-SearchBack
      Assert-SearchText (Save-SearchStep "$theme-directory-back") 'docs/.draft.md'
      Invoke-SearchBack
      $root = Save-SearchStep "$theme-root"
      $null = Query-Node $root 'file-entry-config'
      Invoke-Click $root 'file-search-open'
      $editor = Query-Node (Save-SearchStep "$theme-input") 'file-search-input'
      & $hdc -t $Device shell "uitest uiInput inputText $($editor.x) $($editor.y) config" | Out-Null
      Invoke-Click (Save-SearchStep "$theme-query") 'file-search-submit'
      $found = Save-SearchStep "$theme-config"
      Assert-SearchText $found 'config/app.conf'
      Invoke-Click $found 'file-search-clear'
      Assert-SearchText (Save-SearchStep "$theme-clear") 'config/app.conf' 0
    } elseif ($state -eq $errorFixtureState) {
      Assert-SearchText $initial '文件搜索失败'
      Invoke-Click $initial 'file-search-retry'
      Assert-SearchText (Save-SearchStep "$theme-retry") '文件搜索失败'
    } elseif ($state -eq $partialFixtureState) {
      Assert-SearchText $initial '部分路径未扫描'
      Assert-SearchText $initial '仅显示部分结果'
      Assert-SearchText $initial 'docs/report.tsv'
    } else {
      Assert-SearchText $initial '未找到匹配项'
    }
    Invoke-Click (Save-SearchStep "$theme-$state-before-close") 'file-browser-close'
    Assert-SearchText (Save-SearchStep "$theme-$state-closed") '搜索文件' 0
    $passed += [pscustomobject]@{ state = $state; theme = $theme; reducedMotion = ($theme -eq 'light') }
  }
}
@{ generatedAt = [DateTime]::UtcNow.ToString('o'); result = 'Passed'; variant = 'mock'
  hapSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $hap).Hash
  apiVersion = ((& $hdc -t $Device shell 'param get const.ohos.apiversion') -join '').Trim()
  scenarios = $passed } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $capture 'manifest.json') -Encoding utf8
