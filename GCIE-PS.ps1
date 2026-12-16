<#
.DESCRIPTION
Extracts or lists files from an uncompressed GameCube image (gcm/iso) or a standalone .tgc file. As this was originally written for Harbour Masters ports, it tries to extract a supported OoT, MQ or MM ROM by default. But it can also be used to extract any raw file from the image by name or just list its file system.

The format is detected by the content of the file. The file extension doesn't matter. Compressed images (GCZ, CISO, WIA, RVZ) are not supported. Convert them to ISO with Dolphin first.

Extracted files and file lists are written to the current folder, or to the folder given with -Destination. Existing files are never overwritten unless -Force is used (a warning is shown and the file is skipped).

The automatic extraction also checks the extracted ROMs against the lists of supported ROMs of the Harbour Masters ports (Ship of Harkinian and 2 Ship 2 Harkinian). The lists are downloaded from GitHub and kept for an hour. If GitHub can't be reached, the last downloaded lists are used.

Works with Windows PowerShell 5.1 and PowerShell 7. On macOS and Linux install PowerShell 7. It already includes .NET.

> [!TIP]
> On Windows you can also drag and drop your image onto the included batch file instead of starting the script the usual way. This starts the automatic extraction.

There is also a C# port of an older version of this script by xoascf (aka Amaro). It is outdated and doesn't include the newer features and fixes: https://github.com/xoascf/GCIE

Exit codes:
- 0: no errors. Files that are skipped because they already exist are not an error.
- 1: fatal error, nothing could be written (no file and no file list). This includes "nothing found to extract".
- 2: an error occurred, but the script went on and wrote at least one file (e.g. one file could not be extracted or a ROM could not be checked).

.NOTES
GameCube Image Extractor - PowerShell Script v25.04.04

    MIT License

    Copyright (C) 2024 Spodi

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
#>

using module '.\GC.psm1'
using module '.\N64.psm1'

[CmdletBinding(PositionalBinding = $false, DefaultParameterSetName = 'Default')]
param (
    # GameCube image (uncompressed gcm/iso) or standalone .tgc file to extract or list files from.
    [Parameter(ParameterSetName = 'Extract', Position = 0, Mandatory)]
    [Parameter(ParameterSetName = 'List', Position = 0, Mandatory)]
    [Parameter(ParameterSetName = 'Default', Position = 0, Mandatory)]
    [string] $FileIn,
    # Extracts all files where their full name (path + name) matches this regular expression. The folder structure of the image is rebuilt in the output folder (see -Destination).
    [Parameter(ParameterSetName = 'Extract', Position = 1, Mandatory)] [string] $Extract,
    # Lists all files in the image. "Object" sends the file information as objects to the pipeline. "Text" and "Json" save the file information as "FileList.txt" or "FileList.json" in the output folder (see -Destination).
    [Parameter(ParameterSetName = 'List', Position = 1, Mandatory)] [ValidateSet('Object', 'Text', 'Json')] [string] $ListFiles,
    # Does not pause at the end to keep the console open (useful for automation).
    [Parameter(ParameterSetName = 'Default')] [Parameter(ParameterSetName = 'Extract')] [switch] $NoPause,
    # Doesn't update the lists of supported ROMs from GitHub, only uses the last downloaded ones (HMHashes.json), no matter how old they are.
    [Parameter(ParameterSetName = 'Default')] [Parameter(ParameterSetName = 'Extract')] [switch] $NoUpdate,
    # Off (default): a .tgc is treated like any other file, its file system is not read. On: a .tgc is treated like a folder and its file system is read recursively. On extraction a folder with the contents is created instead of the .tgc file. (The automatic ROM extraction always reads .tgc files, because the ROMs are stored in them.)
    [Parameter(ParameterSetName = 'Extract')] [Parameter(ParameterSetName = 'List')] [switch] $TGCAsFolder,
    # Overwrites existing files instead of skipping them.
    [switch] $Force,
    # Folder for the extracted files and file lists. Default: the current folder. It is created if it doesn't exist.
    [string] $Destination
)

begin {
    # Exit code (see the help above): $fatalError gives 1, otherwise $partialError gives 2, otherwise 0.
    $fatalError = $false
    $partialError = $false
    # Files that are in the way of a folder (see Export-Entry). Each one is only reported once.
    $blockingFiles = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    # Errors from class methods come wrapped in other exceptions. This returns the message of the innermost one.
    function Get-InnerMessage {
        param($ErrorRecord)
        $e = $ErrorRecord.Exception
        while ($e.InnerException) { $e = $e.InnerException }
        return $e.Message
    }

    # validateHMHash.ps1 ($HashScript) runs in its own runspace while the files are extracted. It updates the lists of
    # supported ROMs first (in its begin block) and then checks every extracted ROM as soon as it is passed on, like in a
    # pipeline. Its results are passed on while the extraction goes on.
    # Own runspace: validateHMHash.ps1 loads N64.psm1 itself. In Windows PowerShell 5.1 loading it again in this session (where
    # GC.psm1 and N64.psm1 are already loaded) made every call to the N64 classes fail with a NullReferenceException.
    # A new runspace starts in the working directory of the process, not in the current PowerShell location: only pass absolute paths.
    function Start-HashCheck {
        $instance = [powershell]::Create()
        [void]$instance.AddCommand($HashScript).AddParameter('NoPause')
        if ($VerbosePreference -ne 'SilentlyContinue') { [void]$instance.AddParameter('Verbose') }
        if ($NoUpdate) { [void]$instance.AddParameter('NoUpdate') }
        # The input stays open: the paths of the extracted ROMs are added one by one (see Add-ExtractedFile)
        $inputData = [System.Management.Automation.PSDataCollection[psobject]]::new()
        $output = [System.Management.Automation.PSDataCollection[psobject]]::new()
        return [PSCustomObject]@{
            Instance = $instance
            Input    = $inputData
            Output   = $output
            Handle   = $instance.BeginInvoke($inputData, $output)
            Next     = @{ Output = 0; Verbose = 0; Warning = 0; Error = 0 }    # how much of each stream was passed on already
            Queued   = 0    # number of ROMs passed on to the check
        }
    }

    # Passes on the results, warnings and errors of the check that arrived so far. -Wait: waits until the check is done.
    function Receive-HashCheck {
        param($Check, [switch]$Wait)
        $streams = $Check.Instance.Streams
        $next = $Check.Next
        do {
            # Checked before passing on: whatever arrives after this is picked up by the next round
            $done = $Check.Handle.IsCompleted
            while ($next.Output -lt $Check.Output.Count) {
                $result = $Check.Output[$next.Output]
                # The header was created in the check runspace. Methods of PowerShell classes run in the runspace that created
                # the object, so formatting it here (ToString()) can deadlock while the check waits for the next ROM.
                # The header is read again in this runspace instead (only 64 bytes).
                if ($result.N64_Header) {
                    try { $result.N64_Header = [N64.RomHeader]::Read([System.IO.Path]::Combine($result.Path, $result.Name)) }
                    catch {
                        Write-Error "Error while reading the N64 ROM `"$($result.Name)`": $(Get-InnerMessage $_)"
                        $result.N64_Header = $null
                        $script:partialError = $true
                    }
                }
                $result
                $next.Output++
            }
            while ($next.Verbose -lt $streams.Verbose.Count) { Write-Verbose $streams.Verbose[$next.Verbose].Message; $next.Verbose++ }
            while ($next.Warning -lt $streams.Warning.Count) { Write-Warning $streams.Warning[$next.Warning].Message; $next.Warning++ }
            while ($next.Error -lt $streams.Error.Count) {
                Write-Error -ErrorRecord $streams.Error[$next.Error]
                $next.Error++
                $script:partialError = $true
            }
            if ($Wait -and !$done) { [void]$Check.Handle.AsyncWaitHandle.WaitOne(50) }
        } while ($Wait -and !$done)
    }

    # Remembers an extracted file. ROMs (.z64, as .n64 is renamed on extraction) are passed on to the check right away.
    function Add-ExtractedFile {
        param([System.IO.FileInfo]$File)
        if (!$File) { return }
        $extractedFiles.Add($File)
        if ($HashCheck) {
            if ($File.Extension -eq '.z64') {
                $HashCheck.Input.Add($File.FullName)
                $HashCheck.Queued++
            }
            Receive-HashCheck $HashCheck
        }
    }

    # Builds the path of an entry relative to the output folder: the folder structure of the image, with the extension .n64 changed to .z64.
    # Files inside a .tgc go into a folder named like the .tgc (including its extension).
    function Get-OutputRelativePath {
        param($Entry)
        $leaf = $Entry.Name
        if ([System.IO.Path]::GetExtension($leaf) -eq '.n64') {
            $leaf = [System.IO.Path]::ChangeExtension($leaf, '.z64')
        }
        $dir = $Entry.RelativePath.Trim('/')
        $ParentFile = $Entry.GetParentFile()
        if ($ParentFile) {
            $tgcDir = Get-OutputRelativePath $ParentFile
            $dir = if ($dir) { $tgcDir + '/' + $dir } else { $tgcDir }
        }
        if ($dir) { return $dir + '/' + $leaf }
        return $leaf
    }

    # Returns the first part of $Directory below $Root that exists as a file instead of a folder, or $null.
    # Example: a .tgc was extracted as a file before and is now extracted as a folder (-TGCAsFolder).
    function Get-BlockingFile {
        param([string]$Root, [string]$Directory)
        # Fast path: the folder already exists (true for almost every file after the first one in a folder)
        if ([System.IO.Directory]::Exists($Directory)) { return $null }
        $path = $Root
        foreach ($part in $Directory.Substring($Root.Length).Split([char[]]('\', '/'), [System.StringSplitOptions]::RemoveEmptyEntries)) {
            $path = [System.IO.Path]::Combine($path, $part)
            if ([System.IO.File]::Exists($path)) { return $path }
            # Nothing below a missing folder can exist
            if (![System.IO.Directory]::Exists($path)) { return $null }
        }
        return $null
    }

    # Extracts one file from the (already open) image below $OutDir. Without -Force it never overwrites: warns and returns nothing instead.
    # Any other error is reported too, but does not stop the script, so the remaining files still get extracted.
    function Export-Entry {
        param($Entry, [string]$RelativePath, [string]$OutDir, [System.IO.FileStream]$Stream)
        try {
            $target = [System.IO.Path]::GetFullPath((Join-Path $OutDir $RelativePath))
            $root = [System.IO.Path]::GetFullPath($OutDir).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
            # Names come from the image. Don't let them (e.g. with "..") point outside of the output folder.
            if (!$target.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "The path `"$RelativePath`" points outside of the output folder."
            }

            # A folder on the way to the target exists as a file: replace it with -Force, otherwise skip
            $blocking = Get-BlockingFile $root ([System.IO.Path]::GetDirectoryName($target))
            if ($blocking) {
                if (!$Force) {
                    # One warning per blocking file, not one for every file that would be extracted below it
                    if ($script:blockingFiles.Add($blocking)) {
                        Write-Warning "Skipped the files in `"$($blocking.Substring($root.Length))`": a file with this name already exists. Use -Force to replace it with a folder."
                    }
                    return
                }
                [System.IO.File]::Delete($blocking)
            }
            # The other way round a folder is never deleted, not even with -Force: it could contain anything.
            if ([System.IO.Directory]::Exists($target)) {
                Write-Warning "Skipped `"$RelativePath`": a folder with this name already exists. It is not replaced, not even with -Force."
                return
            }

            return $Entry.WriteFile($Stream, $target, [bool]$Force)
        }
        catch {
            $e = $_.Exception
            $exists = $false
            while ($e) {
                if ($e -is [FileAlreadyExistsException]) { $exists = $true; break }
                $e = $e.InnerException
            }
            if ($exists) {
                Write-Warning "Skipped `"$RelativePath`": the file already exists. Use -Force to overwrite it."
            }
            else {
                Write-Error "Could not extract `"$($Entry.FullName)`": $(Get-InnerMessage $_)" -ErrorAction 'Continue'
                # Whether this is fatal is decided after all files were extracted (fatal if none was written)
                $script:partialError = $true
            }
        }
    }

    # File names (inside the image) of the ROMs that are extracted by default -> name of the extracted file.
    $knownRoms = @{
        'zlp_f.n64'        = 'TLoZ-OoT-GC-EU.z64'       # Ocarina of Time EU
        'urazlp_f.n64'     = 'TLoZ-OoT-MQ-GC-EU.z64'    # Ocarina of Time - Master Quest EU
        'zle_f.n64'        = 'TLoZ-OoT-GC-US.z64'       # Ocarina of Time US
        'urazle_f.n64'     = 'TLoZ-OoT-MQ-GC-US.z64'    # Ocarina of Time - Master Quest US
        'zlj_f.n64'        = 'TLoZ-OoT-GC-JP.z64'       # Ocarina of Time JP
        'urazlj_f.n64'     = 'TLoZ-OoT-MQ-GC-JP.z64'    # Ocarina of Time - Master Quest JP
        '120903_zelda.n64' = 'TLoZ-OoT-GC-CE-JP.z64'    # Ocarina of Time Collector's Edition JP
        'zelda2e.n64'      = 'TLoZ-MM-GC-US.z64'        # Majora's Mask US
    }
}
process {
    if (!(Test-Path -LiteralPath $FileIn -PathType Leaf)) {
        Write-Error "File `"$FileIn`" not found."
        $fatalError = $true
        return
    }
    # Relative paths are relative to the PowerShell location. .NET resolves them against the working directory of the process instead, which can differ.
    $FileIn = (Resolve-Path -LiteralPath $FileIn).ProviderPath
    $fileInfo = [System.IO.FileInfo] $FileIn
    # Output folder: -Destination or the current folder. Relative paths are relative to the PowerShell location
    # (GetUnresolvedProviderPathFromPSPath doesn't expand wildcards and works for folders that don't exist yet).
    if ($Destination) { $OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination) }
    else { $OutDir = (Get-Location).ProviderPath }
    $HashScript = Join-Path $PSScriptRoot 'validateHMHash.ps1'

    $Stream = $null
    $HashCheck = $null
    $extractedFiles = [System.Collections.Generic.List[System.IO.FileInfo]]::new()

    try {
        # The image is opened only once. The stream is handed to everything that needs it and closed at the end.
        try {
            $Stream = [System.IO.File]::Open($FileIn, 'Open', 'Read', 'Read')
            # The automatic mode (no -Extract/-ListFiles) always needs the .tgc contents, the ROMs are inside of them.
            $readTGC = [bool]($TGCAsFolder -or !($Extract -or $ListFiles))
            # The format is detected by the content, the file extension doesn't matter.
            $format = [GC.ImageFile]::GetFormat($Stream)
            switch ($format) {
                'GCM' { $Image = [GC.Disc]::new($Stream, $readTGC) }
                'TGC' { $Image = [GC.TGC]::new($Stream, $readTGC) }
                'Unknown' { throw 'This is neither a GameCube disc image (iso / gcm) nor a TGC file.' }
                default { throw "$format images are not supported. Please convert the image to ISO with Dolphin first." }
            }
        }
        catch {
            Write-Error "Error while reading the image: $(Get-InnerMessage $_)"
            $fatalError = $true
            return
        }
        Write-Host '------ Input: ------' -ForegroundColor Cyan
        ([PSCustomObject]@{
            Name      = $fileInfo.Name
            Path      = $fileInfo.Directory
            Format    = $format
            # A TGC has no disc header (no game ID or game name)
            GC_Header = if ($Image -is [GC.Disc]) { $Image.ToString() } else { '-' }
            # No SHA1 of the image: hashing the whole image (up to 1.4 GB) takes too long.
        } | Format-List | Out-String).Trim() | Out-Host

        $list = $Image.GetAllEntries() | & { process { if ($_ -is [FileEntry]) { $_ } } }
        Write-Host '--------------------' -ForegroundColor Cyan

        # A .tgc that could not be read stays a plain file (see FSEntry::Read). Tell the user why,
        # otherwise its contents (e.g. the ROMs) are simply missing without any hint.
        foreach ($entry in $list) {
            if ($entry.LoadError) {
                Write-Warning "Could not read `"$($entry.FullName)`" as TGC, it is treated as a normal file: $($entry.LoadError)"
            }
        }

        # Creates the output folder if it doesn't exist yet (-Destination). Not needed when the list is only sent to the pipeline.
        if ($ListFiles -ne 'Object') {
            try { [void][System.IO.Directory]::CreateDirectory($OutDir) }
            catch {
                Write-Error "Could not create the output folder `"$OutDir`": $(Get-InnerMessage $_)"
                $fatalError = $true
                return
            }
        }

        # Updates the lists of supported ROMs and checks the extracted ROMs in the background while the files are extracted.
        if (!$ListFiles -and (Test-Path -LiteralPath $HashScript -PathType Leaf)) {
            $HashCheck = Start-HashCheck
        }

        if ($ListFiles) {
            if ($ListFiles -eq 'Object') {
                # Unsorted, in the order of the file system (FST): every entry goes down the pipeline on its own
                $list | Write-Output
            }
            else {
                $table = $list | Sort-Object FileOffset | Select-Object FileOffset, Size, Path, Name
                if ($ListFiles -eq 'Json') {
                    $fileName = 'FileList.json'
                    $content = $table | ConvertTo-Json
                }
                else {
                    $fileName = 'FileList.txt'
                    # Fixed width instead of the console width: otherwise long paths are cut off (or the table is empty without a console).
                    $content = ($table | Format-Table -AutoSize | Out-String -Width 4096).Trim()
                }
                $listPath = Join-Path $OutDir $fileName
                if (!$Force -and (Test-Path -LiteralPath $listPath)) {
                    Write-Warning "Skipped `"$fileName`": the file already exists. Use -Force to overwrite it."
                }
                else {
                    try {
                        # UTF-8 without BOM in PowerShell 5.1 and 7 (Out-File in 5.1 can only write UTF-8 with BOM).
                        [System.IO.File]::WriteAllText($listPath, $content + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
                        Write-Host "File list written to `"$listPath`"."
                    }
                    catch {
                        Write-Error "Could not write `"$listPath`": $(Get-InnerMessage $_)"
                        $fatalError = $true
                    }
                }
            }
        }

        elseif ($Extract) {
            # -ErrorAction Stop: otherwise an invalid regular expression only prints an error for every file and carries on
            try { $selected = @($list | Where-Object 'FullName' -match $Extract -ErrorAction Stop) }
            catch {
                Write-Error "Invalid regular expression `"$Extract`": $(Get-InnerMessage $_)"
                $fatalError = $true
                return
            }
            # With -TGCAsFolder a successfully read .tgc is a folder: it is not written as a file, only its contents are.
            $skipped = @($selected | Where-Object { $_ -is [TGC] })
            $selected = @($selected | Where-Object { $_ -isnot [TGC] })
            foreach ($tgc in $skipped) {
                Write-Host "`"$($tgc.FullName)`" is treated as a folder (-TGCAsFolder), so it is not extracted as a file. Its contents are matched on their own."
            }
            if ($selected) {
                foreach ($entry in $selected) {
                    Add-ExtractedFile (Export-Entry $entry (Get-OutputRelativePath $entry) $OutDir $Stream)
                }
            }
            else {
                if (!$skipped) {
                    Write-Error "Could not find any file or path matching the regular expression `"$Extract`"."
                }
                # Nothing to extract
                $fatalError = $true
            }
        }

        else {
            $found = $false
            foreach ($entry in $list) {
                if ($knownRoms.ContainsKey($entry.Name)) {
                    $found = $true
                    Add-ExtractedFile (Export-Entry $entry $knownRoms[$entry.Name] $OutDir $Stream)
                }
            }
            if (!$found) {
                Write-Error "Could not find any supported OoT, MQ or MM ROM."
                $fatalError = $true
            }
        }

        # Errors while extracting, and not a single file was written
        if ($partialError -and $extractedFiles.Count -eq 0) {
            $fatalError = $true
        }
    }
    catch {
        # Unexpected error (the expected ones are handled above). Reported like the others, so the end block still runs
        # (pause, exit code) instead of the script being aborted.
        Write-Error "Unexpected error: $(Get-InnerMessage $_)"
        if ($extractedFiles.Count) { $partialError = $true }
        else { $fatalError = $true }
    }
    finally {
        # Done with the image (also after an error).
        if ($Stream) { $Stream.Dispose() }
        if ($HashCheck) {
            if ($HashCheck.Queued) {
                # No more files follow: the check finishes the remaining ROMs and ends. Its last results are passed on.
                $HashCheck.Input.Complete()
                try {
                    Receive-HashCheck $HashCheck -Wait
                    [void]$HashCheck.Instance.EndInvoke($HashCheck.Handle)
                }
                catch {
                    Write-Error "Error while checking the ROMs: $(Get-InnerMessage $_)"
                    $partialError = $true
                }
            }
            else {
                # No ROM was passed on (none found, none extracted or an error before): nothing to check, so don't wait
                # for the update. Completing the empty input instead could make the check fail with a missing FileIn,
                # if it hasn't bound its parameters yet.
                $HashCheck.Instance.Stop()
            }
            $HashCheck.Instance.Dispose()    # also closes its runspace (created by [powershell]::Create(), so it owns it)
        }
    }

    # Without validateHMHash.ps1 the extracted ROMs are only hashed here (no check against the lists of supported ROMs).
    # Only the ROMs: with -Extract any file can be extracted. Extracted ROMs always end with .z64, because .n64 is renamed on extraction.
    if (!$HashCheck) {
        $extractedFiles | Where-Object { $_.Extension -eq '.z64' } | ForEach-Object {
            if (Test-Path -LiteralPath $_.FullName -PathType Leaf) {
                $header = $null
                $File = $_
                try { $header = [N64.RomHeader]::Read($File) }
                catch {
                    Write-Error "Error while reading the N64 ROM `"$($File.Name)`": $(Get-InnerMessage $_)"
                    $partialError = $true
                }
                # -ErrorAction Stop: Get-FileHash only writes an error (e.g. if the file is locked) and goes on otherwise
                $sha1 = $null
                try { $sha1 = (Get-FileHash -LiteralPath $File.FullName -Algorithm SHA1 -ErrorAction Stop).Hash }
                catch {
                    Write-Error "Could not compute the SHA1 of `"$($File.Name)`": $(Get-InnerMessage $_)"
                    $partialError = $true
                }
                ([PSCustomObject]@{
                    Name       = $File.Name
                    Path       = $File.Directory
                    SHA1       = $sha1
                    N64_Header = $header
                    HM_Game    = $null
                    HM_Type    = $null
                }) | Write-Output
            }
        }
    }
}
end {
    # Always pause (also after errors or if nothing was extracted), otherwise the console window that was opened
    # by drag and drop onto the .bat closes before the messages can be read. Never in list mode: its output may be piped.
    if (!$NoPause -and !$ListFiles) { Pause }
    if ($fatalError) { exit 1 }
    if ($partialError) { exit 2 }
    exit 0
}
