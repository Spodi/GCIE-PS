<#
.SYNOPSIS
Searches the file systems of one or more GameCube images, including the contents of TGC files.

.DESCRIPTION
Example for the GCIE module: Get-GCFile lists the files of every image, the results are filtered by size and returned
with the name of the image they are in. Works in Windows PowerShell 5.1 and PowerShell 7.

.EXAMPLE
./Find-Files.ps1 'D:\Games\*.iso' -Filter '*.thp' | Sort-Object Size -Descending

.EXAMPLE
./Find-Files.ps1 'D:\Games\collectors.iso' -MinSize 1MB | Format-Table
#>
[CmdletBinding()]
param (
    # GameCube images (uncompressed GCM/ISO) or TGC files. Wildcards are allowed.
    [Parameter(Mandatory, Position = 0)]
    [string[]] $Path,
    # Wildcard pattern for the full path inside of the image, e.g. '*.thp' or '/tgc/*'.
    [string] $Filter = '*',
    # Only files of at least this size (in bytes, e.g. 1MB).
    [long] $MinSize = 0
)

# Uses the module next to this folder (as in the archive), otherwise an installed one
$localModule = Join-Path (Split-Path $PSScriptRoot -Parent) 'GCIE'
if (Test-Path -LiteralPath (Join-Path $localModule 'GCIE.psd1')) {
    Import-Module $localModule
}
else {
    Import-Module GCIE
}

Get-GCFile -Path $Path -Filter $Filter |
    Where-Object Size -GE $MinSize |
    Select-Object @{ Name = 'Image'; Expression = { Split-Path $_.ImagePath -Leaf } }, FullName, Size, FileOffset
