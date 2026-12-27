$ErrorActionPreference = 'Stop'

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $PSScriptRoot 'build-harmony-bundle.ps1')

$failures = [Collections.Generic.List[string]]::new()
function Add-VerificationFailure {
  param([Parameter(Mandatory = $true)][string]$Message)
  $script:failures.Add($Message)
}

function Assert-Condition {
  param(
    [Parameter(Mandatory = $true)][bool]$Condition,
    [Parameter(Mandatory = $true)][string]$Message
  )
  if (-not $Condition) {
    Add-VerificationFailure $Message
  }
}

$validNames = @(
  'com.example.app',
  'io.github.example.dshharmony',
  'com.example.app_1',
  'com.example.my_app.release'
)
foreach ($name in $validNames) {
  try {
    Assert-HarmonyBundleName -BundleName $name
  } catch {
    Add-VerificationFailure "valid bundleName rejected: $name ($($_.Exception.Message))"
  }
}

$invalidNames = @(
  '',
  'short',
  'io.github',
  '1com.example.app',
  'com..example.app',
  'com._example.app',
  'com.example_.app',
  'com.example.app-',
  'com.example.app_',
  'com.exämple.app',
  ('com.example.' + ('a' * 120))
)
foreach ($name in $invalidNames) {
  $rejected = $false
  try {
    Assert-HarmonyBundleName -BundleName $name
  } catch {
    $rejected = $true
  }
  Assert-Condition $rejected "invalid bundleName accepted: $name"
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) (
  'dsh-custom-bundle-{0}' -f [Guid]::NewGuid().ToString('N')
)
New-Item -ItemType Directory -Path $tempRoot | Out-Null
try {
  $appPath = Join-Path $tempRoot 'app.json5'
  $profilePath = Join-Path $tempRoot 'build-profile.json5'
  $utf8 = [Text.UTF8Encoding]::new($false)
  $originalAppText = @"
{
  "app": {
    "bundleName": "io.github.stlin256.dshharmony",
    "vendor": "stlin256",
    "versionCode": 31
  }
}
"@
  $originalProfileText = @"
// synthetic fixture: JSON5 comments, unquoted keys and mixed quotes
{
  app: {
    products: [
      { name: 'default', bundleName: 'io.github.stlin256.dshharmony' },
      { name: "store", "bundleName": "io.github.stlin256.dshharmony" },
      { name: 'passkey', 'bundleName': 'io.github.stlin256.dshharmony' }
    ]
  }
}
"@
  function Reset-BundleFixture {
    [IO.File]::WriteAllText($appPath, $originalAppText, $utf8)
    [IO.File]::WriteAllText($profilePath, $originalProfileText, $utf8)
  }
  function Get-FileFingerprint {
    param([string]$Path)
    [Convert]::ToBase64String([IO.File]::ReadAllBytes($Path))
  }

  $customName = 'io.github.example.dshharmony'

  Reset-BundleFixture
  $appBefore = Get-FileFingerprint $appPath
  $profileBefore = Get-FileFingerprint $profilePath
  $simulatedFailure = ''
  try {
    Invoke-WithCustomHarmonyBundleName -AppConfigPath $appPath -ProfilePath $profilePath -BundleName $customName -Action {
      $app = [IO.File]::ReadAllText($appPath) | ConvertFrom-Json
      if ($app.app.bundleName -ne 'io.github.example.dshharmony') {
        throw 'App manifest was not updated during the build action.'
      }
      $profile = [IO.File]::ReadAllText($profilePath)
      $count = [regex]::Matches($profile, [regex]::Escape('io.github.example.dshharmony')).Count
      if ($count -ne 3) {
        throw "Expected all profile bundleName values to change, found $count."
      }
      if ($profile.Contains('io.github.stlin256.dshharmony')) {
        throw 'Old bundleName remained in the build profile.'
      }
      if (-not $profile.Contains('"bundleName": "io.github.example.dshharmony"')) {
        throw 'Quoted profile bundleName syntax was not preserved.'
      }
      if (-not $profile.Contains("'bundleName': 'io.github.example.dshharmony'")) {
        throw 'Single-quoted profile bundleName syntax was not preserved.'
      }
      throw 'simulated-build-failure'
    }
  } catch {
    $simulatedFailure = $_.Exception.Message
  }
  Assert-Condition ($simulatedFailure -eq 'simulated-build-failure') 'build failure was not propagated'
  Assert-Condition ((Get-FileFingerprint $appPath) -ceq $appBefore) 'app.json5 was not restored after build failure'
  Assert-Condition ((Get-FileFingerprint $profilePath) -ceq $profileBefore) 'build-profile.json5 was not restored after build failure'

  Reset-BundleFixture
  $appBefore = Get-FileFingerprint $appPath
  $profileBefore = Get-FileFingerprint $profilePath
  Invoke-WithCustomHarmonyBundleName -AppConfigPath $appPath -ProfilePath $profilePath -BundleName $customName -Action {
    $app = [IO.File]::ReadAllText($appPath) | ConvertFrom-Json
    if ($app.app.bundleName -ne 'io.github.example.dshharmony') {
      throw 'App manifest was not updated for the successful build action.'
    }
  }
  Assert-Condition ((Get-FileFingerprint $appPath) -ceq $appBefore) 'app.json5 was not restored after build success'
  Assert-Condition ((Get-FileFingerprint $profilePath) -ceq $profileBefore) 'build-profile.json5 was not restored after build success'

  Reset-BundleFixture
  $appBefore = Get-FileFingerprint $appPath
  $profileBefore = Get-FileFingerprint $profilePath
  Invoke-WithCustomHarmonyBundleName -AppConfigPath $appPath -ProfilePath $profilePath -BundleName '' -Action {
    $app = [IO.File]::ReadAllText($appPath) | ConvertFrom-Json
    if ($app.app.bundleName -ne 'io.github.stlin256.dshharmony') {
      throw 'Empty override changed the app manifest.'
    }
  }
  Assert-Condition ((Get-FileFingerprint $appPath) -ceq $appBefore) 'empty override changed app.json5'
  Assert-Condition ((Get-FileFingerprint $profilePath) -ceq $profileBefore) 'empty override changed build-profile.json5'

  Reset-BundleFixture
  $appBefore = Get-FileFingerprint $appPath
  $profileBefore = Get-FileFingerprint $profilePath
  $script:bundleActionRan = $false
  $invalidRejected = $false
  try {
    Invoke-WithCustomHarmonyBundleName -AppConfigPath $appPath -ProfilePath $profilePath -BundleName 'io.github' -Action {
      $script:bundleActionRan = $true
    }
  } catch {
    $invalidRejected = $true
  }
  Assert-Condition $invalidRejected 'transaction accepted an invalid bundleName'
  Assert-Condition (-not $script:bundleActionRan) 'invalid bundleName ran the build action'
  Assert-Condition ((Get-FileFingerprint $appPath) -ceq $appBefore) 'invalid bundleName changed app.json5'
  Assert-Condition ((Get-FileFingerprint $profilePath) -ceq $profileBefore) 'invalid bundleName changed build-profile.json5'
} finally {
  Remove-Item -LiteralPath $tempRoot -Recurse -Force
}

$buildScript = [IO.File]::ReadAllText((Join-Path $repo 'scripts/build-harmony.ps1'))
$buildInfo = [IO.File]::ReadAllText((
  Join-Path $repo 'harmony/entry/src/main/ets/services/BuildInfo.ets'
))
$releaseDoc = [IO.File]::ReadAllText((Join-Path $repo 'docs/RELEASE-PACKAGING.md'))
$readme = [IO.File]::ReadAllText((Join-Path $repo 'harmony/README.md'))
$readmeEn = [IO.File]::ReadAllText((Join-Path $repo 'harmony/README.en.md'))

Assert-Condition ($buildScript -match '\[string\]\$BundleName\s*=') 'build-harmony.ps1 does not expose -BundleName'
Assert-Condition ($buildScript -match "AppScope/app\.json5") 'build-harmony.ps1 does not reference AppScope/app.json5'
Assert-Condition ($buildScript -match 'Invoke-WithCustomHarmonyBundleName') 'build-harmony.ps1 does not use the transactional bundle helper'
Assert-Condition ($buildScript -match 'assembleApp') 'build-harmony.ps1 lost the assembleApp path'
Assert-Condition ($buildScript -match 'assembleHap') 'build-harmony.ps1 lost the assembleHap path'
Assert-Condition ($buildInfo -match 'installedBundleName\(\)') 'BuildInfo does not resolve its installed bundle name'
Assert-Condition ($buildInfo -match 'getBundleInfoForSelfSync[\s\S]*?\.name') 'BuildInfo does not read BundleInfo.name'

foreach ($token in @(
  '-BundleName',
  'AppScope/app.json5',
  'ets/modules.abc',
  'verify-custom-bundle.ps1',
  'hap-sign-tool',
  '-signCode 1',
  '-pwdInputMode 1',
  'ACCESS_FIDO2_ONLINEAUTH',
  'STORED',
  'CRC',
  'data descriptor',
  'leaf',
  'intermediate',
  'root'
)) {
  Assert-Condition ($releaseDoc.Contains($token)) "docs/RELEASE-PACKAGING.md is missing: $token"
}
Assert-Condition ($readme.Contains('-BundleName')) 'harmony/README.md does not document -BundleName'
Assert-Condition ($readmeEn.Contains('-BundleName')) 'harmony/README.en.md does not document -BundleName'

if ($failures.Count -gt 0) {
  foreach ($failure in $failures) {
    [Console]::Error.WriteLine("FAIL $failure")
  }
  exit 1
}

Write-Output 'Custom bundleName build contract passed.'
