using System;
using System.IO;
using GCIE;

namespace N64
{
    /// <summary>SystemIDs are very incomplete, so they aren't really used (GameCode.SystemID is a plain string).</summary>
    public enum SystemID
    {
        GamePak = 0x4e,        // N
        DDDisk = 0x44,         // D
        GamePakPart = 0x43,    // C
        DDDiskPart = 0x45,     // E
        Aleck64GamePak = 0x5a, // Z
    }

    public enum RegionCode
    {
        All = 0x41,          // A
        Brazil = 0x42,       // B
        China = 0x43,        // C
        Germany = 0x44,      // D
        NorthAmerica = 0x45, // E
        France = 0x46,       // F
        Gateway_NTSC = 0x47, // G
        Netherlands = 0x48,  // H
        Italy = 0x49,        // I
        Japan = 0x4a,        // J
        Korea = 0x4b,        // K
        Gateway_PAL = 0x4c,  // L
        Unknown_M = 0x4d,    // M
        Canada = 0x4e,       // N
        Unknown_O = 0x4f,    // O
        Europe_P = 0x50,     // P
        Unknown_Q = 0x51,    // Q
        Unknown_R = 0x52,    // R
        Spain = 0x53,        // S
        Unknown_T = 0x54,    // T
        Australia = 0x55,    // U
        Unknown_V = 0x56,    // V
        Scandinavia = 0x57,  // W
        Europe_X = 0x58,     // X
        Europe_Y = 0x59,     // Y
        Europe_Z = 0x5a,     // Z
    }

    /// <summary>Byte order of a ROM file, detected by the common value 0x80371240 of its first 4 bytes.</summary>
    public enum RomByteOrder
    {
        Unknown,     // other first bytes (also possible for valid ROMs, e.g. from replica carts) or too short
        BigEndian,   // z64: the native order, the only one RomHeader can read
        ByteSwapped, // v64: every 2 bytes swapped
        WordSwapped, // n64: every 4 bytes reversed
    }

    public class GameCode
    {
        public string SystemID { get; set; }
        public string GameID { get; set; }

        /// <summary>The code character exactly as stored (e.g. "E"), also if it is not in the RegionCode enum.</summary>
        public string RegionCode { get; set; }

        /// <summary>Name of the region from the RegionCode enum, "Unknown" if the code is not in there.</summary>
        public string Region => GetRegionName(RegionCode);

        public GameCode() { }

        public GameCode(byte[] value) : this(value, 0) { }

        public GameCode(byte[] value, int offset)
        {
            SystemID = ShiftJis.GetString(value, offset, 1);
            GameID = ShiftJis.GetString(value, offset + 1, 2);
            // A plain cast keeps the byte value as it is (no decoding), so unknown codes are not lost or replaced.
            RegionCode = ((char)value[offset + 3]).ToString();
        }

        public override string ToString()
        {
            return SystemID + GameID + RegionCode;
        }

        /// <summary>Returns the name of a region code from the RegionCode enum, "Unknown" if it isn't in there.</summary>
        public static string GetRegionName(string code)
        {
            if (code == null || code.Length != 1)
            {
                return "Unknown";
            }
            int number = code[0];
            if (Enum.IsDefined(typeof(RegionCode), number))
            {
                return ((RegionCode)number).ToString();
            }
            return "Unknown";
        }
    }

    public class LibultraVersion
    {
        public byte[] Patch { get; set; } = new byte[2];
        public Version Version { get; set; }
        public string Revision { get; set; }

        public LibultraVersion() { }

        public LibultraVersion(byte[] value) : this(value, 0) { }

        public LibultraVersion(byte[] value, int offset)
        {
            Patch = new[] { value[offset], value[offset + 1] };
            // The version is stored as one decimal number (e.g. 20 = 2.0)
            Version = new Version(value[offset + 2] / 10, value[offset + 2] % 10);
            Revision = ShiftJis.GetString(value, offset + 3, 1);
        }

        public override string ToString()
        {
            return Version + Revision;
        }
    }

    public class RomHeader
    {
        public const int Length = 0x40;

        /// <summary>
        /// Should be 0x80371240 for official ROMs. This is NOT an indicator for endianness, but flags for the max read speed on the cartridge!
        /// </summary>
        public byte[] PI_BSD_DOM1_Configuration_Flags { get; set; } = new byte[4];

        /// <summary>Should be 0x0000000F except for a few selected ROMs.</summary>
        public uint RawClockRate { get; set; }

        /// <summary>
        /// Count register rate as libultra uses it: (RawClockRate AND 0xFFFFFFF0), 0 replaced by 62500000, times 0.75.
        /// The standard RawClockRate 0x0F gives 46875000. See https://n64brew.dev/wiki/ROM_Header
        /// </summary>
        public uint ClockRate
        {
            get
            {
                uint rate = RawClockRate & 0xFFFFFFF0;
                if (rate == 0)
                {
                    rate = 62500000; // libultra uses this default if the masked value is 0
                }
                // The Count register ticks every 2 CPU cycles and the CPU runs at 1.5x the given rate, hence * 0.75.
                // The masked rate is a multiple of 16, so this integer math is exact.
                return (uint)((ulong)rate * 3 / 4);
            }
        }

        public uint BootAddress { get; set; }
        public LibultraVersion LibultraVersion { get; set; } = new LibultraVersion();
        public ulong CheckCode { get; set; }
        public byte[] Unknown1 { get; set; } = new byte[8];
        public string GameName { get; set; }

        /// <summary>
        /// Reserved by Nintendo. The homebrew "Advanced ROM Header" uses 0x34-0x37 for controllers 1-4
        /// (only if the game ID is "ED", then Version is a save type bitfield).
        /// </summary>
        public byte[] HomebrewConfig { get; set; } = new byte[7];

        public GameCode GameCode { get; set; } = new GameCode();
        public byte Version { get; set; }

        public RomHeader() { }

        public RomHeader(byte[] value)
        {
            if (value == null || value.Length != Length)
            {
                throw new ArgumentException("Invalid length of the byte array: it must be 64 bytes long.", nameof(value));
            }
            PI_BSD_DOM1_Configuration_Flags = ByteArrays.Slice(value, 0x00, 4);
            RawClockRate = BigEndian.ReadUInt32(value, 0x04);
            BootAddress = BigEndian.ReadUInt32(value, 0x08);
            LibultraVersion = new LibultraVersion(value, 0x0c);
            CheckCode = BigEndian.ReadUInt64(value, 0x10);
            Unknown1 = ByteArrays.Slice(value, 0x18, 8);
            GameName = ShiftJis.GetFieldString(value, 0x20, 0x14);
            HomebrewConfig = ByteArrays.Slice(value, 0x34, 7);
            GameCode = new GameCode(value, 0x3b);
            Version = value[0x3f];
        }

        public override string ToString()
        {
            return GameCode + " - " + GameName;
        }

        /// <summary>Opens the ROM itself (once) and closes it again.</summary>
        public static RomHeader Read(string file)
        {
            using (FileStream stream = StreamUtil.OpenRead(file))
            {
                return Read(stream);
            }
        }

        public static RomHeader Read(FileInfo file)
        {
            return Read(file.FullName);
        }

        /// <summary>Borrows the stream: does not close, reopen or store it.</summary>
        public static RomHeader Read(Stream stream)
        {
            StreamUtil.AssertReadable(stream);
            byte[] buffer = new byte[Length];
            stream.Seek(0, SeekOrigin.Begin);
            if (StreamUtil.ReadBlock(stream, buffer, Length) < Length)
            {
                throw new EndOfStreamException("Unexpected end of file while reading the ROM header. The ROM may be truncated.");
            }
            // The first 4 bytes are PI timing flags, not a magic number, and other values are valid (e.g. on replica carts),
            // so they are not checked in general. Only the byte-swapped (v64) and word-swapped (n64) forms of the common
            // 0x80371240 are rejected: the rest of the header would be garbage.
            RomByteOrder order = GetByteOrder(buffer);
            if (order == RomByteOrder.ByteSwapped || order == RomByteOrder.WordSwapped)
            {
                throw new InvalidDataException("This ROM seems to be byte-swapped (v64) or word-swapped (n64). Convert it to big-endian (z64) first.");
            }
            return new RomHeader(buffer);
        }

        /// <summary>Opens the file itself (once) and closes it again.</summary>
        public static RomByteOrder GetByteOrder(string file)
        {
            using (FileStream stream = StreamUtil.OpenRead(file))
            {
                return GetByteOrder(stream);
            }
        }

        /// <summary>Borrows the stream: reads from the start and restores the position afterwards.</summary>
        public static RomByteOrder GetByteOrder(Stream stream)
        {
            StreamUtil.AssertReadable(stream);
            byte[] buffer = new byte[4];
            long position = stream.Position;
            int read;
            try
            {
                stream.Seek(0, SeekOrigin.Begin);
                read = StreamUtil.ReadBlock(stream, buffer, buffer.Length);
            }
            finally
            {
                stream.Seek(position, SeekOrigin.Begin);
            }
            return read < 4 ? RomByteOrder.Unknown : GetByteOrder(buffer);
        }

        /// <summary>Byte order by the first 4 bytes of a ROM.</summary>
        public static RomByteOrder GetByteOrder(byte[] buffer)
        {
            if (buffer == null || buffer.Length < 4) { return RomByteOrder.Unknown; }
            if (ByteArrays.StartsWith(buffer, 0, 0x80, 0x37, 0x12, 0x40)) { return RomByteOrder.BigEndian; }
            if (ByteArrays.StartsWith(buffer, 0, 0x37, 0x80, 0x40, 0x12)) { return RomByteOrder.ByteSwapped; }
            if (ByteArrays.StartsWith(buffer, 0, 0x40, 0x12, 0x37, 0x80)) { return RomByteOrder.WordSwapped; }
            return RomByteOrder.Unknown;
        }
    }
}
