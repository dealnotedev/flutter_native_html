#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$DefinesPath,

    [Parameter(Mandatory)]
    [string]$OutputPath,

    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9_.:-]+$')]
    [string]$Serial,

    [ValidateRange(1, 900)]
    [int]$TimeoutSeconds = 120,

    [switch]$BuildOnly,

    [string]$ApkPath
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$defines = (Resolve-Path -LiteralPath $DefinesPath).Path
$jobs = (Get-Content -Raw -LiteralPath $defines | ConvertFrom-Json -AsHashtable)['FNH_CORPUS_JOBS']
if ($jobs -isnot [string] -or [string]::IsNullOrWhiteSpace($jobs)) {
    throw 'The defines file must contain a nonempty FNH_CORPUS_JOBS string.'
}
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$adb = (Get-Command adb -CommandType Application | Select-Object -First 1).Source
$appPackage = 'tech.plink.flutter_html'

if ($BuildOnly -and $ApkPath) {
    throw 'Choose either -BuildOnly or -ApkPath.'
}

function Build-CorpusApk([string]$scratch) {
    $flutter = (Get-Command flutter -CommandType Application | Select-Object -First 1).Source
    $entrypoint = 'tool/email_corpus_device_capture.dart'
    if (-not (Test-Path -LiteralPath (Join-Path $project "example/$entrypoint") -PathType Leaf)) {
        throw 'The Flutter corpus capture entrypoint is missing from this checkout.'
    }
    $files = git -C $project -c core.quotePath=false ls-files --cached --others --exclude-standard
    if ($LASTEXITCODE -ne 0) { throw 'Failed to list source files.' }
    foreach ($file in ($files | Sort-Object -Unique)) {
        $source = Join-Path $project $file
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { continue }
        $target = Join-Path $scratch $file
        [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
        Copy-Item -LiteralPath $source -Destination $target
    }

    $oldAndroidHome = $env:ANDROID_HOME
    $oldAndroidSdk = $env:ANDROID_SDK_ROOT
    $sdk = Split-Path -Parent (Split-Path -Parent $adb)
    Push-Location -LiteralPath (Join-Path $scratch 'example')
    try {
        $env:ANDROID_HOME = $sdk
        $env:ANDROID_SDK_ROOT = $sdk
        & $flutter --no-version-check pub get --offline | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Flutter dependency resolution failed in $scratch." }
        & $flutter --no-version-check build apk --debug --no-pub --target $entrypoint `
            --target-platform android-x64 | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Flutter APK build failed in $scratch." }
        return (Resolve-Path -LiteralPath 'build/app/outputs/flutter-apk/app-debug.apk').Path
    } finally {
        Pop-Location
        $env:ANDROID_HOME = $oldAndroidHome
        $env:ANDROID_SDK_ROOT = $oldAndroidSdk
    }
}

function Capture-Corpus([string]$apk) {
    & $adb -s $Serial install -r -t $apk
    if ($LASTEXITCODE -ne 0) { throw "Could not install the corpus APK on $Serial." }
    # Flutter's Directory.systemTemp points to this app-private directory on Android.
    $jobs | & $adb -s $Serial shell -T "run-as $appPackage sh -c 'mkdir -p code_cache && cat > code_cache/fnh-device-jobs.json'"
    if ($LASTEXITCODE -ne 0) { throw "Could not send the Flutter corpus jobs to $Serial." }
    & $adb -s $Serial shell am start -W -S -n "$appPackage/.MainActivity"
    if ($LASTEXITCODE -ne 0) { throw "Could not start the corpus APK on $Serial." }

    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    do {
        $appPid = ((& $adb -s $Serial shell pidof $appPackage 2>$null) -join '').Trim()
        if ($appPid -match '^\d+$') {
            $log = (& $adb -s $Serial logcat -d --pid $appPid -v raw -s 'flutter:I') -join "`n"
            if ($LASTEXITCODE -ne 0) { throw "Could not read Flutter capture logs from $Serial." }
            $failure = [regex]::Match($log, '(?m)^FNH_CORPUS_ERROR=([^\r\n]+)')
            if ($failure.Success) { throw $failure.Groups[1].Value.Trim() }
            $marker = [regex]::Match($log, '(?m)^FNH_CORPUS_DUMP=([^\r\n]+)')
            if ($marker.Success) {
                $dumpPath = $marker.Groups[1].Value.Trim()
                if ($dumpPath -notmatch '^(?:/[A-Za-z0-9_][A-Za-z0-9_.-]*)+$') {
                    throw 'Flutter capture returned an invalid device path.'
                }
                $json = (& $adb -s $Serial exec-out run-as $appPackage cat $dumpPath) -join "`n"
                if ($LASTEXITCODE -ne 0) { throw "Could not pull Flutter capture from $Serial." }
                $dumps = ConvertFrom-Json -InputObject $json -NoEnumerate
                if ($dumps -isnot [array] -or $dumps.Count -eq 0) {
                    throw 'Expected a nonempty JSON array from Flutter capture.'
                }
                [IO.Directory]::CreateDirectory((Split-Path -Parent $output)) | Out-Null
                [IO.File]::WriteAllText($output, "$json`n", [Text.UTF8Encoding]::new($false))
                Write-Output "Captured $($dumps.Count) Flutter jobs on $Serial to $output"
                return
            }
        }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)

    throw "Flutter capture did not finish on $Serial within $TimeoutSeconds seconds."
}

$scratch = $null
$keepScratch = $false
try {
    if ($ApkPath) {
        $apk = (Resolve-Path -LiteralPath $ApkPath).Path
    } else {
        $tempDirectory = [IO.Path]::TrimEndingDirectorySeparator(
            (Get-Item -LiteralPath ([IO.Path]::GetTempPath())).FullName
        )
        $scratchName = 'fnh-flutter-android-' + [Guid]::NewGuid().ToString('N')
        $scratch = (New-Item -ItemType Directory -Path $tempDirectory -Name $scratchName).FullName
        $apk = Build-CorpusApk $scratch
    }

    if ($BuildOnly) {
        $keepScratch = $true
        Write-Output "APK=$apk"
        return
    }
    Capture-Corpus $apk
} finally {
    if ($scratch -and -not $keepScratch) {
        try {
            $target = Get-Item -LiteralPath $scratch -Force
            if (-not $target.PSIsContainer -or $target.FullName -ne $scratch -or
                $target.Name -ne $scratchName -or
                $target.Parent.FullName -ne $tempDirectory -or
                ($target.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Temporary build directory changed during capture.'
            }
            Remove-Item -LiteralPath $target.FullName -Recurse -Force
        } catch {
            Write-Warning "Could not remove temporary build directory '$scratch'. $($_.Exception.Message)"
        }
    }
}
