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
if (-not $Device) { throw 'No connected device.' }
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'artifacts\device-e2e\jobs' }
$captureDir = Join-Path $OutputDir 'jobs'
New-Item -ItemType Directory -Force -Path $captureDir | Out-Null
$query = Join-Path $PSScriptRoot 'device-ui-layout-query.py'
$mock = Join-Path $PSScriptRoot 'device-ui-mock.ps1'
$hap = Join-Path $repo 'harmony\entry\build\mock\outputs\mock\entry-mock-signed.hap'

function Save-JobStep([string]$Name) {
  Start-Sleep -Milliseconds 800
  $prefix = "/data/local/tmp/dsh-jobs-$Name"
  & $hdc -t $Device shell "uitest dumpLayout -p $prefix.json -i -b io.github.stlin256.dshharmony" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Layout failed for $Name" }
  & $hdc -t $Device shell "uitest screenCap -p $prefix.jpeg" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Screenshot failed for $Name" }
  foreach ($ext in 'json','jpeg') {
    & $hdc -t $Device file recv "$prefix.$ext" (Join-Path $captureDir "$Name.$ext") | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Capture failed for $Name.$ext" }
  }
  return (Join-Path $captureDir "$Name.json")
}
function Assert-JobNode([string]$Layout, [string]$Key, [switch]$Text, [switch]$Tap) {
  $selector = @('--find-id',$Key)
  if ($Text) {
    $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Key)).Replace('-', '')
    $selector = @('--find-text-hex',$hex)
  }
  $raw = & python $query $Layout @selector --target clickable
  if ($LASTEXITCODE -ne 0) { throw "Missing $Key in $Layout" }
  if ($Tap) {
    $node = ($raw -join '') | ConvertFrom-Json
    & $hdc -t $Device shell "uitest uiInput click $($node.x) $($node.y)" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Tap failed for $Key" }
  }
}
function Assert-MissingJobText([string]$Layout, [string]$Key) {
  $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Key)).Replace('-', '')
  & python $query $Layout --find-text-hex $hex --target text --exact-text --expect-count 0 | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Unexpected text $Key in $Layout" }
}
$scenarios = @()
$listFixtureState = 'job-list'
$detailFixtureState = 'job-detail'
$emptyFixtureState = 'job-empty'
$errorFixtureState = 'job-error'
foreach ($theme in 'dark','light') {
  foreach ($state in $listFixtureState,$detailFixtureState,$emptyFixtureState,$errorFixtureState) {
    & $mock -DevEcoHome $DevEcoHome -Device $Device -OutputDir $OutputDir -Screen conversation -State $state -Theme $theme -SkipBuild:$SkipBuild -SkipInstall:$SkipInstall -ReduceMotion:($theme -eq 'light') | Out-Host
    $SkipBuild = $true
    $SkipInstall = $true
    $name = "$theme-$state"
    $initial = Save-JobStep "$name-initial"
    if ($state -eq 'job-list') {
      Assert-JobNode $initial '已检查 3 / 5 项' -Text
      Assert-JobNode $initial 'job-row-bash-check' -Tap
      $detail = Save-JobStep "$name-detail"
      Assert-JobNode $detail '输出总量' -Text
      Assert-JobNode $detail 'jobs-refresh' -Tap
      $completed = Save-JobStep "$name-completed"
      Assert-JobNode $completed '全部检查通过' -Text
      Assert-JobNode $completed '退出码' -Text
      Assert-JobNode $completed 'jobs-refresh' -Tap
      $gone = Save-JobStep "$name-gone"
      Assert-JobNode $gone '该任务已不在当前列表中' -Text
      Assert-JobNode $gone 'job-row-bash-assets' -Tap
      $failed = Save-JobStep "$name-failed"
      Assert-JobNode $failed '缺少预览素材' -Text
      Assert-MissingJobText $failed '该任务已不在当前列表中'
      Assert-JobNode $failed 'jobs-back' -Tap
      Assert-JobNode (Save-JobStep "$name-back") 'jobs-back' -Tap
      Assert-JobNode (Save-JobStep "$name-chat") 'workspace-sidebar' -Tap
      Assert-JobNode (Save-JobStep "$name-drawer") 'session-actions-showcase-release' -Tap
      Assert-JobNode (Save-JobStep "$name-menu") '后台任务' -Text -Tap
      Assert-JobNode (Save-JobStep "$name-reopened") 'job-row-bash-assets'
    } elseif ($state -eq 'job-detail') {
      Assert-JobNode $initial '输出总量' -Text
      & $hdc -t $Device shell 'uitest uiInput keyEvent Back' | Out-Null
      Assert-JobNode (Save-JobStep "$name-back") 'job-row-bash-check'
      & $hdc -t $Device shell 'uitest uiInput keyEvent Back' | Out-Null
      Assert-JobNode (Save-JobStep "$name-close") 'workspace-sidebar'
    } elseif ($state -eq 'job-empty') {
      Assert-JobNode $initial '当前会话没有后台任务' -Text
      Assert-JobNode $initial 'jobs-refresh' -Tap
      Assert-JobNode (Save-JobStep "$name-refresh") '当前会话没有后台任务' -Text
    } else {
      Assert-JobNode $initial '暂时无法加载后台任务' -Text
      Assert-JobNode $initial 'jobs-retry' -Tap
      Assert-JobNode (Save-JobStep "$name-retry") 'job-row-bash-check'
    }
    $scenarios += [pscustomobject]@{ scenario = $state; theme = $theme; reducedMotion = ($theme -eq 'light') }
  }
}
@{ generatedAt = [DateTime]::UtcNow.ToString('o'); result = 'Passed'; variant = 'mock'
   hapSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $hap).Hash
   apiVersion = ((& $hdc -t $Device shell 'param get const.ohos.apiversion') -join '').Trim()
   scenarios = $scenarios } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $captureDir 'manifest.json') -Encoding utf8
