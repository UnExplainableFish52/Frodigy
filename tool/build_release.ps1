[CmdletBinding()]
param(
    [switch]$SkipTests,
    [switch]$SkipZip
)

$ErrorActionPreference = 'Stop'
$workspace = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$flutter = if (Test-Path 'C:\dev\flutter\bin\flutter.bat') { 'C:\dev\flutter\bin\flutter.bat' } else { 'flutter' }
$dart = if (Test-Path 'C:\dev\flutter\bin\dart.bat') { 'C:\dev\flutter\bin\dart.bat' } else { 'dart' }

Push-Location -LiteralPath $workspace
try {
    Write-Host '==> Running analyzer...'
    & $flutter analyze --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Flutter analysis failed.' }

    if (-not $SkipTests) {
        Write-Host '==> Running test suite...'
        & $flutter test --no-pub
        if ($LASTEXITCODE -ne 0) { throw 'Flutter tests failed.' }
    }

    Write-Host '==> Building companion Dart CLI release bundle...'
    $cliOut = Join-Path $workspace 'build\frodigy_cli'
    if (Test-Path $cliOut) { Remove-Item -Recurse -Force $cliOut }
    & $dart build cli -t bin/frodigy_cli.dart -o $cliOut
    if ($LASTEXITCODE -ne 0) { throw 'Dart CLI release build failed.' }

    Write-Host '==> Building Flutter Windows release bundle...'
    & $flutter build windows --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Flutter Windows release build failed.' }

    $appDir = Join-Path $workspace 'build\windows\x64\runner\Release'
    $cliBundleDir = Join-Path $cliOut 'bundle'
    $cliExe = Join-Path $cliBundleDir 'bin\frodigy_cli.exe'

    Write-Host '==> Verifying bundled executables and SQLite runtime...'
    if (-not (Test-Path (Join-Path $appDir 'frodigy.exe'))) {
        throw 'Missing frodigy.exe in release output.'
    }
    if (-not (Test-Path $cliExe)) {
        throw 'Missing frodigy_cli.exe in CLI bundle output.'
    }

    $appSqlite = Get-ChildItem -Path $appDir -Recurse -Filter 'sqlite3*.dll' -ErrorAction SilentlyContinue
    $cliSqlite = Get-ChildItem -Path $cliBundleDir -Recurse -Filter 'sqlite3*.dll' -ErrorAction SilentlyContinue
    if (-not $appSqlite) {
        throw 'No sqlite3*.dll found inside Windows release bundle.'
    }
    Write-Host ('    App SQLite DLL(s): ' + (($appSqlite | ForEach-Object { $_.FullName.Replace($workspace, '.') }) -join ', '))
    if (-not $cliSqlite) {
        throw 'No sqlite3*.dll found inside CLI release bundle.'
    }
    Write-Host ('    CLI SQLite DLL(s): ' + (($cliSqlite | ForEach-Object { $_.FullName.Replace($workspace, '.') }) -join ', '))

    $versionText = (& $cliExe version) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw 'CLI version smoke check failed.' }
    $versionObj = $versionText | ConvertFrom-Json
    if (-not $versionObj.ok -or $versionObj.schema_version -ne 4) {
        throw "Unexpected CLI version payload: $versionText"
    }
    if ([version]$versionObj.sqlite_version -lt [version]'3.51.3') {
        throw "Bundled SQLite $($versionObj.sqlite_version) is older than required 3.51.3 (WAL-reset fix)."
    }
    Write-Host "    CLI version ok: schema v$($versionObj.schema_version), batch v$($versionObj.batch_version), SQLite $($versionObj.sqlite_version)"

    if (-not $SkipZip) {
        Write-Host '==> Packaging clean release ZIP...'
        $releaseRoot = Join-Path $workspace 'build\release'
        $stageDir = Join-Path $releaseRoot 'Frodigy'
        $zipPath = Join-Path $releaseRoot 'frodigy-windows-x64.zip'

        if (Test-Path $stageDir) { Remove-Item -Recurse -Force $stageDir }
        if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
        New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

        Copy-Item -Path (Join-Path $appDir '*') -Destination $stageDir -Recurse -Force
        $cliStage = Join-Path $stageDir 'cli'
        New-Item -ItemType Directory -Force -Path $cliStage | Out-Null
        Copy-Item -Path (Join-Path $cliBundleDir '*') -Destination $cliStage -Recurse -Force
        Copy-Item -Path (Join-Path $workspace 'README.md') -Destination (Join-Path $stageDir 'README.md') -Force

        Compress-Archive -Path $stageDir -DestinationPath $zipPath -CompressionLevel Optimal
        $sizeMb = [Math]::Round((Get-Item $zipPath).Length / 1MB, 2)
        Write-Host "==> Release archive ready: $zipPath ($sizeMb MB)"
    }
} finally {
    Pop-Location
}
