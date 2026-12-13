<#
.NOTES
GameCube File System Classes v24.06.01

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

# SystemID are very incomplete, so they aren't really used.
enum SystemID {
    GameCube = 0x47 #G
    Promotional = 0x44 #D
    GBAPlayer = 0x55 #U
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

# Just a little thing to not let me confuse those two.
enum FSEntryType {
    File = 0
    Directory = 1
}

# File formats that GetFormat() can tell apart. Only GCM and TGC can be read by this module.
# The compressed formats are recognized to be able to give a helpful error message, as they can contain GameCube discs.
# Wii-only formats (plain Wii discs, WBFS) are not recognized on purpose and return Unknown.
enum ImageFormat {
    Unknown         # none of the formats below (or the file is too short)
    GCM             # uncompressed GameCube disc image (iso / gcm)
    TGC             # standalone TGC file
    GCZ             # Dolphin's compressed format
    CISO            # compact ISO
    WIA             # Wii ISO Archive (despite its name it can contain GameCube discs, too)
    RVZ             # Dolphin's variant of WIA
}

class FileAlreadyExistsException :  System.IO.IOException {
    [string]$File
    FileAlreadyExistsException() : base('File already exists.') { }
    FileAlreadyExistsException([string]$File) : base("`"$($File)`" already exists.") {
        $this.File = $File
    }
}

class GCBitConverter {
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

    static [uint32]ReadUInt24BigEndian([byte[]]$source) {
        if ($source.count -ne 3) {
            throw 'The source byte array must contain exactly 3 bytes.'
        }
        [Byte[]]$value = [byte[]]::new(1) + $source    # "+" already creates a new array, no Clone() needed
        if ([System.BitConverter]::IsLittleEndian) {
            [Array]::Reverse($value)
        }
        return [System.BitConverter]::ToUInt32($value, 0)
    }
    static [byte[]]WriteUInt24BigEndian([uint32]$source) {
        if ($source -gt 16777215) {
            throw 'The source exceeds the maximum value of 16777215.'
        }
        $value = [System.BitConverter]::GetBytes($source)
        if ([System.BitConverter]::IsLittleEndian) {
            [Array]::Reverse($value)
        }
        return $value[1..3]
    }
}

# Stream handling used by all classes in this module:
#  - Methods that take a PATH open the image themselves (once) and close it again.
#  - Methods that take a FileStream only BORROW it: they never close, reopen or store it.
#  - Entries remember the full path of their image ("ImagePath"), not a stream. They stay usable after the
#    stream that was used to read them is closed, WriteFile() simply opens the image again when needed.
class ImageFile {
    # Opens an image for reading. Relative paths are resolved against the PowerShell location (not the .NET working directory).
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

    # FileStream.Name is not always a real path (it can be something like "[Unknown]" if the stream was created from a handle).
    static [bool]HasPath([string]$Name) {
        if ([string]::IsNullOrEmpty($Name)) { return $false }
        try { return [System.IO.Path]::IsPathRooted($Name) }
        catch { return $false }    # Windows PowerShell / .NET Framework throw on invalid path characters
    }

    # Detects the format of a file by the magic numbers at its start. The file extension is not used.
    # Magic numbers as in Dolphin (Source/Core/DiscIO).
    static [ImageFormat]GetFormat([string]$Path) {
        $Stream = [ImageFile]::Open($Path)
        try { return [ImageFile]::GetFormat($Stream) }
        finally { $Stream.Dispose() }
    }
    static [ImageFormat]GetFormat([System.IO.FileInfo]$File) {
        return [ImageFile]::GetFormat($File.FullName)
    }
    # Borrows the stream: reads from the start and restores the position afterwards.
    static [ImageFormat]GetFormat([System.IO.FileStream]$Stream) {
        [ImageFile]::AssertReadable($Stream)
        $buffer = [byte[]]::new(0x20)
        $position = $Stream.Position
        $read = 0
        try {
            [void]$Stream.Seek(0, 'Begin')
            $read = [ImageFile]::ReadBlock($Stream, $buffer, $buffer.Length)
        }
        finally {
            [void]$Stream.Seek($position, 'Begin')
        }
        if ($read -lt 4) { return [ImageFormat]::Unknown }

        # Container formats: magic number at offset 0
        $start = $buffer[0..3] -join ','
        switch ($start) {
            '174,15,56,162' { return [ImageFormat]::TGC }     # AE 0F 38 A2
            '1,192,11,177' { return [ImageFormat]::GCZ }      # 01 C0 0B B1
            '67,73,83,79' { return [ImageFormat]::CISO }      # "CISO"
            '87,73,65,1' { return [ImageFormat]::WIA }        # "WIA" 01
            '82,86,90,1' { return [ImageFormat]::RVZ }        # "RVZ" 01
        }
        if ($read -lt 0x20) { return [ImageFormat]::Unknown }

        # Plain GameCube disc image: magic number in the disc header
        if (($buffer[0x1c..0x1f] -join ',') -eq '194,51,159,61') { return [ImageFormat]::GCM }  # C2 33 9F 3D
        return [ImageFormat]::Unknown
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

class DiscHeader {
    [GameCode] $GameCode
    [string] $MakerCode
    [byte] $DiscID
    [byte] $Version
    [byte] $AudioStreaming
    [byte] $StreamBufferSize
    [ValidateCount(0x12, 0x12)][byte[]] $Unknown1 #should be all 0
    [ValidateCount(0x4, 0x4)][byte[]] $DVDMagic #0xc2339f3d
    [string] $GameName
    [uint32] $DebugMonitorOffset
    [uint32] $DebugMonitorAddress
    [ValidateCount(0x18, 0x18)][byte[]] $Unknown2
    [uint32] $MainExecutableOffset
    [uint32] $FSTOffset
    [uint32] $FSTSize
    [uint32] $FSTSizeMax
    [uint32] $UserOffset
    [uint32] $UserSize
    [ValidateCount(0x4, 0x4)][byte[]] $Unknown3
    [ValidateCount(0x4, 0x4)][byte[]] $Unknown4

    DiscHeader([Byte[]]$value) {
        if ($value.count -ne 0x0440) {
            throw 'Invalid length of the byte array: it must be 1088 bytes long.'
        }
        $sjis = [System.Text.Encoding]::GetEncoding(932)
        $this.GameCode = [byte[]]$value[0x0000..0x0003]
        $this.MakerCode = $sjis.GetString($value[0x0004..0x0005])
        $this.DiscID = $value[0x0006]
        $this.Version = $value[0x0007]
        $this.AudioStreaming = $value[0x0008]
        $this.StreamBufferSize = $value[0x0009]
        $this.Unknown1 = $value[0x000a..0x001b]
        $this.DVDMagic = $value[0x001c..0x001f]
        $this.GameName = $sjis.GetString($value[0x0020..0x03ff]).Trim([char]0).Trim()
        $this.DebugMonitorOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x0400..0x0403])
        $this.DebugMonitorAddress = [GCBitConverter]::ReadUInt32BigEndian($value[0x0404..0x0407])
        $this.Unknown2 = $value[0x0408..0x041f]
        $this.MainExecutableOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x0420..0x0423])
        $this.FSTOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x0424..0x0427])
        $this.FSTSize = [GCBitConverter]::ReadUInt32BigEndian($value[0x0428..0x042B])
        $this.FSTSizeMax = [GCBitConverter]::ReadUInt32BigEndian($value[0x042C..0x042F])
        $this.UserOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x0430..0x0433])
        $this.UserSize = [GCBitConverter]::ReadUInt32BigEndian($value[0x0434..0x0437])
        $this.Unknown3 = $value[0x0438..0x043b]
        $this.Unknown4 = $value[0x043c..0x043f]
    }

    DiscHeader() {
        $this.GameCode = [GameCode]::new()
    }

    DiscHeader([hashtable]$Properties) {
        foreach ($Property in $Properties.Keys) {
            $this.$Property = $Properties.$Property
        }
        if ($null -eq $this.GameCode) {
            $this.GameCode = [GameCode]::new()
        }
    }

    [string]ToString() {
        return "$($this.GameCode) - $($this.GameName)"
    }

    static [DiscHeader]Read([string]$File) {
        $Stream = [ImageFile]::Open($File)
        try { return [DiscHeader]::Read($Stream) }
        finally { $Stream.Dispose() }
    }
    static [DiscHeader]Read([System.IO.FileInfo]$File) {
        return [DiscHeader]::Read($File.FullName)
    }

    # Borrows the stream: does not close, reopen or store it.
    static [DiscHeader]Read([System.IO.FileStream]$Stream) {
        [ImageFile]::AssertReadable($Stream)

        $buffer = [byte[]]::new(0x440)
        [void]$Stream.Seek(0, 0)
        $read = [ImageFile]::ReadBlock($Stream, $buffer, 0x440)
        if ($read -lt 0x440) {
            throw 'Unexpected end of file while reading the disc header. The image may be truncated.'
        }
        $Magic = [byte[]]@(0xc2, 0x33, 0x9f, 0x3d)
        if (($buffer[0x001c..0x001f] -join ',') -ne ($Magic -join ',')) {
            throw "This doesn't seem to be a GameCube disc, or its endianness is wrong."
        }
        return [DiscHeader]$buffer
    }
}

class TGCHeader {
    [uint32] $OwnOffset
    [ValidateCount(0x4, 0x4)][byte[]] $TGCMagic
    [ValidateCount(0x4, 0x4)][byte[]] $Unknown1
    [uint32] $HeaderSize
    [uint32] $RelativeFSTOffset
    # [uint32] $FSTOffset    # ScriptProperty, see Update-TypeData below
    [uint32] $FSTSize
    [uint32] $FSTSizeMax
    [uint32] $MainExecutableOffset
    [uint32] $MainExecutableSize
    [uint32] $FileAreaOffset
    [ValidateCount(0x4, 0x4)][byte[]] $Unknown2
    [uint32] $BannerOffset
    [uint32] $BannerSize
    [uint32] $VirtualFileAreaOffset
    # [int32] $TGCOffsetShift    # ScriptProperty, see Update-TypeData below


    TGCHeader() {}

    TGCHeader([byte[]]$value) {
        $this.TGCMagic = $value[0x0000..0x0003]
        $this.Unknown1 = $value[0x0004..0x0007]
        $this.HeaderSize = [GCBitConverter]::ReadUInt32BigEndian($value[0x0008..0x000b])
        $this.RelativeFSTOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x0010..0x0013])
        $this.FSTSize = [GCBitConverter]::ReadUInt32BigEndian($value[0x0014..0x0017])
        $this.FSTSizeMax = [GCBitConverter]::ReadUInt32BigEndian($value[0x0018..0x001b])
        $this.MainExecutableOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x001c..0x001f])
        $this.MainExecutableSize = [GCBitConverter]::ReadUInt32BigEndian($value[0x0020..0x0023])
        $this.FileAreaOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x0024..0x0027])
        $this.Unknown2 = $value[0x0028..0x002b]
        $this.BannerOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x002c..0x002f])
        $this.BannerSize = [GCBitConverter]::ReadUInt32BigEndian($value[0x0030..0x0033])
        $this.VirtualFileAreaOffset = [GCBitConverter]::ReadUInt32BigEndian($value[0x0034..0x0037])
    }

    static [TGCHeader]Read([string]$File) {
        $Stream = [ImageFile]::Open($File)
        try { return [TGCHeader]::Read($Stream, [uint32]0) }
        finally { $Stream.Dispose() }
    }

    static [TGCHeader]Read([System.IO.FileInfo]$File) {
        return [TGCHeader]::Read($File.FullName)
    }

    static [TGCHeader]Read([FileEntry]$FSEntry) {
        $Stream = [ImageFile]::Open($FSEntry.ImagePath)
        try { return [TGCHeader]::Read($Stream, $FSEntry.FileOffset) }
        finally { $Stream.Dispose() }
    }

    # Borrows the stream: does not close, reopen or store it.
    static [TGCHeader]Read([System.IO.FileStream]$Stream, [uint32]$FileOffset) {
        [ImageFile]::AssertReadable($Stream)

        $Magic = [Byte[]]@(0xae, 0x0f, 0x38, 0xa2)
        $buffer = [byte[]]::new(0x38)

        [void]$Stream.Seek($FileOffset, 0)
        $read = [ImageFile]::ReadBlock($Stream, $buffer, 0x38)
        if ($read -lt 0x38) {
            throw "Unexpected end of image while reading the TGC header at offset $FileOffset. The image may be truncated."
        }
        if (($buffer[0x0000..0x0003] -join ',') -ne ($Magic -join ',')) {
            throw "This doesn't seem to be a TGC file, or its endianness is wrong.`nIf you are sure this is a valid file, it is probably missing a TGC header.`nPlease report the name of the ROM this is from and its hash here: https://github.com/Spodi/GCIE-PS/issues .`nDo NOT send or link the file/ROM!"
        }
        $header = [TGCHeader]$buffer
        $header.OwnOffset = $FileOffset
        return $header
    }
}
Update-TypeData -TypeName 'TGCHeader' -MemberName 'FSTOffset' -MemberType ScriptProperty -Value {
    return [uint32]$this.OwnOffset + $this.RelativeFSTOffset
} -Force

Update-TypeData -TypeName 'TGCHeader' -MemberName 'TGCOffsetShift' -MemberType ScriptProperty -Value {
    return [int32](($this.FileAreaOffset - $this.VirtualFileAreaOffset) + $this.OwnOffset)
} -Force

class FSEntryRaw {
    [byte] $DirectoryFlag = 0
    [ValidateCount(0x3, 0x3)][byte[]] $NameOffsetIntoStringTable = [byte[]]::new(3)
    [ValidateCount(0x4, 0x4)][byte[]] $FileOffset_ParentDirIndex = [byte[]]::new(4)
    [ValidateCount(0x4, 0x4)][byte[]] $Size_NextDirIndex_NumEntries = [byte[]]::new(4)

    FSEntryRaw() {}

    FSEntryRaw([hashtable]$Properties) {
        foreach ($Property in $Properties.Keys) {
            $this.$Property = $Properties.$Property
        }
    }

    FSEntryRaw([Byte[]]$value) {
        if ($value.count -ne 12) {
            throw 'Invalid length of the byte array: it must be 12 bytes long.'
        }
        $this.DirectoryFlag = $value[0]
        $this.NameOffsetIntoStringTable = $value[1..3]
        $this.FileOffset_ParentDirIndex = $value[4..7]
        $this.Size_NextDirIndex_NumEntries = $value[8..11]
    }
}
class FSEntry {
    hidden [string] $ImagePath # full path of the image this entry belongs to
    # [FSEntryType] $Type    # ScriptProperty, see Update-TypeData below
    [uint32] $Index
    [string] $RelativePath
    # [string] $Path    # ScriptProperty, see Update-TypeData below
    # [uint32] $NameOffsetIntoStringTable    # ScriptProperty, see Update-TypeData below
    [string] $Name
    # [string] $FullName    # ScriptProperty, see Update-TypeData below
    [uint32] $ParentDirIndex
    [FSEntryRaw] $RawData


    [string]ToString() {
        return $this.FullName
    }

    # The TGC this entry is in ($null for entries of a disc or of a standalone TGC).
    # Stored outside of the object on purpose: as a property it would be a circular reference (the TGC contains this entry
    # in its Entries), and ConvertTo-Json or Export-Clixml would write the whole TGC again for every entry.
    # Even hidden properties are serialized, methods are not. The table holds its keys weakly, so entries can still be freed.
    hidden static [System.Runtime.CompilerServices.ConditionalWeakTable[object, object]] $ParentFiles = [System.Runtime.CompilerServices.ConditionalWeakTable[object, object]]::new()

    [FSEntry]GetParentFile() {
        $ParentFile = $null
        if ([FSEntry]::ParentFiles.TryGetValue($this, [ref]$ParentFile)) { return $ParentFile }
        return $null
    }

    hidden [void]SetParentFile([FSEntry]$ParentFile) {
        [void][FSEntry]::ParentFiles.Remove($this)
        if ($null -ne $ParentFile) { [FSEntry]::ParentFiles.Add($this, $ParentFile) }
    }

    # Returns the entries and, recursively, the entries of every TGC among them (used by Disc and TGC).
    hidden static [FSEntry[]]Flatten([FSEntry[]]$Entries) {
        $Files = & {
            foreach ($Entry in $Entries) {
                $Entry
                if ($Entry -is [TGC]) {
                    [FSEntry]::Flatten($Entry.Entries)
                }
            }
        }
        if ($null -eq $Files) { return [FSEntry[]]@() }
        return $Files
    }

    # --- Owning overloads: open the image once, read everything, close it again ---
    static [FSEntry[]]Read([string]$File) {
        $Stream = [ImageFile]::Open($File)
        try { return [FSEntry]::Read($Stream) }
        finally { $Stream.Dispose() }
    }
    static [FSEntry[]]Read([System.IO.FileInfo]$File) {
        return [FSEntry]::Read($File.FullName)
    }

    # --- Borrowing overloads: the stream stays open and is never closed here ---
    static [FSEntry[]]Read([System.IO.FileStream]$Stream) {
        $Header = [DiscHeader]::Read($Stream)
        return [FSEntry]::Read($Stream, $Header.FSTOffset, $Header.FSTSize, 0, $null)
    }
    static [FSEntry[]]Read([System.IO.FileStream]$Stream, [DiscHeader]$Header) {
        return [FSEntry]::Read($Stream, $Header.FSTOffset, $Header.FSTSize, 0, $null)
    }
    static [FSEntry[]]Read([System.IO.FileStream]$Stream, [TGCHeader]$Header) {
        return [FSEntry]::Read($Stream, $Header.FSTOffset, $Header.FSTSize, $Header.TGCOffsetShift, $null)
    }
    static [FSEntry[]]Read([System.IO.FileStream]$Stream, [TGCHeader]$Header, [FSEntry]$ParentFile) {
        return [FSEntry]::Read($Stream, $Header.FSTOffset, $Header.FSTSize, $Header.TGCOffsetShift, $ParentFile)
    }

    static [FSEntry[]]Read([System.IO.FileStream]$Stream, [uint32]$FSTOffset, [uint32]$FSTSize, [int32]$TGCOffsetShift, [FSEntry]$ParentFile) {
        return [FSEntry]::Read($Stream, $FSTOffset, $FSTSize, $TGCOffsetShift, $ParentFile, $true)
    }

    # $ReadTGC: $true  = every *.tgc file is read as an embedded image and returned as [TGC] (its entries are reachable via GetAllEntries()).
    #           $false = *.tgc files stay plain [FileEntry] objects, their file system is not read.
    static [FSEntry[]]Read([System.IO.FileStream]$Stream, [DiscHeader]$Header, [bool]$ReadTGC) {
        return [FSEntry]::Read($Stream, $Header.FSTOffset, $Header.FSTSize, 0, $null, $ReadTGC)
    }
    static [FSEntry[]]Read([System.IO.FileStream]$Stream, [TGCHeader]$Header, [bool]$ReadTGC) {
        return [FSEntry]::Read($Stream, $Header.FSTOffset, $Header.FSTSize, $Header.TGCOffsetShift, $null, $ReadTGC)
    }

    static [FSEntry[]]Read([System.IO.FileStream]$Stream, [uint32]$FSTOffset, [uint32]$FSTSize, [int32]$TGCOffsetShift, [FSEntry]$ParentFile, [bool]$ReadTGC) {
        [ImageFile]::AssertReadable($Stream)
        $image = $Stream.Name

        $buffer = [byte[]]::new(0x0C)
        [void]$Stream.Seek($FSTOffset, 0)
        $read = [ImageFile]::ReadBlock($Stream, $buffer, 0xC)
        if ($read -lt 0xC) {
            throw 'Unexpected end of file while reading the file system table. The image may be truncated.'
        }
        $root = [RootEntry]$buffer
        $entryCount = $root.EntryCount    # cache it, the ScriptProperty decodes the raw bytes on every access
        # The entry table (12 bytes per entry, root included) has to fit into the FST. Checking this first
        # avoids reading garbage for a corrupt entry count.
        if ($entryCount -lt 1 -or [int64]$entryCount * 12 -gt $FSTSize) {
            throw "Invalid FST: $entryCount entries do not fit into the FST size of $FSTSize bytes."
        }
        $dirStack = [System.Collections.Generic.Stack[object]]::new()

        $FST = & { for ($i = 1; $i -lt $entryCount; $i++) {
                if ([ImageFile]::ReadBlock($Stream, $buffer, 0xC) -ne 0xC) {
                    throw 'Unexpected end of file while reading the file system table.'
                }

                while ($dirStack.Count -gt 0 -and $i -ge $dirStack.Peek().Next) {
                    [void]$dirStack.Pop()
                }

                $flag = $buffer[0]
                if ($flag -gt 1) {
                    throw "Invalid FST: entry $i has an unknown type flag ($flag)."
                }
                if ($flag -eq [int][FSEntryType]::Directory) {
                    $Entry = [DirectoryEntry]$buffer
                    $dirStack.Push([PSCustomObject]@{
                            Index = $i
                            Next  = $Entry.NextDirIndex
                        })
                }
                else {
                    $Entry = [FileEntry]$buffer
                    $Entry.ParentDirIndex = if ($dirStack.Count -gt 0) { $dirStack.Peek().Index } else { 0 }
                    $Entry.TGCOffsetShift = $TGCOffsetShift
                }
                $Entry.Index = $i
                $Entry.SetParentFile($ParentFile)
                $Entry.ImagePath = $image
                $Entry
            }
        }

        $entryTableSize = $Stream.Position - $FSTOffset
        $StringTableSize = [int][Math]::Min($FSTSize - $entryTableSize, $Stream.Length - $Stream.Position)
        $FSTStringTable = [byte[]]::new($StringTableSize)
        [void][ImageFile]::ReadBlock($Stream, $FSTStringTable, $FSTStringTable.Length)

        # One pass: name from the string table, path, and (optionally) reading the TGC.
        # The FST is in index order and a directory always comes before its children, so the path of the parent
        # is already known when its children are processed. That keeps the entries in index order (no grouping/sorting).
        # Funny enough "& {Process { }}"  is MUCH faster then "Foreach-Object { }" and does the same.
        $sjis = [System.Text.Encoding]::GetEncoding(932)    # get it once, not once per entry
        $dirPath = @{ 0 = '/' }    # relative path of every directory by index (keys are cast to [int], hashtable keys of different numeric types don't match)
        $FST = $FST | & { process {
                $start = [int]$_.NameOffsetIntoStringTable
                if ($start -gt $FSTStringTable.Length) {
                    throw "Invalid FST: the name of entry $($_.Index) points outside of the string table."
                }
                $end = [Array]::IndexOf($FSTStringTable, [byte]0, $start)
                if ($end -lt 0) { $end = $FSTStringTable.Length }    # unterminated name: take everything up to the end
                $_.Name = $sjis.GetString($FSTStringTable, $start, $end - $start)

                $_.RelativePath = $dirPath[[int]$_.ParentDirIndex]
                if ($null -eq $_.RelativePath) {
                    throw "Invalid FST: the parent directory of entry $($_.Index) does not come before it."
                }
                if ($_ -is [DirectoryEntry]) { $dirPath[[int]$_.Index] = $_.RelativePath + $_.Name + '/' }

                # Read the TGC. The stream is still open here, so it is simply handed down (no reopening).
                if ($ReadTGC -and $_ -is [FileEntry] -and $_.Name -match '\.tgc$') {
                    $entry = $_    # in catch $_ is the ErrorRecord
                    try { [TGC]::new($Stream, $entry) }
                    catch {
                        $inner = $_.Exception
                        while ($inner.InnerException) { $inner = $inner.InnerException }
                        $entry.LoadError = $inner.Message
                        $entry
                    }
                }
                else {
                    $_
                }
            } }
        if ($null -eq $FST) { return [FSEntry[]]@() }    # no entries at all: return an empty array instead of $null
        return $FST
    }
}
Update-TypeData -TypeName 'FSEntry' -MemberName 'Type' -MemberType ScriptProperty -Value {
    return [FSEntryType]$this.RawData.DirectoryFlag
} -SecondValue {
    param($value)
    $this.RawData.DirectoryFlag = [FSEntryType]$value
} -Force
Update-TypeData -TypeName 'FSEntry' -MemberName 'NameOffsetIntoStringTable' -MemberType ScriptProperty -Value {
    return [GCBitConverter]::ReadUInt24BigEndian($this.RawData.NameOffsetIntoStringTable)
} -SecondValue {
    param($value)
    $this.RawData.NameOffsetIntoStringTable = [GCBitConverter]::WriteUInt24BigEndian($value)
} -Force
Update-TypeData -TypeName 'FSEntry' -MemberName 'Path' -MemberType ScriptProperty -Value {
    $ParentFile = $this.GetParentFile()
    if ($ParentFile) { return $ParentFile.FullName + $this.RelativePath }
    return $this.RelativePath
} -Force
Update-TypeData -TypeName 'FSEntry' -DefaultDisplayPropertySet Type, FileOffset, Size, Path, Name -Force

class RootEntry : FSEntry {
    # [uint32] $EntryCount    # ScriptProperty, see Update-TypeData below

    RootEntry() {
        $this.RawData = [FSEntryRaw]::new()
    }

    RootEntry([byte[]]$value) {
        # Why does the Profiler (Trace-Script) crash here?
        $this.RawData = [FSEntryRaw]::new($value)
    }

}
Update-TypeData -TypeName 'RootEntry' -MemberName 'EntryCount' -MemberType ScriptProperty -Value {
    return [uint32][GCBitConverter]::ReadUInt32BigEndian($this.RawData.Size_NextDirIndex_NumEntries)
} -SecondValue {
    param($value)
    $this.RawData.Size_NextDirIndex_NumEntries = [GCBitConverter]::WriteUInt32BigEndian($value)
} -Force

class FileEntry : FSEntry {
    # [uint32] $FileOffset    # ScriptProperty, see Update-TypeData below
    [int32] $TGCOffsetShift
    # [uint32] $Size    # ScriptProperty, see Update-TypeData below
    [string] $LoadError

    FileEntry() {
        # Never leave RawData $null: the ScriptProperty getters (Size, FileOffset, ...) would silently return $null
        $this.RawData = [FSEntryRaw]::new()
    }

    FileEntry([byte[]]$value) {
        $this.RawData = [FSEntryRaw]::new($value)
    }

    [System.IO.FileInfo]WriteFile([String]$fileOut) {
        return $this.WriteFile($fileOut, $false)
    }

    # Opens the image itself (once) for this file.
    [System.IO.FileInfo]WriteFile([String]$fileOut, [bool]$force) {
        if (![ImageFile]::HasPath($this.ImagePath)) {
            throw "The path of the image is unknown (`"$($this.ImagePath)`"). This happens if the entries were read from a stream without a file name. Use the overload that takes an open stream."
        }
        $Stream = [ImageFile]::Open($this.ImagePath)
        try { return $this.WriteFile($Stream, $fileOut, $force) }
        finally { $Stream.Dispose() }
    }

    [System.IO.FileInfo]WriteFile([System.IO.FileStream]$Stream, [String]$fileOut) {
        return $this.WriteFile($Stream, $fileOut, $false)
    }

    # Borrows an already open stream of the image (useful to extract many files with a single open).
    # The data is written to "<fileOut>.part" first and only moved over the target when it is complete.
    [System.IO.FileInfo]WriteFile([System.IO.FileStream]$Stream, [String]$fileOut, [bool]$force) {
        [ImageFile]::AssertReadable($Stream)
        # Only comparable if both sides know a real path
        if ([ImageFile]::HasPath($Stream.Name) -and [ImageFile]::HasPath($this.ImagePath) -and ([System.IO.Path]::GetFullPath($Stream.Name) -ne [System.IO.Path]::GetFullPath($this.ImagePath))) {
            throw "The stream belongs to `"$($Stream.Name)`", but `"$($this.FullName)`" is stored in `"$($this.ImagePath)`"."
        }

        if (-not [System.IO.Path]::IsPathRooted($fileOut)) {
            $fileOut = Join-Path (Get-Location).ProviderPath $fileOut
        }
        $fullPath = [System.IO.Path]::GetFullPath($fileOut)
        $tmpPath = $fullPath + '.part'

        if (!$force -and (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            throw [FileAlreadyExistsException]::new($fullPath)
        }

        [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($fullPath))

        $write = $null
        $success = $false
        try {
            $write = [System.IO.File]::Open($tmpPath, 'Create', 'Write')

            $buffer = [byte[]]::new(131072)
            $remaining = [int64]$this.Size
            [void]$Stream.Seek($this.FileOffset, 'Begin')

            while ($remaining -gt 0) {
                $toRead = [int][Math]::Min($buffer.Length, $remaining)
                $n = $Stream.Read($buffer, 0, $toRead)
                if ($n -le 0) {
                    throw [System.IO.EndOfStreamException]::new("Unexpected end of image while reading `"$($this.FullName)`". The image may be truncated.")
                }
                $write.Write($buffer, 0, $n)
                $remaining -= $n
            }

            $write.Dispose()
            $write = $null

            if ([System.IO.File]::Exists($fullPath)) {
                # Delete and move instead of File.Replace: Replace copies metadata (creation time, permissions, streams, ...)
                # of the old file to the new one, which can fail. An extracted file should look the same as on the first extraction.
                [System.IO.File]::Delete($fullPath)
            }
            [System.IO.File]::Move($tmpPath, $fullPath)
            $success = $true
        }
        finally {
            if ($write) { $write.Dispose() }

            if (!$success) {
                try { [System.IO.File]::Delete($tmpPath) } catch { }
            }
        }
        return [System.IO.FileInfo]$fullPath
    }

}
Update-TypeData -TypeName 'FileEntry' -MemberName 'FileOffset' -MemberType ScriptProperty -Value {
    return [uint32]([GCBitConverter]::ReadUInt32BigEndian($this.RawData.FileOffset_ParentDirIndex) + $this.TGCOffsetShift)
} -SecondValue {
    param($value)
    $this.RawData.FileOffset_ParentDirIndex = [GCBitConverter]::WriteUInt32BigEndian(($value - $this.TGCOffsetShift))
} -Force
Update-TypeData -TypeName 'FileEntry' -MemberName 'Size' -MemberType ScriptProperty -Value {
    return [uint32][GCBitConverter]::ReadUInt32BigEndian($this.RawData.Size_NextDirIndex_NumEntries)
} -SecondValue {
    param($value)
    $this.RawData.Size_NextDirIndex_NumEntries = [GCBitConverter]::WriteUInt32BigEndian($value)
} -Force
Update-TypeData -TypeName 'FileEntry' -MemberName 'FullName' -MemberType ScriptProperty -Value {
    return $this.Path + $this.Name
} -Force

class DirectoryEntry : FSEntry {
    # hidden [uint32] $NextDirIndex    # ScriptProperty, see Update-TypeData below

    DirectoryEntry([byte[]]$value) {
        $this.RawData = [FSEntryRaw]::new($value)
    }
}
Update-TypeData -TypeName 'DirectoryEntry' -MemberName 'ParentDirIndex' -MemberType ScriptProperty -Value {
    return [GCBitConverter]::ReadUInt32BigEndian($this.RawData.FileOffset_ParentDirIndex)
} -SecondValue {
    param($value)
    $this.RawData.FileOffset_ParentDirIndex = [GCBitConverter]::WriteUInt32BigEndian($value)
} -Force
Update-TypeData -TypeName 'DirectoryEntry' -MemberName 'NextDirIndex' -MemberType ScriptProperty -Value {
    return [uint32][GCBitConverter]::ReadUInt32BigEndian($this.RawData.Size_NextDirIndex_NumEntries)
} -SecondValue {
    param($value)
    $this.RawData.Size_NextDirIndex_NumEntries = [GCBitConverter]::WriteUInt32BigEndian($value)
} -Force
Update-TypeData -TypeName 'DirectoryEntry' -MemberName 'FullName' -MemberType ScriptProperty -Value {
    return $this.Path + $this.Name + '/'
} -Force

class TGC : FileEntry {
    [TGCHeader] $Header
    [FSEntry[]] $Entries

    # --- A standalone .tgc file: opens it once ---
    # $ReadTGC: like for Disc, whether .tgc files inside of it are read, too. The constructors without it read them ($true).
    TGC([string]$File) {
        $this.InitStandalone($File, $true)
    }
    TGC([System.IO.FileInfo]$File) {
        $this.InitStandalone($File.FullName, $true)
    }
    TGC([string]$File, [bool]$ReadTGC) {
        $this.InitStandalone($File, $ReadTGC)
    }
    TGC([System.IO.FileInfo]$File, [bool]$ReadTGC) {
        $this.InitStandalone($File.FullName, $ReadTGC)
    }

    # --- A standalone .tgc file that is already open: the stream is borrowed, the caller closes it ---
    TGC([System.IO.FileStream]$Stream) {
        $this.InitStandalone($Stream, $true)
    }
    TGC([System.IO.FileStream]$Stream, [bool]$ReadTGC) {
        $this.InitStandalone($Stream, $ReadTGC)
    }

    # --- A .tgc entry of an image that is already open: the stream is borrowed (used while reading the FST) ---
    TGC([System.IO.FileStream]$Stream, [FileEntry]$FSEntry) {
        $this.InitFromEntry($Stream, $FSEntry)
    }

    # --- A .tgc entry of an image that is not open: opens it once ---
    TGC([FileEntry]$FSEntry) {
        $Stream = [ImageFile]::Open($FSEntry.ImagePath)
        try { $this.InitFromEntry($Stream, $FSEntry) }
        finally { $Stream.Dispose() }
    }

    # PowerShell constructors can't call each other, so the opening and closing lives here instead.
    hidden [void]InitStandalone([string]$File, [bool]$ReadTGC) {
        $Stream = [ImageFile]::Open($File)
        try { $this.InitStandalone($Stream, $ReadTGC) }
        finally { $Stream.Dispose() }
    }

    hidden [void]InitStandalone([System.IO.FileStream]$Stream, [bool]$ReadTGC) {
        [ImageFile]::AssertReadable($Stream)
        $this.ImagePath = $Stream.Name
        # A standalone .tgc is its own "image": the file starts at offset 0 and is as big as the file
        $this.Name = [System.IO.Path]::GetFileName($Stream.Name)
        $this.Size = [uint32][Math]::Min($Stream.Length, [uint32]::MaxValue)
        $this.Header = [TGCHeader]::Read($Stream, [uint32]0)
        $this.Entries = [FSEntry]::Read($Stream, $this.Header, $ReadTGC)
    }

    hidden [void]InitFromEntry([System.IO.FileStream]$Stream, [FileEntry]$FSEntry) {
        [ImageFile]::AssertReadable($Stream)
        $this.Header = [TGCHeader]::Read($Stream, $FSEntry.FileOffset)
        # Copy exactly the stored fields (everything else, like Size or FileOffset, is derived from RawData).
        # Not using Get-Member here: what it reports for properties overridden by Update-TypeData is not obvious.
        foreach ($Name in 'ImagePath', 'Index', 'RelativePath', 'Name', 'ParentDirIndex', 'RawData', 'TGCOffsetShift', 'LoadError') {
            $this.$Name = $FSEntry.$Name
        }
        $this.SetParentFile($FSEntry.GetParentFile())
        # $this, not $FSEntry: the entries of this TGC belong to this object, not to the FileEntry it was created from.
        $this.Entries = [FSEntry]::Read($Stream, $this.Header, $this)
    }

    [FSEntry[]]GetAllEntries() {
        return [FSEntry]::Flatten($this.Entries)
    }
}

class Disc {
    [DiscHeader] $Header
    [FSEntry[]] $Entries

    # $ReadTGC: see FSEntry::Read. The constructors without it read TGCs ($true).

    # --- Path: opens the image once and closes it again ---
    Disc([string]$File) {
        $this.Init($File, $true)
    }
    Disc([System.IO.FileInfo]$File) {
        $this.Init($File.FullName, $true)
    }
    Disc([string]$File, [bool]$ReadTGC) {
        $this.Init($File, $ReadTGC)
    }
    Disc([System.IO.FileInfo]$File, [bool]$ReadTGC) {
        $this.Init($File.FullName, $ReadTGC)
    }

    # --- Stream: borrowed, the caller closes it. The entries only remember the path, not the stream. ---
    Disc([System.IO.FileStream]$Stream) {
        $this.Init($Stream, $true)
    }
    Disc([System.IO.FileStream]$Stream, [bool]$ReadTGC) {
        $this.Init($Stream, $ReadTGC)
    }

    # PowerShell constructors can't call each other, so the opening and closing lives here instead.
    hidden [void]Init([string]$File, [bool]$ReadTGC) {
        $Stream = [ImageFile]::Open($File)
        try { $this.Init($Stream, $ReadTGC) }
        finally { $Stream.Dispose() }
    }

    hidden [void]Init([System.IO.FileStream]$Stream, [bool]$ReadTGC) {
        [ImageFile]::AssertReadable($Stream)
        $this.Header = [DiscHeader]::Read($Stream)
        $this.Entries = [FSEntry]::Read($Stream, $this.Header, $ReadTGC)
    }

    [string]ToString() {
        return $this.Header.toString()
    }

    [FSEntry[]]GetAllEntries() {
        return [FSEntry]::Flatten($this.Entries)
    }
}
