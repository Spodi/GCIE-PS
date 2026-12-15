<#
.SYNOPSIS
Tests the PowerShell module GCIE and the examples of an unpacked PowerShell archive. Called by Test-Build.ps1.

.DESCRIPTION
Runs in Windows PowerShell 5.1 and in PowerShell 7, so this file must stay compatible with 5.1 and contain only ASCII
characters (5.1 reads files without BOM in the ANSI code page). Prints one PASS/FAIL line per check.
Exit code: 0 if all checks passed, 1 otherwise.
#>
[CmdletBinding()]
param (
    # Unpacked PowerShell archive (contains the folders GCIE and examples)
    [Parameter(Mandatory)] [string] $ArchiveRoot,
    # Folder with test.gcm and standalone.tgc from mkimg.py
    [Parameter(Mandatory)] [string] $ImageFolder,
    # Empty folder for output files
    [Parameter(Mandatory)] [string] $WorkFolder
)

$ErrorActionPreference = 'Stop'
$script:failed = 0
function Assert {
    param([bool] $Condition, [string] $Message)
    if ($Condition) {
        Write-Host "PASS  [$($PSVersionTable.PSVersion.Major)] $Message"
    }
    else {
        Write-Host "FAIL  [$($PSVersionTable.PSVersion.Major)] $Message"
        $script:failed++
    }
}

try {
    # Own cache folder, so the test neither uses nor changes the real cache of the user
    $env:GCIE_CACHE_DIR = Join-Path $WorkFolder 'cache'
    $image = Join-Path $ImageFolder 'test.gcm'
    $examples = Join-Path $ArchiveRoot 'examples'

    Import-Module (Join-Path $ArchiveRoot 'GCIE')
    $module = Get-Module GCIE
    Assert ($module -and $module.ExportedCmdlets.Count -eq 7) "Import-Module: 7 cmdlets, version $($module.Version)"

    # Relative paths are resolved against the PowerShell location, not the working directory of the process
    Push-Location -LiteralPath $ImageFolder
    try {
        $disc = Get-GCImage test.gcm -WarningAction SilentlyContinue
    }
    finally {
        Pop-Location
    }
    Assert ($disc -is [GC.Disc] -and $disc.Header.GameCode.Region -eq 'Europe_P') 'Get-GCImage with a relative path'

    $files = @(Get-GCFile $image -WarningAction SilentlyContinue)
    Assert ($files.Count -eq 11) "Get-GCFile: 11 files ($($files.Count))"
    # Japanese name, written with \u escapes to keep this file ASCII
    Assert (@($files | Where-Object { $_.FullName -match '^/\u30D5\u30A1\u30A4\u30EB/\u65E5\u672C\u8A9E\.txt$' }).Count -eq 1) 'Get-GCFile: Shift-JIS name decoded'
    Assert (@(Get-GCFile $image -Filter '*.n64' -WarningAction SilentlyContinue).Count -eq 3) 'Get-GCFile -Filter: 3 ROMs'

    # Pipeline from Get-ChildItem (binds -LiteralPath by PSPath), also with wildcard characters in the name
    $bracketImage = Join-Path $WorkFolder 'test [!].gcm'
    Copy-Item -LiteralPath $image -Destination $bracketImage
    $fromPipeline = @(Get-ChildItem -LiteralPath $bracketImage | Get-GCFile -WarningAction SilentlyContinue)
    Assert ($fromPipeline.Count -eq 11) 'Get-GCFile from Get-ChildItem, file name with [ ]'
    Assert ((Get-GCImage -LiteralPath $bracketImage -WarningAction SilentlyContinue) -is [GC.Disc]) 'Get-GCImage -LiteralPath with [ ]'

    # Export-GCFile: folder structure, TGC passed in is written as a file
    $out = Join-Path $WorkFolder 'out'
    $written = @(Get-GCFile $image -Filter '*/a.bin' -WarningAction SilentlyContinue | Export-GCFile -Destination $out -PassThru)
    Assert ($written.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $out 'tgc/zelda.tgc/sub/a.bin'))) 'Export-GCFile: folder structure rebuilt'
    $written = @(Get-GCFile $image -Filter '*/deep.tgc' -WarningAction SilentlyContinue | Export-GCFile -Destination $out -PassThru)
    Assert ($written.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $out 'tgc/Nested.TGC/deep.tgc') -PathType Leaf)) 'Export-GCFile: nested TGC written as a file'
    $written = @(Get-GCFile $image -Filter '*/a.bin' -WarningAction SilentlyContinue | Export-GCFile -Destination $out -PassThru -WarningAction SilentlyContinue -WarningVariable warnings)
    Assert ($written.Count -eq 0 -and @($warnings | Where-Object { "$_" -like '*already exists*' }).Count -eq 1) 'Export-GCFile: existing file skipped with a warning'

    # ROMs get the extension of their byte order, reported in the verbose output
    $out2 = Join-Path $WorkFolder 'out2'
    $written = @(Get-GCFile (Join-Path $ImageFolder 'roms.gcm') | Export-GCFile -Destination $out2 -PassThru -Verbose 4>&1)
    $names = @($written | Where-Object { $_ -is [System.IO.FileInfo] } | ForEach-Object Name | Sort-Object)
    Assert (($names -join ',') -eq 'native.z64,swapped.v64,unknown.n64,words.n64') "Export-GCFile: ROM extensions by byte order ($($names -join ', '))"
    Assert (@($written | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] -and $_.Message -like 'Saved *' }).Count -eq 3) 'Export-GCFile: 3 renamed ROMs in the verbose output'

    # Export-GCN64Rom | Test-N64Rom
    $roms = Join-Path $WorkFolder 'roms'
    $results = @(Export-GCN64Rom $image -Destination $roms -WarningAction SilentlyContinue | Test-N64Rom -NoUpdate -WarningAction SilentlyContinue)
    Assert ($results.Count -eq 3 -and @($results | Where-Object { $_ -is [GCIE.RomCheckResult] -and -not $_.ListAvailable }).Count -eq 3) 'Export-GCN64Rom | Test-N64Rom: 3 results'
    $header = Get-N64RomHeader (Join-Path $roms 'TLoZ-OoT-GC-EU.z64')
    Assert ($header.GameCode.ToString() -eq 'NZLP') 'Get-N64RomHeader'

    # Errors are non-terminating: the next file is still processed
    $err = $null
    $ok = @(Get-GCImage (Join-Path $ImageFolder 'missing.iso'), $image -ErrorAction SilentlyContinue -ErrorVariable err -WarningAction SilentlyContinue)
    Assert ($ok.Count -eq 1 -and $err.Count -ge 1) 'Missing file: error, the other file is still read'

    Assert ($null -ne (Get-FormatData -TypeName GC.FileEntry)) 'Format data loaded'

    # Help: every cmdlet has a written synopsis (without a help file, Get-Help only shows the syntax there) and examples
    foreach ($command in $module.ExportedCmdlets.Keys) {
        $help = Get-Help $command
        $exampleCount = @($help.Examples.Example).Count
        Assert ($help.Synopsis -notmatch '^\s*\S+\s+\[' -and $help.Synopsis.Length -gt 10 -and $exampleCount -ge 1) "Get-Help $($command): synopsis and $exampleCount example(s)"
    }

    # --- Examples ---
    $r = @(& (Join-Path $examples 'Export-Roms.ps1') $image -Destination (Join-Path $WorkFolder 'ex-roms') -NoUpdate -WarningAction SilentlyContinue)
    Assert ($r.Count -eq 3) 'Example Export-Roms.ps1'
    $r = @(& (Join-Path $examples 'Find-Files.ps1') $image -Filter '*.n64' -MinSize 1000 -WarningAction SilentlyContinue)
    Assert ($r.Count -eq 3 -and $r[0].Image -eq 'test.gcm') 'Example Find-Files.ps1'
    $csv = Join-Path $WorkFolder 'files.csv'
    & (Join-Path $examples 'Export-FileList.ps1') $image $csv -WarningAction SilentlyContinue
    Assert (@(Import-Csv -LiteralPath $csv).Count -eq 11) 'Example Export-FileList.ps1'
    $r = @(& (Join-Path $examples 'Test-RomFolder.ps1') $roms -NoUpdate -WarningAction SilentlyContinue)
    Assert ($r.Count -eq 3 -and @($r | Where-Object Supported).Count -eq 0) 'Example Test-RomFolder.ps1'
}
catch {
    Write-Host "FAIL  [$($PSVersionTable.PSVersion.Major)] Unexpected error: $($_.Exception.Message)"
    $script:failed++
}

if ($script:failed) {
    exit 1
}
exit 0
