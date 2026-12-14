$ErrorActionPreference = 'Stop'
$cleanup = Join-Path $PSScriptRoot '..\packaging\purge_windows_data.ps1'
Add-Type -Path (Join-Path $PSScriptRoot '..\packaging\DnevnikDataRemoval.cs')
. ([scriptblock]::Create((Get-Content -LiteralPath $cleanup -Encoding UTF8 -Raw)))

$root = Join-Path $env:RUNNER_TEMP ("Dnevnik-removal-" + [guid]::NewGuid())
try {
    $first = Join-Path $root 'First profile'
    $second = Join-Path $root 'Second profile'
    $firstLocal = Join-Path $first 'AppData\Local'
    $secondLocal = Join-Path $second 'AppData\Local'
    $one = Join-Path $firstLocal 'Dnevnik'
    $two = Join-Path $secondLocal 'KasovDnevnik'
    $archive = Join-Path $secondLocal 'Programs\Dnevnik\Архиви'
    $outside = Join-Path $secondLocal 'Other application'
    foreach ($directory in @($one, $two, $archive, $outside)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $directory 'keep-test.sqlite3') -Value 'test'
    }
    $accountFolder = Join-Path $one 'access'
    New-Item -ItemType Directory -Path $accountFolder | Out-Null
    Set-Content -LiteralPath (Join-Path $accountFolder 'accounts.sqlite3') -Value 'test accounts'

    Remove-DnevnikProfileData -ProfilePaths @($first, $second)
    foreach ($directory in @($one, $two, $archive)) {
        if (Test-Path -LiteralPath $directory) {
            throw "Data was not removed: $directory"
        }
    }
    $outsideFile = Join-Path $outside 'keep-test.sqlite3'
    if (-not (Test-Path -LiteralPath $outsideFile)) {
        throw 'Files outside the application folders were removed.'
    }

    New-Item -ItemType Junction -Path $one -Target $outside | Out-Null
    try {
        $blocked = $false
        try {
            Remove-DnevnikProfileData -ProfilePaths @($first)
        } catch {
            $blocked = $_.Exception.ToString().Contains('Redirected or linked path')
        }
        if (-not $blocked -or -not (Test-Path -LiteralPath $outsideFile)) {
            throw 'The removal must stop at a junction without touching its target.'
        }
    } finally {
        [IO.Directory]::Delete($one, $false)
    }
} finally {
    if (Test-Path -LiteralPath $root) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
