<#
.SYNOPSIS
Verifies all N64 ROMs in a folder and its subfolders and shows which of them are supported.

.DESCRIPTION
Example for the GCIE module: Test-N64Rom gets the files from Get-ChildItem, the results are reduced to one line per ROM.
Works in Windows PowerShell 5.1 and PowerShell 7.

.EXAMPLE
./Test-RomFolder.ps1 'D:\Roms' | Format-Table
#>
[CmdletBinding()]
param (
    # The folder with the ROMs (.z64, .v64, .n64).
    [Parameter(Mandatory, Position = 0)]
    [string] $Folder,
    # Uses only the cached lists of supported ROMs and does not contact GitHub.
    [switch] $NoUpdate
)

# Uses the module next to this folder (as in the archive), otherwise an installed one
$localModule = Join-Path (Split-Path $PSScriptRoot -Parent) 'GCIE'
if (Test-Path -LiteralPath (Join-Path $localModule 'GCIE.psd1')) {
    Import-Module $localModule
}
else {
    Import-Module GCIE
}

Get-ChildItem -LiteralPath $Folder -Recurse -File -Include '*.z64', '*.v64', '*.n64' |
    Test-N64Rom -NoUpdate:$NoUpdate |
    Select-Object Name,
    @{ Name = 'Supported'; Expression = { $_.Matches.Count -gt 0 } },
    @{ Name = 'Matches'; Expression = { ($_.Matches | ForEach-Object { $_.ToString() }) -join '; ' } },
    SHA1
