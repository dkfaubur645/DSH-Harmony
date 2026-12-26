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
if (-not $OutputDir) { $OutputDir = Join-Path $repo 'artifacts\device-e2e\queue-recovery' }
$captureDir = Join-Path $OutputDir 'queue-recovery'
New-Item -ItemType Directory -Force -Path $captureDir | Out-Null
$queryScript = Join-Path $PSScriptRoot 'device-ui-layout-query.py'
$mockScript = Join-Path $PSScriptRoot 'device-ui-mock.ps1'
$hap = Join-Path $repo 'harmony\entry\build\mock\outputs\mock\entry-mock-signed.hap'

function Save-QueueStep([string]$Name) {
  Start-Sleep -Milliseconds 700
  $prefix = "/data/local/tmp/dsh-queue-$Name"
  & $hdc -t $Device shell "uitest dumpLayout -p $prefix.json -i -b io.github.stlin256.dshharmony" | Out-Null
  & $hdc -t $Device shell "uitest screenCap -p $prefix.jpeg" | Out-Null
  foreach ($ext in 'json','jpeg') {
    & $hdc -t $Device file recv "$prefix.$ext" (Join-Path $captureDir "$Name.$ext") | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not capture $Name.$ext" }
  }
  return (Join-Path $captureDir "$Name.json")
}
function Get-QueueControl([string]$Layout, [string]$Id) {
  $raw = & python $queryScript $Layout --find-id $Id --target text
  if ($LASTEXITCODE -ne 0) { throw "Missing $Id" }
  return (($raw -join '') | ConvertFrom-Json)
}
function Invoke-QueueControl([string]$Layout, [string]$Id) {
  $node = Get-QueueControl $Layout $Id
  & $hdc -t $Device shell "uitest uiInput click $($node.x) $($node.y)" | Out-Null
}
function Assert-QueueText([string]$Layout, [string]$Text, [int]$Count) {
  $hex = [BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($Text)).Replace('-', '')
  & python $queryScript $Layout --find-text-hex $hex --target text --expect-count $Count | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Expected $Count instances of $Text" }
}
$results = @()
$resumeFixtureState = 'queue-resume'
$steeringFixtureState = 'queue-steering'
$retryFixtureState = 'queue-retry'
foreach ($theme in 'dark','light') {
  foreach ($state in $resumeFixtureState,$steeringFixtureState,$retryFixtureState) {
    & $mockScript -DevEcoHome $DevEcoHome -Device $Device -OutputDir $OutputDir -Screen conversation -State $state -Theme $theme -SkipBuild:$SkipBuild -SkipInstall:$SkipInstall -ReduceMotion:($theme -eq 'light') | Out-Host
    $SkipBuild = $true
    $SkipInstall = $true
    $name = "$theme-$state"
    $initial = Save-QueueStep "$name-initial"
    if ($state -eq 'queue-retry') {
      $inputNode = Get-QueueControl $initial 'composer-input'
      & $hdc -t $Device shell "uitest uiInput inputText $($inputNode.x) $($inputNode.y) queue_retry_probe_dsh_04" | Out-Null
      Invoke-QueueControl (Save-QueueStep "$name-draft") 'composer-send'
      Start-Sleep -Milliseconds 1500
      Invoke-QueueControl (Save-QueueStep "$name-lost") 'queue-retry-unlock'
      Invoke-QueueControl (Save-QueueStep "$name-unlocked") 'composer-send'
      Assert-QueueText (Save-QueueStep "$name-confirmed") 'queue_retry_probe_dsh_04' 1
    } else {
      Invoke-QueueControl $initial 'queue-expand'
      $expanded = Save-QueueStep "$name-expanded"
      Assert-QueueText $expanded '先检查项目配置' 1
      Assert-QueueText $expanded '再验证构建结果' 1
      if ($state -eq 'queue-steering') {
        Assert-QueueText $expanded '等待干预' 1
        Invoke-QueueControl $expanded 'queue-steer-showcase-queue-second'
        Assert-QueueText (Save-QueueStep "$name-steered") '等待干预' 2
      } else {
        Invoke-QueueControl $expanded 'queue-resume'
        Invoke-QueueControl (Save-QueueStep "$name-running") 'composer-stop'
        $stopped = Save-QueueStep "$name-stopped"
        Assert-QueueText $stopped '先检查项目配置' 1
        Assert-QueueText $stopped '再验证构建结果' 1
        Invoke-QueueControl $stopped 'queue-resume'
        $null = Get-QueueControl (Save-QueueStep "$name-resumed") 'composer-stop'
      }
    }
    $results += [pscustomobject]@{ scenario = $state; theme = $theme; reducedMotion = ($theme -eq 'light') }
  }
}
@{ generatedAt = [DateTime]::UtcNow.ToString('o'); result = 'Passed'; variant = 'mock'
   hapSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $hap).Hash
   apiVersion = ((& $hdc -t $Device shell 'param get const.ohos.apiversion') -join '').Trim()
   scenarios = $results } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $captureDir 'manifest.json') -Encoding utf8
