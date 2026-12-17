<#
.SYNOPSIS
Smoke test of a release archive of build.ps1 on the current system.

.DESCRIPTION
Unpacks the archive and builds a small test image with mkimg.py (needs Python 3).
- Program archives: runs GCIE in all modes (images, N64 ROMs, several files, stdin, lists, -Extract, -LiteralExtract).
- PowerShell archive: tests the module GCIE and the examples (Test-Module.ps1) in PowerShell 7, on Windows also in Windows PowerShell 5.1.
Needs PowerShell 7. Used by .github/workflows/build.yml, but works locally, too.
Exit code: 0 if all checks passed, 1 otherwise.

.EXAMPLE
./tests/Test-Build.ps1 ./dist/GCIE-26.12.14-linux-x64.tar.xz
#>
#Requires -Version 7.0
[CmdletBinding()]
param (
    [Parameter(Mandatory)] [string] $Archive,
    # Also asks GitHub for the lists of supported ROMs. Only reported, never a failure: GitHub's rate limits are shared on CI runners.
    [switch] $Online
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

$script:failed = 0
function Assert {
    param([bool] $Condition, [string] $Message)
    if ($Condition) {
        Write-Host "PASS  $Message" -ForegroundColor Green
    }
    else {
        Write-Host "FAIL  $Message" -ForegroundColor Red
        $script:failed++
    }
}

# Runs a program and returns its exit code, stdout lines and stderr lines.
# -InputLines are sent to stdin; without them an empty line is sent, so that a pause can't block.
function Invoke-Program {
    param([string] $Program, [string[]] $Arguments, [string[]] $InputLines = @(''))
    $errFile = New-TemporaryFile
    try {
        $out = @($InputLines | & $Program @Arguments 2> $errFile.FullName)
        $code = $LASTEXITCODE
        $err = @(Get-Content -LiteralPath $errFile.FullName)
    }
    finally {
        Remove-Item -LiteralPath $errFile.FullName
    }
    Write-Host "      $([System.IO.Path]::GetFileName($Program)) $($Arguments -join ' ') -> exit $code" -ForegroundColor DarkGray
    foreach ($line in $err) { Write-Host "      stderr: $line" -ForegroundColor DarkGray }
    return [PSCustomObject]@{ ExitCode = $code; Out = $out; Err = $err }
}

function ConvertFrom-JsonLines {
    param([string[]] $Lines)
    return @($Lines | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
}

$Archive = (Resolve-Path -LiteralPath $Archive).ProviderPath
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('gcie-test-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $work)
try {
    # --- Unpack ---
    $unpacked = Join-Path $work 'bin'
    [void](New-Item -ItemType Directory -Path $unpacked)
    if ($Archive.EndsWith('.zip')) {
        Expand-Archive -LiteralPath $Archive -DestinationPath $unpacked
    }
    else {
        & tar -xf $Archive -C $unpacked
        if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE." }
    }
    $bin = @(Get-ChildItem -LiteralPath $unpacked -Directory)[0].FullName
    Write-Host "Testing $bin" -ForegroundColor Cyan

    # --- Test image ---
    $images = Join-Path $work 'img'
    $python = if (Get-Command python3 -ErrorAction SilentlyContinue) { 'python3' } else { 'python' }
    & $python -I (Join-Path $PSScriptRoot 'mkimg.py') $images
    if ($LASTEXITCODE -ne 0) { throw "mkimg.py failed with exit code $LASTEXITCODE." }
    $image = Join-Path $images 'test.gcm'
    $standalone = Join-Path $images 'standalone.tgc'

    if (Test-Path -LiteralPath (Join-Path $bin 'GCIE/GCIE.psd1')) {
        # --- PowerShell archive: module and examples, in PowerShell 7 and on Windows also in Windows PowerShell 5.1 ---
        # Windows PowerShell 5.1 reads scripts without a BOM in the ANSI code page, so these must be ASCII. Checked here as
        # well, so it is noticed on every platform and not only in powershell.exe.
        $scripts = @(Get-Item -LiteralPath (Join-Path $PSScriptRoot 'Test-Module.ps1')) + @(Get-ChildItem -LiteralPath (Join-Path $bin 'examples') -Filter '*.ps1')
        $nonAscii = @($scripts | Where-Object { [System.IO.File]::ReadAllBytes($_.FullName) | Where-Object { $_ -gt 127 } | Select-Object -First 1 } | ForEach-Object Name)
        Assert ($nonAscii.Count -eq 0) "Scripts for Windows PowerShell 5.1 are ASCII ($($scripts.Count) checked$(if ($nonAscii) { ', not ASCII: ' + ($nonAscii -join ', ') }))"

        $hosts = @('pwsh')
        if ($IsWindows) {
            $hosts += 'powershell.exe'
        }
        foreach ($shell in $hosts) {
            $moduleWork = Join-Path $work "module-$shell"
            [void](New-Item -ItemType Directory -Path $moduleWork)
            $output = & $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-Module.ps1') -ArchiveRoot $bin -ImageFolder $images -WorkFolder $moduleWork
            $code = $LASTEXITCODE
            foreach ($line in $output) {
                if ($line -like 'PASS*') { Write-Host $line -ForegroundColor Green }
                elseif ($line -like 'FAIL*') { Write-Host $line -ForegroundColor Red }
                else { Write-Host "      $line" -ForegroundColor DarkGray }
            }
            Assert ($code -eq 0) "Module tests in $shell"
        }
    }
    else {
        # --- Program archive ---
        # Own cache folder, so the test neither uses nor changes the real cache of the user
        $env:GCIE_CACHE_DIR = Join-Path $work 'cache'
        $gcie = Join-Path $bin $(if (Test-Path -LiteralPath (Join-Path $bin 'GCIE.exe')) { 'GCIE.exe' } else { 'GCIE' })
        $roms = 'TLoZ-OoT-GC-EU.z64', 'TLoZ-OoT-MQ-GC-EU.z64', 'TLoZ-MM-GC-US.z64'

        # Default extraction
        $out1 = Join-Path $work 'out1'
        $r = Invoke-Program $gcie @($image, '-NoPause', '-NoUpdate', '-Destination', $out1)
        Assert ($r.ExitCode -eq 0) 'Default extraction: exit code 0'
        foreach ($rom in $roms) {
            $file = Join-Path $out1 $rom
            Assert ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -eq 4096) "Default extraction: $rom written"
        }
        Assert (@($r.Err | Where-Object { $_ -like '*broken.tgc*' }).Count -gt 0) 'Default extraction: warning for the broken TGC'
        Assert (@($r.Out | Where-Object { $_ -like 'GC_Header*GZLP - *' }).Count -eq 1) 'Default extraction: disc header shown'
        Assert (@($r.Out | Where-Object { $_ -like '*Saved "/zelda2e.n64" as "TLoZ-MM-GC-US.z64" (big-endian).*' }).Count -eq 1) 'Default extraction: renamed ROM reported'

        $r = Invoke-Program $gcie @($image, '-NoPause', '-NoUpdate', '-Destination', $out1)
        Assert ($r.ExitCode -eq 0) 'Second extraction without -Force: exit code 0'
        Assert (@($r.Err | Where-Object { $_ -like '*already exists*' }).Count -eq 3) 'Second extraction without -Force: three files skipped'

        $r = Invoke-Program $gcie @($image, '-NoPause', '-NoUpdate', '-JsonLines', '-Force', '-Destination', $out1)
        $results = ConvertFrom-JsonLines $r.Out
        Assert ($r.ExitCode -eq 0 -and $results.Count -eq 3) 'Extraction with -JsonLines: three results on stdout'
        $expected = (Get-FileHash -LiteralPath (Join-Path $out1 $roms[0]) -Algorithm SHA1).Hash
        Assert (@($results | Where-Object { $_.Name -eq $roms[0] -and $_.SHA1 -eq $expected -and $_.N64_Header.GameCode -eq 'NZLP' }).Count -eq 1) 'Extraction with -JsonLines: SHA1 and N64 header'

        # Several images at once
        $out5 = Join-Path $work 'out5'
        $r = Invoke-Program $gcie @($image, $standalone, '-NoPause', '-NoUpdate', '-JsonLines', '-Destination', $out5)
        Assert ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $out5 'TLoZ-MM-GC-US.z64'))) 'Two images: both processed, exit code 0'

        # N64 ROMs: verified directly
        $romPaths = $roms | ForEach-Object { Join-Path $out1 $_ }
        $r = Invoke-Program $gcie (@($romPaths) + @('-NoPause', '-NoUpdate', '-JsonLines'))
        Assert ($r.ExitCode -eq 0 -and (ConvertFrom-JsonLines $r.Out).Count -eq 3) 'Three ROMs as arguments: three results'

        $r = Invoke-Program $gcie @('-', '-NoUpdate', '-JsonLines') -InputLines (@($romPaths[0], '', "`"$($romPaths[1])`""))
        Assert ($r.ExitCode -eq 0 -and (ConvertFrom-JsonLines $r.Out).Count -eq 2) 'Two ROMs from stdin (with an empty line and quotes): two results'

        # "-" stands for the paths from stdin at its position: argument, stdin, argument
        $r = Invoke-Program $gcie @($romPaths[2], '-', $romPaths[0], '-NoUpdate', '-JsonLines') -InputLines @($romPaths[1])
        $names = @((ConvertFrom-JsonLines $r.Out).Name)
        $expected = @($romPaths[2], $romPaths[1], $romPaths[0] | ForEach-Object { [System.IO.Path]::GetFileName($_) })
        Assert ($r.ExitCode -eq 0 -and ($names -join ',') -eq ($expected -join ',')) "Arguments and - mixed: in the given order ($($names -join ', '))"

        # Without "-", a redirected stdin is not read
        $r = Invoke-Program $gcie @() -InputLines @($romPaths[0])
        Assert ($r.ExitCode -eq 1 -and ($r.Err -join ' ') -like '*pass - as file*') 'Redirected stdin without -: not read, hint shown'

        $r = Invoke-Program $gcie @('-', '-', '-NoPause') -InputLines @($romPaths[0])
        Assert ($r.ExitCode -eq 1 -and ($r.Err -join ' ') -like '*only be given once*') '- given twice: rejected'

        $junk = Join-Path $work 'junk.bin'
        [System.IO.File]::WriteAllBytes($junk, [byte[]](1..100))
        $r = Invoke-Program $gcie @($romPaths[0], $junk, '-NoPause', '-NoUpdate', '-JsonLines')
        Assert ($r.ExitCode -eq 2 -and (ConvertFrom-JsonLines $r.Out).Count -eq 1) 'ROM and unknown file: one result, exit code 2'

        $r = Invoke-Program $gcie @($junk, '-NoPause')
        Assert ($r.ExitCode -eq 1) 'Only an unknown file: exit code 1'

        $r = Invoke-Program $gcie @((Join-Path $work 'missing.iso'), '-NoPause')
        Assert ($r.ExitCode -eq 1) 'Missing file: exit code 1'

        # Matching against the lists: a prepared Hashes.json in the cache folder (GCIE_CACHE_DIR), used with -NoUpdate
        $romSha1 = (Get-FileHash -LiteralPath $romPaths[0] -Algorithm SHA1).Hash
        $hashes = [ordered]@{
            Hashes     = @(
                [ordered]@{ name = 'Test ROM'; sha1 = $romSha1.ToLowerInvariant(); Version = '1.0'; Port = 'TestPort' }
                [ordered]@{ name = 'Other name'; sha1 = $romSha1; Version = '2.0'; Port = 'OtherPort' }
            )
            lastUpdate = (Get-Date).ToString('o')
        }
        [void](New-Item -ItemType Directory -Path $env:GCIE_CACHE_DIR -Force)
        [System.IO.File]::WriteAllText((Join-Path $env:GCIE_CACHE_DIR 'Hashes.json'), ($hashes | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
        $r = Invoke-Program $gcie @($romPaths[0], $romPaths[2], '-NoPause', '-NoUpdate', '-JsonLines')
        $checked = ConvertFrom-JsonLines $r.Out
        $first = @($checked | Where-Object Name -eq $roms[0])[0]
        $other = @($checked | Where-Object Name -eq $roms[2])[0]
        Assert ($r.ExitCode -eq 0 -and @($first.Matches).Count -eq 2 -and $first.Matches[0].Port -eq 'TestPort' -and $first.Matches[0].Name -eq 'Test ROM') 'Matches: ROM found in two lists'
        Assert (@($other.Matches).Count -eq 0 -and $other.ListAvailable) 'Matches: ROM in no list'
        $r = Invoke-Program $gcie @($romPaths[0], '-NoPause', '-NoUpdate')
        Assert (@($r.Out | Where-Object { $_ -match '^Match +: TestPort 1\.0, Test ROM$' }).Count -eq 1 -and @($r.Out | Where-Object { $_ -match '^Match +: ' }).Count -eq 2) 'Text output: one Match line per list'
        Remove-Item -LiteralPath (Join-Path $env:GCIE_CACHE_DIR 'Hashes.json')
        $r = Invoke-Program $gcie @($romPaths[0], '-NoPause', '-NoUpdate')
        Assert (@($r.Out | Where-Object { $_ -match '^Match +: \(no list available\)$' }).Count -eq 1) 'Text output without any list: (no list available)'

        # Lists
        $out2 = Join-Path $work 'out2'
        $r = Invoke-Program $gcie @($image, '-ListFiles', 'Json', '-Destination', $out2)
        $list = @(Get-Content -LiteralPath (Join-Path $out2 'FileList.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
        Assert ($r.ExitCode -eq 0 -and $list.Count -eq 11) '-ListFiles Json: 11 files, TGC files and their contents'

        $r = Invoke-Program $gcie @($image, '-ListFiles', 'Json', '-TGCAsFile', '-Destination', $out2)
        Assert ($r.ExitCode -eq 1) '-ListFiles with -TGCAsFile: rejected'

        $r = Invoke-Program $gcie @($image, '-ListFiles', 'Text', '-Destination', $out2)
        Assert ($r.ExitCode -eq 0 -and (Get-Content -LiteralPath (Join-Path $out2 'FileList.txt') -Encoding UTF8)[0] -match '^FileOffset +Size +Path +Name$') '-ListFiles Text: table header'

        $r = Invoke-Program $gcie @($image, '-ListFiles', 'JsonLines')
        $entries = ConvertFrom-JsonLines $r.Out
        Assert ($r.ExitCode -eq 0 -and $entries.Count -eq 11) '-ListFiles JsonLines: 11 files on stdout, TGC files read as folders'
        Assert (@($entries | Where-Object FullName -eq '/ファイル/日本語.txt').Count -eq 1) '-ListFiles JsonLines: Shift-JIS name decoded'
        Assert (@($entries | Where-Object FullName -eq '/tgc/Nested.TGC/deep.tgc/urazlp_f.n64').Count -eq 1) '-ListFiles JsonLines: nested TGC read'

        $r = Invoke-Program $gcie @($image, $standalone, '-ListFiles', 'Text', '-Destination', $out2)
        Assert ($r.ExitCode -eq 1) '-ListFiles with two files: rejected'

        # -Extract
        $out3 = Join-Path $work 'out3'
        $r = Invoke-Program $gcie @($image, '-Extract', 'a\.bin$', '-NoPause', '-NoUpdate', '-Destination', $out3)
        Assert ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $out3 'tgc/zelda.tgc/sub/a.bin'))) '-Extract: file inside a TGC extracted, folder structure rebuilt'

        # 'zelda\.tgc' matches the TGC and everything inside of it: only the TGC file is extracted
        $out6 = Join-Path $work 'out6'
        $r = Invoke-Program $gcie @($image, '-Extract', 'zelda\.tgc', '-TGCAsFile', '-NoPause', '-NoUpdate', '-Destination', $out6)
        Assert ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $out6 'tgc/zelda.tgc') -PathType Leaf)) '-Extract -TGCAsFile: TGC file extracted as a file, its contents skipped'

        # The regex matches a TGC and a file inside of it: the TGC is extracted as a file, the file inside is reported as skipped
        $out7 = Join-Path $work 'out7'
        $r = Invoke-Program $gcie @($image, '-Extract', 'zelda\.tgc$|zlp_f', '-TGCAsFile', '-NoPause', '-NoUpdate', '-Destination', $out7)
        Assert ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $out7 'tgc/zelda.tgc') -PathType Leaf) -and
            @($r.Out | Where-Object { $_ -like '*"/tgc/zelda.tgc" is extracted as a file (-TGCAsFile), so 1 matching file inside of it is not extracted*' }).Count -eq 1) '-Extract -TGCAsFile: skipped file inside the TGC reported'

        $r = Invoke-Program $gcie @($image, '-Extract', 'deep\.tgc$', '-TGCAsFile', '-NoPause', '-NoUpdate', '-Destination', $out6)
        Assert ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $out6 'tgc/Nested.TGC/deep.tgc') -PathType Leaf)) '-Extract -TGCAsFile: nested TGC file extracted as a file'

        $r = Invoke-Program $gcie @($image, '-Extract', 'nothing-matches-this', '-NoPause', '-NoUpdate', '-Destination', $out3)
        Assert ($r.ExitCode -eq 1) '-Extract without a match: exit code 1'

        # -LiteralExtract: exact paths, with or without the leading /, also with \ as separator
        $out8 = Join-Path $work 'out8'
        $r = Invoke-Program $gcie @($image, '-LiteralExtract', '/tgc/zelda.tgc/sub/a.bin', 'tgc\Nested.TGC\x.txt', '-NoPause', '-NoUpdate', '-Destination', $out8)
        Assert ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $out8 'tgc/zelda.tgc/sub/a.bin')) -and
            (Test-Path -LiteralPath (Join-Path $out8 'tgc/Nested.TGC/x.txt')) -and @(Get-ChildItem -LiteralPath $out8 -Recurse -File).Count -eq 2) '-LiteralExtract: two paths, both extracted'

        # A file name alone is not found (not in the root), the full path is suggested. Exit code 1 if nothing was found.
        $r = Invoke-Program $gcie @($image, '-LiteralExtract', 'zlp_f.n64', '-NoPause', '-NoUpdate', '-Destination', (Join-Path $work 'out9'))
        Assert ($r.ExitCode -eq 1 -and ($r.Err -join ' ') -like '*Not found in the image: "/zlp_f.n64". Did you mean "/tgc/zelda.tgc/zlp_f.n64"?*') '-LiteralExtract: missing path, full path suggested, exit code 1'

        # A leading ./ (or .\) is removed
        $out13 = Join-Path $work 'out13'
        $r = Invoke-Program $gcie @($image, '-LiteralExtract', './opening.bnr', '.\tgc\zelda.tgc\sub\a.bin', '-NoPause', '-NoUpdate', '-Destination', $out13)
        Assert ($r.ExitCode -eq 0 -and @(Get-ChildItem -LiteralPath $out13 -Recurse -File).Count -eq 2) '-LiteralExtract: leading ./ and .\ removed'

        $r = Invoke-Program $gcie @($image, '-LiteralExtract', '/opening.bnr', '/missing.bin', '-NoPause', '-NoUpdate', '-Destination', (Join-Path $work 'out10'))
        Assert ($r.ExitCode -eq 2 -and (Test-Path -LiteralPath (Join-Path $work 'out10/opening.bnr'))) '-LiteralExtract: one found, one missing: exit code 2'

        # From stdin: filtered JSON Lines of -ListFiles
        $lines = @((Invoke-Program $gcie @($image, '-ListFiles', 'JsonLines')).Out | Where-Object { $_ -match 'a\.bin|x\.txt' })
        $out11 = Join-Path $work 'out11'
        $r = Invoke-Program $gcie @($image, '-LiteralExtract', '-', '-NoUpdate', '-Destination', $out11) -InputLines $lines
        Assert ($r.ExitCode -eq 0 -and @(Get-ChildItem -LiteralPath $out11 -Recurse -File).Count -eq 2) '-LiteralExtract -: JSON Lines of -ListFiles from stdin'

        # From stdin: FileList.json (a JSON array with all entries). Listed TGCs are extracted as files, so the listed files
        # inside of them are not: 6 files (opening.bnr, zelda.tgc, Nested.TGC, broken.tgc, the Japanese file, the MM ROM).
        $outList = Join-Path $work 'outList'
        [void](Invoke-Program $gcie @($image, '-ListFiles', 'Json', '-Destination', $outList))
        $json = @(Get-Content -LiteralPath (Join-Path $outList 'FileList.json') -Encoding UTF8)
        $out12 = Join-Path $work 'out12'
        $r = Invoke-Program $gcie @($image, '-LiteralExtract', '-', '-NoUpdate', '-Destination', $out12) -InputLines $json
        $count = @(Get-ChildItem -LiteralPath $out12 -Recurse -File).Count
        Assert ($r.ExitCode -eq 0 -and $count -eq 6 -and (Test-Path -LiteralPath (Join-Path $out12 'tgc/zelda.tgc') -PathType Leaf) -and
            @($r.Out | Where-Object { $_ -like '*"/tgc/zelda.tgc" is in the list, so it is extracted as a file, and 2 listed files inside of it are not extracted*' }).Count -eq 1) "-LiteralExtract -: FileList.json from stdin, listed TGCs as files ($count files)"

        $r = Invoke-Program $gcie @($image, '-LiteralExtract', '/opening.bnr', '-Extract', '.', '-NoPause')
        Assert ($r.ExitCode -eq 1 -and ($r.Err -join ' ') -like '*can''t be used together*') '-LiteralExtract with -Extract: rejected'

        $r = Invoke-Program $gcie @('-', '-LiteralExtract', '-', '-NoPause') -InputLines @($image)
        Assert ($r.ExitCode -eq 1 -and ($r.Err -join ' ') -like '*only be given once*') '- for the file and for -LiteralExtract: rejected'

        # ROMs get the extension of their byte order, unknown ones keep their name
        $out7 = Join-Path $work 'out7'
        $r = Invoke-Program $gcie @((Join-Path $images 'roms.gcm'), '-Extract', '.', '-NoPause', '-NoUpdate', '-Destination', $out7)
        $names = @(Get-ChildItem -LiteralPath $out7 -File | ForEach-Object Name | Sort-Object)
        Assert (($names -join ',') -eq 'native.z64,swapped.v64,unknown.n64,words.n64') "-Extract: ROM extensions by byte order ($($names -join ', '))"
        Assert (@($r.Out | Where-Object { $_ -like '*Saved "/*" as "*"*' }).Count -eq 3) '-Extract: 3 renamed ROMs reported'

        $r = Invoke-Program $gcie @($standalone, '-NoPause', '-NoUpdate', '-Destination', (Join-Path $work 'out4'))
        Assert ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $work 'out4/TLoZ-OoT-GC-EU.z64'))) 'Standalone TGC: ROM extracted'

        if ($Online) {
            # Only reported: a failure here is no error of the build (rate limits, GitHub down, ...)
            $r = Invoke-Program $gcie @('-UpdateHashes')
            $hashFile = Join-Path $env:GCIE_CACHE_DIR 'Hashes.json'
            $count = if (Test-Path -LiteralPath $hashFile) { @((Get-Content -LiteralPath $hashFile -Raw -Encoding UTF8 | ConvertFrom-Json).Hashes).Count } else { 0 }
            Write-Host "INFO  GCIE -UpdateHashes: exit code $($r.ExitCode), $count hashes in Hashes.json" -ForegroundColor Yellow
        }
    }
}
finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

if ($script:failed) {
    Write-Host "$($script:failed) check(s) failed." -ForegroundColor Red
    exit 1
}
Write-Host 'All checks passed.' -ForegroundColor Green
exit 0
