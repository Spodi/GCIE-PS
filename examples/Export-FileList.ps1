<#
.SYNOPSIS
Saves the list of all files of a GameCube image as a CSV file, e.g. to open it in a spreadsheet.

.DESCRIPTION
Example for the GCIE module: the objects of Get-GCFile are reduced to a few properties and passed to Export-Csv.
Works in Windows PowerShell 5.1 and PowerShell 7.

.EXAMPLE
./Export-FileList.ps1 'D:\Games\collectors.iso' -CsvPath files.csv
#>
[CmdletBinding()]
param (
    # A GameCube image (uncompressed GCM/ISO) or TGC file.
    [Parameter(Mandatory, Position = 0)]
    [string] $LiteralPath,
    # The CSV file to write.
    [Parameter(Mandatory, Position = 1)]
    [string] $CsvPath
)

# Uses the module next to this folder (as in the archive), otherwise an installed one
$localModule = Join-Path (Split-Path $PSScriptRoot -Parent) 'GCIE'
if (Test-Path -LiteralPath (Join-Path $localModule 'GCIE.psd1')) {
    Import-Module $localModule
}
else {
    Import-Module GCIE
}

# UTF-8: file names can contain Japanese characters (Windows PowerShell 5.1 writes a BOM, which spreadsheets expect)
Get-GCFile -LiteralPath $LiteralPath |
    Sort-Object FileOffset |
    Select-Object FullName, Size, FileOffset, Index |
    Export-Csv -LiteralPath $CsvPath -NoTypeInformation -Encoding UTF8
