using System;
using GCIE;

namespace GC
{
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
}
