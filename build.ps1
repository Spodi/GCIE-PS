<#
.SYNOPSIS
Builds the C# version of GCIE for all platforms and packs the release archives.

.DESCRIPTION
Needs PowerShell 7 and the .NET 10 SDK. The PowerShell archive also needs Microsoft.PowerShell.PlatyPS 1.0 or newer for the
help of the module (Install-PSResource Microsoft.PowerShell.PlatyPS). Works the same locally and in GitHub Actions (see .github/workflows/build.yml).
All platforms can be built on any system: .NET Framework 4.8 is built with the reference assemblies from NuGet.
The archives for Linux and macOS should be built on Linux or macOS, though: on Windows the files can't be marked as executable.

Variants (each one is an archive in -OutputPath):
- Windows:       GCIE-<version>-win.zip                    .NET Framework 4.8, which comes with Windows 10 and 11.
- SelfContained: GCIE-<version>-<runtime>.tar.xz           Linux and macOS with .NET 10 inside (one archive per -RuntimeIdentifier).
- Portable:      GCIE-<version>-portable-net10.tar.xz      Needs an installed .NET 10 runtime (or newer), runs on every platform.
- PowerShell:    GCIE-<version>-PowerShell.zip             PowerShell module GCIE (Windows PowerShell 5.1 and PowerShell 7) with examples.

Every archive contains LICENSE and README.md. SHA256SUMS.txt lists the hashes of all archives.

.EXAMPLE
./build.ps1
Builds everything.

.EXAMPLE
./build.ps1 -Variant SelfContained -RuntimeIdentifier linux-x64
Only builds the self-contained version for 64-bit Linux.

.EXAMPLE
./build.ps1 -Version 26.12.15.1
Builds everything with another version than the one in src/Directory.Build.props (the release workflow passes the
version of the tag this way).
#>
#Requires -Version 7.0
[CmdletBinding()]
param (
    [ValidateSet('Windows', 'SelfContained', 'Portable', 'PowerShell')]
    [string[]] $Variant = @('Windows', 'SelfContained', 'Portable', 'PowerShell'),
    # Runtime identifiers of the self-contained variant
    [ValidateSet('linux-x64', 'linux-arm64', 'osx-x64', 'osx-arm64')]
    [string[]] $RuntimeIdentifier = @('linux-x64', 'linux-arm64', 'osx-x64', 'osx-arm64'),
    [string] $Configuration = 'Release',
    # Folder for the archives. It is emptied first.
    [string] $OutputPath = (Join-Path $PSScriptRoot 'dist'),
    # Version of the programs, the module and the archive names. Default: the version in src/Directory.Build.props.
    # Three or four numbers (YY.MM.DD or YY.MM.DD.N), as .NET and PowerShell need a valid System.Version.
    [string] $Version
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

$program = Join-Path $PSScriptRoot 'src/GCIE.Cli/GCIE.Cli.csproj'
$library = Join-Path $PSScriptRoot 'src/GCIE.Core/GCIE.Core.csproj'
# Files of every archive besides the programs
$docs = @(
    Join-Path $PSScriptRoot 'LICENSE'
    Join-Path $PSScriptRoot 'README.md'
)

# Runs dotnet and stops if it fails (native programs don't stop the script by themselves).
# The arguments are passed as one array: loose arguments like "-o" would be taken as parameters of this function.
function Invoke-DotNet {
    param([string[]] $Arguments)
    Write-Host "dotnet $($Arguments -join ' ')" -ForegroundColor DarkGray
    & dotnet @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "dotnet failed with exit code $LASTEXITCODE."
    }
}

# Publishes the program (or builds the library) into a folder and adds the documents.
function Publish-Project {
    param([string] $Project, [string] $Folder, [string[]] $Arguments, [string] $Command = 'publish')
    Invoke-DotNet (@($Command, $Project, '-c', $Configuration, '-o', $Folder, "-p:Version=$version", '-p:ContinuousIntegrationBuild=true', '--nologo') + $Arguments)
    # Debug symbols, the XML documentation and dependency lists of the library are not needed
    Get-ChildItem -LiteralPath $Folder -File | Where-Object { $_.Extension -in '.pdb', '.xml' -or $_.Name -eq 'GCIE.Core.deps.json' } | Remove-Item
    Copy-Item -LiteralPath $docs -Destination $Folder
}

# Packs a folder into "<Name>.zip" or "<Name>.tar.xz" in the output folder. The archive contains a folder named like the archive.
function Compress-Folder {
    param([string] $Folder, [string] $Name, [ValidateSet('zip', 'tar.xz')] [string] $Format)
    $parent = Split-Path $Folder -Parent
    $root = Join-Path $parent $Name
    Rename-Item -LiteralPath $Folder -NewName $Name
    $archive = Join-Path $OutputPath "$Name.$Format"
    if ($Format -eq 'zip') {
        Compress-Archive -LiteralPath $root -DestinationPath $archive
    }
    else {
        # tar keeps the executable flag of the programs (zip doesn't on Linux and macOS). xz makes the archives 15-20 %
        # smaller than gzip. Its default level (6) is enough: -9e saves less than 0.1 % here.
        & tar -cJf $archive -C $parent $Name
        if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE." }
    }
    Write-Host "Created $archive" -ForegroundColor Green
}

# Marks files as executable. Not possible on Windows (and not needed there).
function Set-Executable {
    param([string[]] $Path)
    if ($IsWindows) {
        Write-Warning "Can't mark $($Path -join ', ') as executable on Windows. Build the archives for Linux and macOS on Linux or macOS."
        return
    }
    & chmod +x @Path
    if ($LASTEXITCODE -ne 0) { throw "chmod failed with exit code $LASTEXITCODE." }
}

if ($Version) {
    $version = $Version
}
else {
    # Version from src/Directory.Build.props
    $version = (& dotnet msbuild $library -getProperty:Version -nologo).Trim()
    if ($LASTEXITCODE -ne 0 -or !$version) { throw 'Could not read the version from src/Directory.Build.props.' }
}
# Each part must fit into an assembly version (at most 65534)
if ($version -notmatch '^\d{1,5}(\.\d{1,5}){2,3}$' -or ($version.Split('.') | Where-Object { [int]$_ -gt 65534 })) {
    throw "Invalid version '$version': expected three or four numbers, for example 26.12.15 or 26.12.15.1."
}
Write-Host "GCIE $version" -ForegroundColor Cyan

if (Test-Path -LiteralPath $OutputPath) {
    Remove-Item -LiteralPath $OutputPath -Recurse -Force
}
$stage = Join-Path $OutputPath 'stage'
[void](New-Item -ItemType Directory -Path $stage)

if ('Windows' -in $Variant) {
    $folder = Join-Path $stage 'win'
    Publish-Project $program $folder @('-f', 'net48')
    Compress-Folder $folder "GCIE-$version-win" 'zip'
}

if ('SelfContained' -in $Variant) {
    foreach ($rid in $RuntimeIdentifier) {
        $folder = Join-Path $stage $rid
        Publish-Project $program $folder @('-f', 'net10.0', '-r', $rid)
        Set-Executable (Join-Path $folder 'GCIE')
        Compress-Folder $folder "GCIE-$version-$rid" 'tar.xz'
    }
}

if ('Portable' -in $Variant) {
    $folder = Join-Path $stage 'portable'
    # No apphost: it would only work on the platform it was built on. A shell script starts the program instead.
    Publish-Project $program $folder @('-f', 'net10.0', '-p:UseAppHost=false')
    $script = @(
        '#!/bin/sh'
        '# Starts GCIE with the installed .NET runtime (10 or newer). On Windows use: dotnet GCIE.dll'
        'if ! command -v dotnet >/dev/null 2>&1; then'
        '    echo "GCIE needs the .NET runtime 10 or newer: https://dotnet.microsoft.com/download" >&2'
        '    exit 1'
        'fi'
        '# Follow a symbolic link to the real location (e.g. if it is linked into /usr/local/bin)'
        'self=$(readlink -f "$0" 2>/dev/null || echo "$0")'
        'exec dotnet "$(dirname "$self")/GCIE.dll" "$@"'
    ) -join "`n"
    $path = Join-Path $folder 'GCIE'
    # LF line endings and no BOM, otherwise sh can't run it
    [System.IO.File]::WriteAllText($path, $script + "`n", [System.Text.UTF8Encoding]::new($false))
    Set-Executable $path
    Compress-Folder $folder "GCIE-$version-portable-net10" 'tar.xz'
}

if ('PowerShell' -in $Variant) {
    # The archive contains the module folder GCIE (can be copied into a module path or loaded with Import-Module ./GCIE),
    # the examples and the documents.
    $folder = Join-Path $stage 'powershell'
    $module = Join-Path $folder 'GCIE'
    # netstandard2.0: the same DLL for Windows PowerShell 5.1 (.NET Framework) and PowerShell 7 (.NET) on every platform
    Invoke-DotNet @('build', $library, '-c', $Configuration, '-o', $module, "-p:Version=$version", '-p:ContinuousIntegrationBuild=true', '--nologo')
    # GCIE.Core.xml: documentation comments for IntelliSense, for programs that reference the library (docs/Library.md)
    Get-ChildItem -LiteralPath $module -File | Where-Object Name -NotIn 'GCIE.Core.dll', 'GCIE.Core.xml' | Remove-Item
    $source = Join-Path $PSScriptRoot 'src/GCIE.Core/PowerShell'
    Copy-Item -LiteralPath (Join-Path $source 'GCIE.Format.ps1xml') -Destination $module
    # Help for Get-Help: converted from the Markdown files in docs/GCIE with platyPS. Get-Help looks for it in a folder
    # named after the UI culture and falls back to en-US.
    if (-not (Get-Module -ListAvailable Microsoft.PowerShell.PlatyPS | Where-Object Version -GE ([version]'1.0'))) {
        throw 'The PowerShell archive needs Microsoft.PowerShell.PlatyPS 1.0 or newer to build the help. Install it with: Install-PSResource Microsoft.PowerShell.PlatyPS'
    }
    Import-Module Microsoft.PowerShell.PlatyPS -MinimumVersion 1.0
    $helpSource = Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'docs/GCIE') -Filter '*.md' | Where-Object Name -NE 'GCIE.md'
    $helpTemp = Join-Path $stage 'help'
    [void](Export-MamlCommandHelp -CommandHelp ($helpSource | Import-MarkdownCommandHelp) -OutputFolder $helpTemp -Force)
    $helpFolder = Join-Path $module 'en-US'
    [void](New-Item -ItemType Directory -Path $helpFolder)
    Copy-Item -LiteralPath (Join-Path $helpTemp 'GCIE/GCIE.Core.dll-Help.xml') -Destination $helpFolder
    # The manifest gets the version of the build
    $manifest = [System.IO.File]::ReadAllText((Join-Path $source 'GCIE.psd1'))
    $manifest = $manifest -replace "ModuleVersion(\s*)= '0\.0\.0'", "ModuleVersion`$1= '$version'"
    [System.IO.File]::WriteAllText((Join-Path $module 'GCIE.psd1'), $manifest, [System.Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'examples') -Destination $folder -Recurse
    Copy-Item -LiteralPath $docs -Destination $folder
    Compress-Folder $folder "GCIE-$version-PowerShell" 'zip'
}

Remove-Item -LiteralPath $stage -Recurse -Force

# Hashes of all archives, in the format of sha256sum (can be checked with "sha256sum -c SHA256SUMS.txt")
$sums = Get-ChildItem -LiteralPath $OutputPath -File | Where-Object Name -Match '\.(zip|tar\.gz)$' | Sort-Object Name | ForEach-Object {
    (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() + '  ' + $_.Name
}
[System.IO.File]::WriteAllText((Join-Path $OutputPath 'SHA256SUMS.txt'), ($sums -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
Write-Host "Created $(Join-Path $OutputPath 'SHA256SUMS.txt')" -ForegroundColor Green
