[CmdletBinding()]
param([switch]$LaunchOnly)

$ErrorActionPreference = 'Stop'
$workspace = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Push-Location -LiteralPath $workspace
try {
    if (-not $LaunchOnly) {
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw 'Flutter dependency resolution failed.' }

        flutter analyze --no-pub
        if ($LASTEXITCODE -ne 0) { throw 'Flutter analysis failed.' }

        flutter test --no-pub
        if ($LASTEXITCODE -ne 0) { throw 'Flutter tests failed.' }

        dart build cli -t bin/dev01_probe.dart -o build/dev01_cli
        if ($LASTEXITCODE -ne 0) { throw 'DEV-01 CLI build failed.' }

        flutter build windows --release --no-pub --target=tool/dev01/windows_probe.dart
        if ($LASTEXITCODE -ne 0) { throw 'DEV-01 Flutter Windows build failed.' }
    }

    $cli = (Resolve-Path -LiteralPath 'build/dev01_cli/bundle/bin/dev01_probe.exe').Path
    $runner = (Resolve-Path -LiteralPath 'build/windows/x64/runner/Release/frodigy.exe').Path
    $scratch = Join-Path $workspace '.dart_tool\dev01'
    Start-Process -FilePath $runner -WorkingDirectory (Split-Path -Parent $runner) `
        -ArgumentList ('"{0}" "{1}"' -f $cli, $scratch)
} finally {
    Pop-Location
}
