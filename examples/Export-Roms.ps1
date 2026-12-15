<#
.SYNOPSIS
Extracts the N64 ROMs from GameCube images and verifies them, like the default mode of the program GCIE.

.DESCRIPTION
Example for the GCIE module: Export-GCN64Rom writes the ROMs and returns the files, Test-N64Rom verifies them against
the lists of supported ROMs. Works in Windows PowerShell 5.1 and PowerShell 7.

.EXAMPLE
./Export-Roms.ps1 'D:\Games\collectors.iso' -Destination 'D:\Roms'

.EXAMPLE
Get-ChildItem 'D:\Games' -Filter *.iso | ./Export-Roms.ps1 -Destination 'D:\Roms'
#>
[CmdletBinding()]
param (
    # GameCube images (uncompressed GCM/ISO) or TGC files. Wildcards are allowed.
    [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
    [Alias('FullName')]
    [string[]] $Path,
    # Output folder. Default: the current location.
    [string] $Destination = '.',
    # Overwrites existing ROMs.
    [switch] $Force,
    # Uses only the cached lists of supported ROMs and does not contact GitHub.
    [switch] $NoUpdate
)

begin {
    # Uses the module next to this folder (as in the archive), otherwise an installed one
    $localModule = Join-Path (Split-Path $PSScriptRoot -Parent) 'GCIE'
    if (Test-Path -LiteralPath (Join-Path $localModule 'GCIE.psd1')) {
        Import-Module $localModule
    }
    else {
        Import-Module GCIE
    }
}

process {
    Export-GCN64Rom -Path $Path -Destination $Destination -Force:$Force | Test-N64Rom -NoUpdate:$NoUpdate
}
