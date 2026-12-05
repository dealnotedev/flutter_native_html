param(
  [Parameter(Mandatory = $true)][string] $Jobs,
  [Parameter(Mandatory = $true)][string] $Output,
  [Parameter(Mandatory = $true)][string] $Serial,
  [string] $Sdk = $env:ANDROID_HOME,
  [string] $Jdk = $env:JAVA_HOME,
  [ValidateRange(5, 600)][int] $TimeoutSeconds = 90
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

function Invoke-Checked([string] $Program, [string[]] $Arguments) {
  & $Program @Arguments
  if ($LASTEXITCODE -ne 0) {
    throw "$(Split-Path $Program -Leaf) exited with status $LASTEXITCODE."
  }
}

if (-not $Sdk) { $Sdk = $env:ANDROID_SDK_ROOT }
if (-not $Sdk) {
  $adbCommand = Get-Command adb -ErrorAction SilentlyContinue
  if ($adbCommand) { $Sdk = Split-Path (Split-Path $adbCommand.Source -Parent) -Parent }
}
if (-not $Sdk -or -not $Jdk) {
  throw 'Set ANDROID_HOME and JAVA_HOME or pass -Sdk and -Jdk.'
}

$adb = Join-Path $Sdk 'platform-tools/adb.exe'
$java = Join-Path $Jdk 'bin/java.exe'
$javac = Join-Path $Jdk 'bin/javac.exe'
$keytool = Join-Path $Jdk 'bin/keytool.exe'
$buildTools = Get-ChildItem -LiteralPath (Join-Path $Sdk 'build-tools') -Directory |
  Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
  Sort-Object { [version] $_.Name } -Descending |
  Select-Object -First 1
$platform = Get-ChildItem -LiteralPath (Join-Path $Sdk 'platforms') -Directory |
  Where-Object { $_.Name -match '^android-\d+$' } |
  Sort-Object { [int] $_.Name.Substring(8) } -Descending |
  Select-Object -First 1
if (-not $buildTools -or -not $platform) {
  throw 'The Android SDK must include build-tools and an installed Android platform.'
}
$androidJar = Join-Path $platform.FullName 'android.jar'
$aapt = Join-Path $buildTools.FullName 'aapt2.exe'
$d8 = Join-Path $buildTools.FullName 'lib/d8.jar'
$apkSigner = Join-Path $buildTools.FullName 'lib/apksigner.jar'
$zipalign = Join-Path $buildTools.FullName 'zipalign.exe'

$jobsPath = (Resolve-Path -LiteralPath $Jobs).Path
$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$input = Get-Content -LiteralPath $jobsPath -Raw -Encoding utf8 | ConvertFrom-Json
if (-not $input.jobs -or -not $input.script) {
  throw 'Expected JSON with a script and a nonempty jobs array.'
}
$state = Invoke-Checked $adb @('-s', $Serial, 'get-state')
if ($state -ne 'device') { throw "Android serial $Serial is not ready." }

$identity = [guid]::NewGuid().ToString('N')
$package = "dev.fnh.corpus.android.capture$identity"
$temporaryRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$work = Join-Path $temporaryRoot "fnh-webview-$identity"
$installed = $false
New-Item -ItemType Directory -Path $work | Out-Null
try {
  $assets = Join-Path $work 'assets'
  $classes = Join-Path $work 'classes'
  $dex = Join-Path $work 'dex'
  New-Item -ItemType Directory -Path @($assets, $classes, $dex) | Out-Null
  Copy-Item -LiteralPath $jobsPath -Destination (Join-Path $assets 'jobs.json')

  Invoke-Checked $javac @(
    '--release', '8', '-Xlint:-options', '-classpath', $androidJar, '-d', $classes,
    (Join-Path $PSScriptRoot 'CaptureActivity.java')
  )
  $classFiles = @(Get-ChildItem -LiteralPath $classes -Recurse -Filter '*.class' |
    ForEach-Object FullName)
  Invoke-Checked $java (@(
    '-cp', $d8, 'com.android.tools.r8.D8', '--lib', $androidJar,
    '--min-api', '26', '--output', $dex
  ) + $classFiles)

  $unsigned = Join-Path $work 'unsigned.apk'
  $aligned = Join-Path $work 'aligned.apk'
  $signed = Join-Path $work 'capture.apk'
  Invoke-Checked $aapt @(
    'link', '--manifest', (Join-Path $PSScriptRoot 'AndroidManifest.xml'),
    '--rename-manifest-package', $package, '-I', $androidJar, '-A', $assets, '-o', $unsigned
  )
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [IO.Compression.ZipFile]::Open($unsigned, [IO.Compression.ZipArchiveMode]::Update)
  try {
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
      $zip, (Join-Path $dex 'classes.dex'), 'classes.dex'
    ) | Out-Null
  } finally {
    $zip.Dispose()
  }
  Invoke-Checked $zipalign @('4', $unsigned, $aligned)

  $keystore = Join-Path $work 'capture.jks'
  $testPassword = 'fixture-signing'
  Invoke-Checked $keytool @(
    '-genkeypair', '-noprompt', '-keystore', $keystore, '-storepass', $testPassword,
    '-keypass', $testPassword, '-alias', 'capture', '-dname', 'CN=WebView Fixture Capture',
    '-keyalg', 'RSA', '-keysize', '2048', '-validity', '2'
  )
  Invoke-Checked $java @(
    '-jar', $apkSigner, 'sign', '--ks', $keystore, '--ks-pass', "pass:$testPassword",
    '--key-pass', "pass:$testPassword", '--out', $signed, $aligned
  )
  Invoke-Checked $adb @('-s', $Serial, 'install', $signed)
  $installed = $true
  Invoke-Checked $adb @(
    '-s', $Serial, 'shell', 'am', 'start', '-n', "$package/dev.fnh.corpus.android.CaptureActivity"
  )

  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  $json = $null
  do {
    & $adb -s $Serial shell run-as $package test -f files/capture.json
    if ($LASTEXITCODE -eq 0) {
      $json = (Invoke-Checked $adb @(
        '-s', $Serial, 'exec-out', 'run-as', $package, 'cat', 'files/capture.json'
      )) -join "`n"
      break
    }
    Start-Sleep -Milliseconds 350
  } while ((Get-Date) -lt $deadline)

  if (-not $json) { throw "No Android WebView capture within $TimeoutSeconds seconds." }
  $parsed = $json | ConvertFrom-Json
  if ($json.TrimStart().StartsWith('{')) { throw "Android capture failed: $($parsed.error)" }
  if (@($parsed).Count -ne @($input.jobs).Count) { throw 'Android capture is incomplete.' }
  [IO.Directory]::CreateDirectory((Split-Path $outputPath -Parent)) | Out-Null
  [IO.File]::WriteAllText($outputPath, $json, [Text.UTF8Encoding]::new($false))
  $provider = @($parsed)[0].platform
  Write-Output "Captured $(@($parsed).Count) layouts with Android API $($provider.apiLevel) WebView $($provider.version)."
  Write-Output $outputPath
} finally {
  if ($installed) {
    & $adb -s $Serial uninstall $package | Out-Null
  }
  $resolved = Get-Item -LiteralPath $work -ErrorAction SilentlyContinue
  if ($resolved -and $resolved.FullName -eq $work -and
      $resolved.FullName.StartsWith($temporaryRoot, [StringComparison]::OrdinalIgnoreCase) -and
      -not ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    Remove-Item -LiteralPath $work -Recurse -Force
  }
}
