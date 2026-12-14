param([string]$InstalledApplication)

$ErrorActionPreference = 'Stop'

if ($InstalledApplication) {
    $archive = Join-Path $InstalledApplication 'Архиви'
    New-Item -ItemType Directory -Path $archive | Out-Null
    $automaticArchive = Join-Path $archive 'Автоматичен архив.sqlite3'
    $restoreArchive = Join-Path $archive 'dnevnik-before-restore-20261214-000000-000000.sqlite3'
    python -c "import sys; from datetime import date; from pathlib import Path; from cash_ledger.ledger import Ledger; Ledger(Path(sys.argv[1])).save(date.today(), {'income': '42'})" $automaticArchive
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the SQLite archive fixture.' }
    Copy-Item -LiteralPath $automaticArchive -Destination $restoreArchive
    (Get-Item -LiteralPath $restoreArchive).IsReadOnly = $true
    if (@(Get-ChildItem -LiteralPath $archive -File).Count -ne 2) {
        throw 'Expected exactly two SQLite files in the archive directory.'
    }

    $build = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\build\uninstall-data.iss') -Raw
    $fields = [regex]::Matches($build, "'([A-Za-z0-9/+=]+)'")
    $digest = $fields[$fields.Count - 1].Groups[1].Value
    $payload = ($fields | Select-Object -SkipLast 1 | ForEach-Object { $_.Groups[1].Value }) -join ''
    $payloadFile = Join-Path $env:RUNNER_TEMP ("Dnevnik-payload-" + [guid]::NewGuid() + ".txt")
    try {
        Set-Content -LiteralPath $payloadFile -Value $payload -Encoding ASCII -NoNewline
        $payloadPathCodes = ($payloadFile.ToCharArray() | ForEach-Object { [int]$_ }) -join ','
        $installPathCodes = ($InstalledApplication.ToCharArray() | ForEach-Object { [int]$_ }) -join ','
        $command = @'
$ErrorActionPreference = 'Stop'
$path = -join [char[]]@(__PAYLOAD_PATH__)
$data = [Convert]::FromBase64String([IO.File]::ReadAllText($path))
$digest = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($data))
if ($digest.Replace('-', '') -ne '__DIGEST__') { exit 5 }
& ([ScriptBlock]::Create([Text.Encoding]::Unicode.GetString($data))) -InstallationDirectory (-join [char[]]@(__INSTALL_PATH__))
exit $LASTEXITCODE
'@
        $command = $command.Replace('__PAYLOAD_PATH__', $payloadPathCodes)
        $command = $command.Replace('__INSTALL_PATH__', $installPathCodes).Replace('__DIGEST__', $digest)
        $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        & $powershell -NoProfile -NonInteractive -EncodedCommand $encodedCommand
        if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $archive)) {
            throw 'The packaged removal command did not remove the archive and its contents.'
        }
        if (-not (Test-Path -LiteralPath (Join-Path $InstalledApplication 'Dnevnik.exe'))) {
            throw 'The removal command removed the application before uninstall.'
        }
    } finally {
        Remove-Item -LiteralPath $payloadFile -ErrorAction SilentlyContinue
    }
    return
}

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

    $customInstall = Join-Path $root 'Custom installation'
    $customArchive = Join-Path $customInstall 'Архиви'
    New-Item -ItemType Directory -Path $customArchive -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $customArchive 'archive.sqlite3') -Value 'test'
    $marker = Join-Path $customInstall 'Dnevnik.exe'
    Set-Content -LiteralPath $marker -Value 'test'
    Remove-DnevnikInstallationArchive -Directory $customInstall
    if ((Test-Path -LiteralPath $customArchive) -or -not (Test-Path -LiteralPath $marker)) {
        throw 'Only the archive folder should be removed from a custom installation.'
    }

    $readOnlyInstall = Join-Path $root 'Read-only archive'
    $readOnlyArchive = Join-Path $readOnlyInstall 'Архиви'
    New-Item -ItemType Directory -Path $readOnlyArchive -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $readOnlyArchive 'automatic.sqlite3') -Value 'test'
    $readOnlyFile = Join-Path $readOnlyArchive 'before-restore.sqlite3'
    Set-Content -LiteralPath $readOnlyFile -Value 'test'
    (Get-Item -LiteralPath $readOnlyFile).IsReadOnly = $true
    try {
        Remove-DnevnikInstallationArchive -Directory $readOnlyInstall
        if (Test-Path -LiteralPath $readOnlyArchive) {
            throw 'The removal reported success but the archive directory remains.'
        }
        Write-Host 'Read-only archive test: removed both files and the archive folder.'
    } finally {
        if (Test-Path -LiteralPath $readOnlyFile) {
            (Get-Item -LiteralPath $readOnlyFile).IsReadOnly = $false
        }
    }

    $lockedInstall = Join-Path $root 'Locked archive'
    $lockedArchive = Join-Path $lockedInstall 'Архиви'
    New-Item -ItemType Directory -Path $lockedArchive -Force | Out-Null
    $lockedFile = Join-Path $lockedArchive 'locked.sqlite3'
    Set-Content -LiteralPath $lockedFile -Value 'test'
    $lock = [IO.File]::Open($lockedFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        $blocked = $false
        try {
            Remove-DnevnikInstallationArchive -Directory $lockedInstall
        } catch {
            $problem = $_.Exception.GetBaseException()
            if ($problem -isnot [ComponentModel.Win32Exception] -or $problem.NativeErrorCode -ne 32) {
                throw
            }
            $blocked = $true
        }
        if (-not $blocked -or -not (Test-Path -LiteralPath $lockedFile)) {
            throw 'An open archive should cause a sharing error and remain intact.'
        }
    } finally {
        $lock.Dispose()
    }
    Remove-DnevnikInstallationArchive -Directory $lockedInstall
    if (Test-Path -LiteralPath $lockedArchive) {
        throw 'Retry did not remove the archive after the file was closed.'
    }
    Write-Host 'Locked archive test: reported the sharing error, then deleted the folder after closing the file.'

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
