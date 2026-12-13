<#
.DESCRIPTION
Checks N64 ROMs (.z64) against the lists of supported ROMs of the Harbour Masters ports (Ship of Harkinian and 2 Ship 2 Harkinian).

Exit codes:
- 0: no errors.
- 1: fatal error: none of the files could be checked, or -UpdateHashes found no list at all (neither a new nor an old one).
- 2: an error occurred, but at least one file was checked (e.g. a file was not found or its ROM header could not be read), or -UpdateHashes could not update the list and kept the old one.

.NOTES
HM Hash Validator v25.04.04

    MIT License

    Copyright (C) 2025 Spodi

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
Using Module '.\N64.psm1'

[CmdletBinding(PositionalBinding = $true, DefaultParameterSetName = 'Default')]
param (
    # Paths as text: a [FileInfo] parameter would resolve relative paths against the working directory of the process instead
    # of the current PowerShell location. Files from Get-ChildItem are bound by their FullName (alias).
    [Parameter(ParameterSetName = 'Default', Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName, Position = 0, ValueFromRemainingArguments)] [Alias('FullName')] [string[]] $FileIn,
    [Parameter(ParameterSetName = 'Default')] [switch] $NoPause,
    # Only uses the last downloaded lists of supported ROMs (HMHashes.json), no matter how old they are.
    [Parameter(ParameterSetName = 'Default')] [switch] $NoUpdate,
    # Only updates the lists of supported ROMs (HMHashes.json) and does nothing else.
    [Parameter(ParameterSetName = 'Update', Mandatory)] [switch] $UpdateHashes
)

Begin {
    # The cache files always live next to this script, no matter what the current folder is.
    $RateLimitFile = Join-Path $PSScriptRoot 'GitHub_RateLimits.json'
    $HashFile = Join-Path $PSScriptRoot 'HMHashes.json'
    # Without a timeout, Invoke-WebRequest waits forever for a connection that doesn't answer. On a timeout the request
    # counts as failed: the last downloaded lists of supported ROMs are used then.
    $WebTimeoutSec = 15

    # Errors from class methods and web requests come wrapped in other exceptions. This returns the message of the innermost one.
    function Get-InnerMessage {
        param($ErrorRecord)
        $e = $ErrorRecord.Exception
        while ($e.InnerException) { $e = $e.InnerException }
        return $e.Message
    }

    # Writes UTF-8 without BOM in PowerShell 5.1 and 7. The text goes to a temp file first and is then moved over the
    # target, so an interrupted write (e.g. a stopped background update) never leaves a half-written file behind.
    function Write-TextFile {
        param([string]$Path, [string]$Text)
        $tmpPath = $Path + '.tmp'
        [System.IO.File]::WriteAllText($tmpPath, $Text + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $tmpPath -Destination $Path -Force
    }

    # Returns the first value of a response header or $null. The headers have a different type depending on the
    # PowerShell version and on success/error: PS 5.1 string dictionary / WebHeaderCollection,
    # PS 7 dictionary of string arrays / HttpResponseHeaders (which has no indexer, only TryGetValues).
    function Get-HeaderValue {
        param($Headers, [string]$Name)
        if ($null -eq $Headers) { return $null }
        if ($Headers.PSObject.Methods['TryGetValues']) {
            $values = $null
            if ($Headers.TryGetValues($Name, [ref]$values)) { return @($values)[0] }
            return $null
        }
        $value = $Headers[$Name]
        if ($null -ne $value) { return @($value)[0] }
        return $null
    }

    function Invoke-GitHubRestRequest {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)] [string] $Uri
        )
        class GitHub_RateLimits {
            [int]$remaining = 60
            [DateTimeOffset]$reset
            [DateTimeOffset]$retry
            [DateTimeOffset]$next
        }
        Update-TypeData -TypeName 'GitHub_RateLimits' -MemberName 'next' -MemberType ScriptProperty -Value {
            if ($this.remaining -gt 0) {
                $next = $this.retry
            }
            else {
                $next = (@($this.reset, $this.retry) | Measure-Object -Maximum).Maximum
            }
            return [DateTimeOffset]$next
        } -Force

        $prevProg = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        $rates = [GitHub_RateLimits]::new()

        if (Test-Path -LiteralPath $RateLimitFile -PathType Leaf) {
            [GitHub_RateLimits]$rates = Get-Content -LiteralPath $RateLimitFile -Encoding UTF8 | ConvertFrom-Json
        }
        else {
            Write-TextFile $RateLimitFile ($rates | Select-Object * -ExcludeProperty 'next' | ConvertTo-Json)
        }
        $now = [DateTimeOffset]::('now')
        if ($rates.remaining -le 0 -and $rates.next -gt $now) {
            $nextTimespan = '{0:dd}d:{0:hh}h:{0:mm}m:{0:ss}s' -f ($rates.next - $now)
            $ErrorString = "GitHub API rate limit exceeded. Try again in $nextTimespan ($($rates.next.ToLocalTime().toString()))."
            Write-Error $ErrorString
            $ProgressPreference = $prevProg
            return
        }
        elseif ($rates.next -gt $now) {
            $nextTimespan = '{0:dd}d:{0:hh}h:{0:mm}m:{0:ss}s' -f ($rates.next - $now)
            $ErrorString = "GitHub API requested a wait. Try again in $nextTimespan ($($rates.next.ToLocalTime().toString()))."
            Write-Error $ErrorString
            $ProgressPreference = $prevProg
            return
        }

        try {
            $request = Invoke-WebRequest -UseBasicParsing -TimeoutSec $WebTimeoutSec -Uri $Uri
            $response = $request
            $RequestError = 0
        }
        catch {
            # PS 5.1 throws a WebException, PS 7 an HttpResponseException (server answered with an error)
            # or an HttpRequestException (no connection). If the server answered, its answer is in .Exception.Response.
            $response = $_.Exception.Response
            if ($response) { $RequestError = [int]$response.StatusCode }
            else { $RequestError = $_ }
        }

        $remaining = Get-HeaderValue $response.Headers 'x-ratelimit-remaining'
        if ($null -ne $remaining) { $rates.remaining = $remaining }
        $reset = Get-HeaderValue $response.Headers 'x-ratelimit-reset'
        if ($null -ne $reset) { $rates.reset = ([datetimeoffset] '1970-01-01Z').AddSeconds($reset) }
        $retryAfter = Get-HeaderValue $response.Headers 'retry-after'
        if ($null -ne $retryAfter) { $rates.retry = $now.AddSeconds($retryAfter) }
        elseif ($RequestError) { $rates.retry = $now.AddSeconds(60) }
        else { $rates.retry = $now }
        if (($RequestError -eq 403 -or $RequestError -eq 429) -and $rates.remaining -le 0) {
            $rates.remaining--
        }

        Write-TextFile $RateLimitFile ($rates | Select-Object * -ExcludeProperty 'next' | ConvertTo-Json)

        if ($RequestError) {
            if ($rates.remaining -lt 0) {
                $nextTimespan = '{0:dd}d:{0:hh}h:{0:mm}m:{0:ss}s' -f ($rates.next - [DateTimeOffset]::('now'))
                $ErrorString = "GitHub API rate limit exceeded. Try again in $nextTimespan ($($rates.next.ToLocalTime().toString()))."
                Write-Error $ErrorString
                $ProgressPreference = $prevProg
                return
            }
            else {
                Write-Error $RequestError
                $ProgressPreference = $prevProg
                return
            }
        }
        $ProgressPreference = $prevProg
        return $request.Content | ConvertFrom-Json | Add-Member -NotePropertyName 'GhRemainingRate' -NotePropertyValue $rates.remaining -PassThru
    }

    function Get-Hashes {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory)] [String] $owner,
            [Parameter(Mandatory)] [String] $repo,
            [Parameter(Mandatory)] [String] $rawFile
        )
        $prevProg = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'

        # The only API request: the tag of the latest release
        try {
            $latestTag = (Invoke-GitHubRestRequest -Uri ('https://api.github.com/repos/' + $owner + '/' + $repo + '/releases/latest') -ErrorAction Stop).tag_name
        }
        catch {
            # A warning, not an error: a failed update is no error of the check, the old list is used then (see Get-HMHashes).
            # GCIE-PS.ps1 counts errors of this script as errors of the check.
            Write-Warning "Could not get the latest release of $repo from GitHub: $(Get-InnerMessage $_)"
            $ProgressPreference = $prevProg
            return
        }

        # raw.githubusercontent.com accepts tag names directly, so the commit of the tag doesn't have to be looked up.
        # "refs/tags/" makes sure the tag is used, even if a branch has the same name.
        try { $content = ((Invoke-WebRequest -UseBasicParsing -TimeoutSec $WebTimeoutSec -Uri ('https://raw.githubusercontent.com/' + $owner + '/' + $repo + '/refs/tags/' + $latestTag + $rawFile)).Content | ConvertFrom-Json) | & { Process { Add-Member -InputObject $_ 'Version' $latestTag -PassThru } } }
        catch { Write-Verbose "Could not download the list of supported ROMs of release $latestTag of $repo`: $(Get-InnerMessage $_)" }

        if (!$content) {
            Write-Warning "Could not download the list of supported ROMs of the latest release of $repo. Falling back to the default branch."
            # "HEAD" stands for the default branch of the repository, so its name doesn't have to be requested from the API.
            try { $content = ((Invoke-WebRequest -UseBasicParsing -TimeoutSec $WebTimeoutSec -Uri ('https://raw.githubusercontent.com/' + $owner + '/' + $repo + '/HEAD' + $rawFile)).Content | ConvertFrom-Json) | & { Process { Add-Member -InputObject $_ 'Version' 'default branch' -PassThru } } }
            catch { Write-Verbose "Could not download the list of supported ROMs of the default branch of $repo`: $(Get-InnerMessage $_)" }
        }
        $ProgressPreference = $prevProg
        return $content
    }

    function Get-HMHashes {
        if (Test-Path -LiteralPath $HashFile) {
            $Data = Get-Content -LiteralPath $HashFile -Encoding UTF8 | ConvertFrom-Json
        }
        $now = [DateTimeOffset]::('now')
        if ($Data.Hashes -and ($NoUpdate -or ([DateTimeOffset]$Data.lastUpdate.AddHours(1) -gt $now))) {
            return $Data
        }
        if ($NoUpdate) {
            Write-Warning "No downloaded lists of supported ROMs found (`"$HashFile`"). Run once without -NoUpdate to download them."
            return
        }
        Write-Host 'Updating the lists of supported ROMs from GitHub.'
        $params = @{
            owner   = 'HarbourMasters'
            rawFile = '/docs/supportedHashes.json'
        }
        $ports = @(
            @{ Repo = 'Shipwright'; Game = 'SoH' }
            @{ Repo = '2ship2harkinian'; Game = '2S2H' }
            #@{ Repo = 'Starship'; Game = 'Starship' }
        )
        $Hashes = foreach ($port in $ports) {
            $new = Get-Hashes @params -repo $port.Repo
            if ($new) {
                $new | Add-Member 'Game' $port.Game -PassThru -ErrorAction SilentlyContinue
            }
            else {
                # Fall back to the hashes of this port from the last successful update. Outdated hashes are better than none at all.
                $script:hashUpdateFailed = $true
                $old = @($Data.Hashes | Where-Object Game -eq $port.Game)
                if ($old.Count) {
                    Write-Warning "Could not update the list of supported ROMs of $($port.Game) from GitHub. Using the list from the last successful update."
                    $old
                }
                else {
                    Write-Warning "Could not update the list of supported ROMs of $($port.Game) from GitHub."
                }
            }
        }

        if (!$Hashes) { return }

        $Data = [PSCustomObject]@{
            Hashes     = $Hashes
            lastUpdate = $now
        }
        if ($script:hashUpdateFailed) {
            # Not every port could be updated: the list is saved anyway (new hashes where the update worked, old ones where
            # it failed), but marked as outdated, so the next run tries again instead of waiting an hour.
            $Data.lastUpdate = $now.AddHours(-1)
        }
        Write-TextFile $HashFile ($Data | ConvertTo-Json)
        return $Data
    }

    # Exit code (see the help above)
    $hashUpdateFailed = $false
    $fileError = $false
    $outputCount = 0

    $HMHashes = (Get-HMHashes).Hashes

}

Process {
    foreach ($Path in $FileIn) {
        if (!$Path) {
            continue
        }
        # Resolves relative paths against the current PowerShell location. Doesn't expand wildcards and works for files that don't exist.
        $File = [System.IO.FileInfo]$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        # -LiteralPath: names like "Zelda [!].z64" would otherwise be read as wildcards and silently skipped.
        # FullName: the same absolute path that is used for reading the header below.
        if (Test-Path -LiteralPath $File.FullName -PathType Leaf) {
            $header = $null
            if ($File.Extension -eq '.z64') {
                try { $header = [N64.RomHeader]::Read($File) }
                catch {
                    Write-Error "Error while reading the N64 ROM `"$($File.Name)`": $(Get-InnerMessage $_)"
                    $fileError = $true
                    # Where it happened, for bug reports
                    Write-Verbose $_.ScriptStackTrace
                }
            }
            # -ErrorAction Stop: Get-FileHash only writes an error (e.g. if the file is locked) and goes on otherwise
            $FileHash = $null
            try { $FileHash = Get-FileHash -LiteralPath $File.FullName -Algorithm SHA1 -ErrorAction Stop }
            catch {
                Write-Error "Could not compute the SHA1 of `"$($File.Name)`": $(Get-InnerMessage $_)"
                $fileError = $true
            }
            $Compat = if ($FileHash) { $HMHashes | Where-Object sha1 -eq $FileHash.Hash }
            $HM_Game = $null    # reset for every file, otherwise a file without a match shows the game of the previous file
            $HM_Type = $null
            if ($Compat) {
                # A hash can be listed more than once (e.g. in two repos): show every match, but each one only once.
                $HM_Game = (@($Compat) | ForEach-Object { $_.Game + ' (' + $_.Version + ')' } | Select-Object -Unique) -join ', '
                $HM_Type = (@($Compat).name | Select-Object -Unique) -join ', '
            }
            Write-Output ([PSCustomObject]@{
                    Name       = $File.Name
                    Path       = $File.Directory
                    SHA1       = $FileHash.Hash
                    N64_Header = $header
                    HM_Game    = $HM_Game
                    HM_Type    = $HM_Type
                })
            $outputCount++
        }
        else {
            Write-Error "File `"$Path`" not found."
            $fileError = $true
        }
    }
}

End {
    if (!$NoPause -and $FileIn) {
        Pause
    }
    if ($UpdateHashes) {
        if (!$HMHashes) { EXIT 1 }
        if ($hashUpdateFailed) { EXIT 2 }
        EXIT 0
    }
    if ($fileError) {
        if ($outputCount -eq 0) { EXIT 1 }
        EXIT 2
    }
    EXIT 0
}