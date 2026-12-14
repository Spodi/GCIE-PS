using System.IO;

namespace GC
{
    /// <summary>SystemIDs are very incomplete, so they aren't really used (GameCode.SystemID is a plain string).</summary>
    public enum SystemID
    {
        GameCube = 0x47,    // G
        Promotional = 0x44, // D
        GBAPlayer = 0x55,   // U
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

    /// <summary>Type of an FST entry, as stored in its directory flag.</summary>
    public enum FSEntryType
    {
        File = 0,
        Directory = 1,
    }

    /// <summary>
    /// File formats that ImageFile.GetFormat() can tell apart. Only GCM and TGC can be read by this library.
    /// The compressed formats are recognized to be able to give a helpful error message, as they can contain GameCube discs.
    /// Wii-only formats (plain Wii discs, WBFS) are not recognized on purpose and return Unknown.
    /// </summary>
    public enum ImageFormat
    {
        Unknown, // none of the formats below (or the file is too short)
        GCM,     // uncompressed GameCube disc image (iso / gcm)
        TGC,     // standalone TGC file
        GCZ,     // Dolphin's compressed format
        CISO,    // compact ISO
        WIA,     // Wii ISO Archive (despite its name it can contain GameCube discs, too)
        RVZ,     // Dolphin's variant of WIA
    }

    /// <summary>Thrown by FileEntry.WriteFile() if the target exists and force is not set.</summary>
    public class FileAlreadyExistsException : IOException
    {
        public string File { get; }

        public FileAlreadyExistsException() : base("File already exists.") { }

        public FileAlreadyExistsException(string file) : base("\"" + file + "\" already exists.")
        {
            File = file;
        }
    }
}
