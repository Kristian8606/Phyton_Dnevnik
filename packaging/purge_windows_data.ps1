param([string]$InstallationDirectory)

$ErrorActionPreference = 'Stop'

# Load the cleanup code embedded in the installer.
# DNEVNIK_REMOVAL_ASSEMBLY

function Remove-DnevnikInstallationArchive([string]$Directory) {
    [DnevnikDataRemoval]::Remove((Join-Path $Directory 'Архиви'))
}

function Remove-DnevnikProfileData([string[]]$ProfilePaths) {
    foreach ($profilePath in $ProfilePaths) {
        $localData = Join-Path $profilePath 'AppData\Local'
        foreach ($folder in @('Dnevnik', 'KasovDnevnik')) {
            [DnevnikDataRemoval]::Remove((Join-Path $localData $folder))
            $program = Join-Path $localData "Programs\$folder"
            Remove-DnevnikInstallationArchive -Directory $program
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        if ($InstallationDirectory) {
            Remove-DnevnikInstallationArchive -Directory $InstallationDirectory
            exit 0
        }
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = [Security.Principal.WindowsPrincipal]::new($identity)
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            exit 2
        }
        if (Get-Process -Name 'Dnevnik', 'KasovDnevnik' -ErrorAction SilentlyContinue) {
            exit 3
        }
        $profiles = Get-CimInstance -ClassName Win32_UserProfile -Filter 'Special = FALSE'
        if (-not $profiles) {
            exit 4
        }
        Remove-DnevnikProfileData -ProfilePaths $profiles.LocalPath
        exit 0
    } catch {
        [Console]::Error.WriteLine($_.ToString())
        exit 1
    }
}
