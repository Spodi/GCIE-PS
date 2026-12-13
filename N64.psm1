<#
.NOTES
N64 Header Classes v24.06.01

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

# SystemIDs are very incomplete, so they aren't really used (GameCode.SystemID is a plain string).
enum SystemID {
    GamePak = 0x4e #N
    DDDisk = 0x44 #D
    GamePakPart = 0x43 #C
    DDDiskPart = 0x45 #E
    Aleck64GamePak = 0x5a #Z
}

enum RegionCode {
    All = 0x41 #A
    Brazil = 0x42 #B
    China = 0x43 #C
    Germany = 0x44 #D
    NorthAmerica = 0x45 #E
    France = 0x46 #F
    Gateway_NTSC = 0x47 #G
    Netherlands = 0x48 #H
    Italy = 0x49 #I
    Japan = 0x4a #J
    Korea = 0x4b #K
    Gateway_PAL = 0x4c #L
    Unknown_M = 0x4d #M
    Canada = 0x4e #N
    Unknown_O = 0x4f #O
    Europe_P = 0x50 #P
    Unknown_Q = 0x51 #Q
    Unknown_R = 0x52 #R
    Spain = 0x53 #S
    Unknown_T = 0x54 #T
    Australia = 0x55 #U
    Unknown_V = 0x56 #V
    Scandinavia = 0x57 #W
    Europe_X = 0x58 #X
    Europe_Y = 0x59 #Y
    Europe_Z = 0x5a #Z
}

class N64BitConverter {
    static [uint32]ReadUInt32BigEndian([byte[]]$source) {
        if ($source.count -ne 4) {
            throw 'The source byte array must contain exactly 4 bytes.'
        }
        [byte[]]$value = $source.Clone()
        if ([System.BitConverter]::IsLittleEndian) {
            [Array]::Reverse($value)
        }
        return [System.BitConverter]::ToUInt32($value, 0)
    }
    static [byte[]]WriteUInt32BigEndian([uint32]$source) {
        $value = [System.BitConverter]::GetBytes($source)
        if ([System.BitConverter]::IsLittleEndian) {
            [Array]::Reverse($value)
        }
        return $value
    }

    static [uint64]ReadUInt64BigEndian([byte[]]$source) {
        if ($source.count -ne 8) {
            throw 'The source byte array must contain exactly 8 bytes.'
        }
        [byte[]]$value = $source.Clone()
        if ([System.BitConverter]::IsLittleEndian) {
            [Array]::Reverse($value)
        }
        return [System.BitConverter]::ToUInt64($value, 0)
    }
    static [byte[]]WriteUInt64BigEndian([uint64]$source) {
        $value = [System.BitConverter]::GetBytes($source)
        if ([System.BitConverter]::IsLittleEndian) {
            [Array]::Reverse($value)
        }
        return $value
    }
}

# Stream handling used by all classes in this module (same rules as in GC.psm1):
#  - Methods that take a PATH open the ROM themselves (once) and close it again.
#  - Methods that take a FileStream only BORROW it: they never close, reopen or store it.
# Not named "ImageFile" like in GC.psm1, because both modules are loaded together and the names would clash.
class RomFile {
    # Opens a ROM for reading. Relative paths are resolved against the PowerShell location (not the .NET working directory).
    static [System.IO.FileStream]Open([string]$Path) {
        if (-not [System.IO.Path]::IsPathRooted($Path)) {
            $Path = Join-Path (Get-Location).ProviderPath $Path
        }
        return [System.IO.File]::Open([System.IO.Path]::GetFullPath($Path), 'Open', 'Read', 'Read')
    }

    static [void]AssertReadable([System.IO.FileStream]$Stream) {
        if (!$Stream.CanRead) {
            throw [System.ArgumentException]::new('The stream is closed. Pass an open stream or use the overload that takes a path.')
        }
        if (!$Stream.CanSeek) {
            throw [System.ArgumentException]::new('The stream is not seekable.')
        }
    }

    # Reads until $Count bytes are in the buffer or the end of the stream is reached.
    # (Stream.Read is allowed to return fewer bytes than requested even if more data follows.)
    # Returns the number of bytes read. This is only smaller than $Count at the end of the stream.
    static [int]ReadBlock([System.IO.FileStream]$Stream, [byte[]]$Buffer, [int]$Count) {
        $total = 0
        while ($total -lt $Count) {
            $n = $Stream.Read($Buffer, $total, $Count - $total)
            if ($n -le 0) { break }
            $total += $n
        }
        return $total
    }
}

class GameCode {
    [string] $SystemID
    [string] $GameID
    [string] $RegionCode    # The code character exactly as stored (e.g. "E"), also if it is not in the RegionCode enum.
    # [string] $Region        # Name of the region from the RegionCode enum, "Unknown" if the code is not in there (ScriptProperty, see below).

    GameCode() {

    }

    GameCode([hashtable]$Properties) {
        foreach ($Property in $Properties.Keys) {
            $value = $Properties.$Property
            # A RegionCode enum value is accepted too, but stored as its code character
            if ($Property -eq 'RegionCode' -and $value -is [RegionCode]) {
                $value = [string][char][int]$value
            }
            $this.$Property = $value
        }
    }

    GameCode([Byte[]]$value) {
        $sjis = [System.Text.Encoding]::GetEncoding(932)
        $this.SystemID = $sjis.GetString($value[0])
        $this.GameID = $sjis.GetString($value[1..2])
        # [char] keeps the byte value as it is (no decoding), so unknown codes are not lost or replaced.
        $this.RegionCode = [string][char]$value[3]
    }

    [string]ToString() {
        return $this.SystemID + $this.GameID + $this.RegionCode
    }

    # Returns the name of a region code from the RegionCode enum of this module, "Unknown" if it isn't in there.
    static [string]GetRegionName([string]$Code) {
        if ($null -eq $Code -or $Code.Length -ne 1) {
            return 'Unknown'
        }
        $number = [int][char]$Code    # Enum.IsDefined needs the underlying type of the enum, which is always [int] in PowerShell 5.1
        if ([Enum]::IsDefined([RegionCode], $number)) {
            return ([RegionCode]$number).ToString()
        }
        return 'Unknown'
    }
}
Update-TypeData -TypeName 'GameCode' -MemberName 'Region' -MemberType ScriptProperty -Value {
    # GC.psm1 and N64.psm1 both define a class "GameCode" and type data is stored by type name, so the module loaded last
    # provides this script block for both classes. Calling the static method of the object's own class keeps the lookup in its own enum.
    $type = $this.GetType()
    return $type::GetRegionName($this.RegionCode)
} -Force

class LibultraVersion {
    [ValidateCount(0x2, 0x2)][byte[]] $Patch
    [Version] $Version
    [string] $Revision

    LibultraVersion() {
        $this.Patch = [byte[]]::new(2)
    }

    LibultraVersion([Byte[]]$value) {
        if ($value.count -ne 4) {
            throw 'Invalid length of the byte array: it must be 4 bytes long.'
        }
        $this.Patch = $value[0x0..0x1]
        # The version is stored as one decimal number (e.g. 20 = 2.0). Integer math, so no floating point remainders end up in the minor version.
        $this.Version = [version]::new([int][Math]::Floor($value[0x2] / 10), [int]($value[0x2] % 10))
        $this.Revision = [System.Text.Encoding]::GetEncoding(932).GetString($value[0x3])
    }

    [string]ToString() {
        return $this.Version.ToString() + $this.Revision
    }
}

class RomHeader {
    [ValidateCount(0x4, 0x4)][byte[]] $PI_BSD_DOM1_Configuration_Flags # Should be 0x80371240 for official ROMs. This is NOT an indicator for endianness, but flags for the max read speed on the cartridge!
    [uint32] $RawClockRate # Should be 0x0000000F except for a few selected ROMs.
    # [uint32] $ClockRate # Count register rate as libultra uses it: (RawClockRate AND 0xFFFFFFF0), 0 replaced by 62500000, times 0.75. The standard RawClockRate 0x0F gives 46875000. See https://n64brew.dev/wiki/ROM_Header
    [uint32] $BootAdress
    [LibultraVersion] $LibultraVersion
    [uint64] $CheckCode
    [ValidateCount(0x8, 0x8)][byte[]] $Unknown1
    [string] $GameName
    [ValidateCount(0x7, 0x7)][byte[]] $HomebrewConfig # Reserved by Nintendo. The homebrew "Advanced ROM Header" uses 0x34-0x37 for controllers 1-4 (only if the game ID is "ED", then Version is a save type bitfield).
    [GameCode] $GameCode
    [byte] $Version

    RomHeader([Byte[]]$value) {
        if ($value.count -ne 0x0040) {
            throw 'Invalid length of the byte array: it must be 64 bytes long.'
        }
        $this.PI_BSD_DOM1_Configuration_Flags = $value[0x0000..0x0003]
        $this.RawClockRate = [N64BitConverter]::ReadUInt32BigEndian($value[0x0004..0x0007])
        $this.BootAdress = [N64BitConverter]::ReadUInt32BigEndian($value[0x0008..0x000b])
        $this.LibultraVersion = [byte[]]$value[0x000c..0x000f]
        $this.CheckCode = [N64BitConverter]::ReadUInt64BigEndian($value[0x0010..0x0017])
        $this.Unknown1 = $value[0x0018..0x001f]
        $this.GameName = [System.Text.Encoding]::GetEncoding(932).GetString($value[0x0020..0x0033]).Trim([char]0).Trim()
        $this.HomebrewConfig = $value[0x0034..0x003a]
        $this.GameCode = [byte[]]$value[0x003b..0x003e]
        $this.Version = $value[0x003F]
    }

    RomHeader() {
        $this.GameCode = [GameCode]::new()
        $this.LibultraVersion = [LibultraVersion]::new()
    }

    RomHeader([hashtable]$Properties) {
        foreach ($Property in $Properties.Keys) {
            $this.$Property = $Properties.$Property
        }
        if ($null -eq $this.GameCode) {
            $this.GameCode = [GameCode]::new()
        }
        if ($null -eq $this.LibultraVersion) {
            $this.LibultraVersion = [LibultraVersion]::new()
        }
    }

    [string]ToString() {
        return "$($this.GameCode) - $($this.GameName)"
    }

    # Opens the ROM itself (once) and closes it again.
    static [RomHeader]Read([string]$File) {
        $Stream = [RomFile]::Open($File)
        try { return [RomHeader]::Read($Stream) }
        finally { $Stream.Dispose() }
    }
    static [RomHeader]Read([System.IO.FileInfo]$File) {
        return [RomHeader]::Read($File.FullName)
    }

    # Borrows the stream: does not close, reopen or store it.
    static [RomHeader]Read([System.IO.FileStream]$Stream) {
        [RomFile]::AssertReadable($Stream)

        $buffer = [byte[]]::new(0x40)
        [void]$Stream.Seek(0, 0)
        $read = [RomFile]::ReadBlock($Stream, $buffer, 0x40)
        if ($read -lt 0x40) {
            throw 'Unexpected end of file while reading the ROM header. The ROM may be truncated.'
        }
        # The first 4 bytes are PI timing flags, not a magic number, and other values are valid (e.g. on replica carts),
        # so they are not checked in general. Only the byte-swapped (v64) and word-swapped (n64) forms of the common
        # 0x80371240 are rejected: the rest of the header would be garbage (or fail with a confusing enum error).
        $first = $buffer[0x0..0x3] -join ','
        if ($first -eq '55,128,64,18' -or $first -eq '64,18,55,128') {
            throw 'This ROM seems to be byte-swapped (v64) or word-swapped (n64). Convert it to big-endian (z64) first.'
        }
        return [RomHeader]$buffer
    }

}
Update-TypeData -TypeName 'RomHeader' -MemberName 'ClockRate' -MemberType ScriptProperty -Value {
    $rate = [uint32]($this.RawClockRate -band 0xFFFFFFF0)
    if ($rate -eq 0) {
        $rate = 62500000    # libultra uses this default if the masked value is 0
    }
    # The Count register ticks every 2 CPU cycles and the CPU runs at 1.5x the given rate, hence * 0.75
    return [uint32]($rate * 0.75)
} -Force
