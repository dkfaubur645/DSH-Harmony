# Shared helpers for compiling with a temporary custom HarmonyOS bundle name.

function Assert-HarmonyBundleName {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)]
    [AllowEmptyString()]
    [string]$BundleName
  )

  $pattern = '^(?:[a-zA-Z](?:[A-Za-z0-9_]*[0-9a-zA-Z])?)(?:\.[0-9a-zA-Z](?:[A-Za-z0-9_]*[0-9a-zA-Z])?){2,}$'
  $byteLength = [Text.Encoding]::UTF8.GetByteCount($BundleName)
  if ($BundleName.Length -lt 7 -or $byteLength -gt 128 -or $BundleName -notmatch $pattern) {
    throw ("Invalid bundleName '{0}'. Use a reverse-domain name of 7-128 ASCII bytes with at least three labels; each label must start and end with a letter or digit, and underscores may appear inside a label." -f $BundleName)
  }
}

function Get-HarmonyAppBundleName {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)]
    [string]$AppConfigPath
  )

  $resolved = (Resolve-Path -LiteralPath $AppConfigPath).Path
  $config = [IO.File]::ReadAllText($resolved) | ConvertFrom-Json
  if ($null -eq $config -or $null -eq $config.app) {
    throw "App configuration has no app object: $resolved"
  }
  $bundleName = [string]$config.app.bundleName
  if ([string]::IsNullOrEmpty($bundleName)) {
    throw "App configuration has no app.bundleName: $resolved"
  }
  Assert-HarmonyBundleName -BundleName $bundleName
  Write-Output $bundleName
}

function Update-HarmonyProfileBundleName {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)]
    [AllowEmptyString()]
    [string]$Text,
    [Parameter(Mandatory = $true)]
    [string]$BundleName
  )

  Assert-HarmonyBundleName -BundleName $BundleName
  # Product-level overrides take precedence over AppScope/app.json5, and
  # newer JSON5 templates may quote the key as well as the value.
  $pattern = '(?m)(?<prefix>(?:"bundleName"|''bundleName''|\bbundleName)\s*:\s*)(?<quote>[''"])(?<value>[^''"\r\n]*)\k<quote>'
  $replacement = '${prefix}${quote}' + $BundleName + '${quote}'
  [regex]::Replace($Text, $pattern, $replacement)
}

function Invoke-WithCustomHarmonyBundleName {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)]
    [string]$AppConfigPath,
    [AllowNull()]
    [AllowEmptyString()]
    [string]$ProfilePath = '',
    [AllowNull()]
    [AllowEmptyString()]
    [string]$BundleName = '',
    [Parameter(Mandatory = $true)]
    [scriptblock]$Action
  )

  $resolvedApp = (Resolve-Path -LiteralPath $AppConfigPath).Path
  $resolvedProfile = $null
  $originalAppBytes = $null
  $originalProfileBytes = $null
  $appChanged = $false
  $profileChanged = $false

  try {
    if ($null -ne $BundleName -and $BundleName.Length -gt 0) {
      Assert-HarmonyBundleName -BundleName $BundleName
      $originalAppBytes = [IO.File]::ReadAllBytes($resolvedApp)
      if ($null -ne $ProfilePath -and $ProfilePath.Length -gt 0) {
        $resolvedProfile = (Resolve-Path -LiteralPath $ProfilePath).Path
        $originalProfileBytes = [IO.File]::ReadAllBytes($resolvedProfile)
      }

      $appConfig = [IO.File]::ReadAllText($resolvedApp) | ConvertFrom-Json
      if ($null -eq $appConfig -or $null -eq $appConfig.app) {
        throw "App configuration has no app object: $resolvedApp"
      }
      $appConfig.app.bundleName = $BundleName
      $appJson = ($appConfig | ConvertTo-Json -Depth 20) + [Environment]::NewLine
      $appChanged = $true
      [IO.File]::WriteAllText($resolvedApp, $appJson, [Text.UTF8Encoding]::new($false))

      if ($null -ne $resolvedProfile) {
        $profileText = [IO.File]::ReadAllText($resolvedProfile)
        $updatedProfileText = Update-HarmonyProfileBundleName -Text $profileText -BundleName $BundleName
        if (-not [string]::Equals($profileText, $updatedProfileText, [StringComparison]::Ordinal)) {
          $profileChanged = $true
          [IO.File]::WriteAllText($resolvedProfile, $updatedProfileText, [Text.UTF8Encoding]::new($false))
        }
      }
    }

    & $Action
  } finally {
    $restoreErrors = [Collections.Generic.List[string]]::new()
    try {
      if ($profileChanged) {
        [IO.File]::WriteAllBytes($resolvedProfile, $originalProfileBytes)
      }
    } catch {
      $restoreErrors.Add($_.Exception.Message)
    }
    try {
      if ($appChanged) {
        [IO.File]::WriteAllBytes($resolvedApp, $originalAppBytes)
      }
    } catch {
      $restoreErrors.Add($_.Exception.Message)
    }
    if ($restoreErrors.Count -gt 0) {
      throw ("Failed to restore temporary bundle configuration: {0}" -f ($restoreErrors -join '; '))
    }
  }
}
