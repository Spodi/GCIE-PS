using System;
using System.IO;
using GCIE;

namespace GC
{
    public class DiscHeader
    {
        public const int Length = 0x440;
        internal static readonly byte[] Magic = { 0xC2, 0x33, 0x9F, 0x3D };

        public GameCode GameCode { get; set; } = new GameCode();
        public string MakerCode { get; set; }
        public byte DiscID { get; set; }
        public byte Version { get; set; }
        public byte AudioStreaming { get; set; }
        public byte StreamBufferSize { get; set; }
        public byte[] Unknown1 { get; set; } = new byte[0x12]; // should be all 0
        public byte[] DVDMagic { get; set; } = new byte[0x4];  // 0xc2339f3d
        public string GameName { get; set; }
        public uint DebugMonitorOffset { get; set; }
        public uint DebugMonitorAddress { get; set; }
        public byte[] Unknown2 { get; set; } = new byte[0x18];
        public uint MainExecutableOffset { get; set; }
        public uint FSTOffset { get; set; }
        public uint FSTSize { get; set; }
        public uint FSTSizeMax { get; set; }
        public uint UserOffset { get; set; }
        public uint UserSize { get; set; }
        public byte[] Unknown3 { get; set; } = new byte[0x4];
        public byte[] Unknown4 { get; set; } = new byte[0x4];

        public DiscHeader() { }

        public DiscHeader(byte[] value)
        {
            if (value == null || value.Length != Length)
            {
                throw new ArgumentException("Invalid length of the byte array: it must be 1088 bytes long.", nameof(value));
            }
            GameCode = new GameCode(value, 0x0000);
            MakerCode = ShiftJis.GetString(value, 0x0004, 2);
            DiscID = value[0x0006];
            Version = value[0x0007];
            AudioStreaming = value[0x0008];
            StreamBufferSize = value[0x0009];
            Unknown1 = ByteArrays.Slice(value, 0x000a, 0x12);
            DVDMagic = ByteArrays.Slice(value, 0x001c, 4);
            GameName = ShiftJis.GetFieldString(value, 0x0020, 0x3e0);
            DebugMonitorOffset = BigEndian.ReadUInt32(value, 0x0400);
            DebugMonitorAddress = BigEndian.ReadUInt32(value, 0x0404);
            Unknown2 = ByteArrays.Slice(value, 0x0408, 0x18);
            MainExecutableOffset = BigEndian.ReadUInt32(value, 0x0420);
            FSTOffset = BigEndian.ReadUInt32(value, 0x0424);
            FSTSize = BigEndian.ReadUInt32(value, 0x0428);
            FSTSizeMax = BigEndian.ReadUInt32(value, 0x042C);
            UserOffset = BigEndian.ReadUInt32(value, 0x0430);
            UserSize = BigEndian.ReadUInt32(value, 0x0434);
            Unknown3 = ByteArrays.Slice(value, 0x0438, 4);
            Unknown4 = ByteArrays.Slice(value, 0x043c, 4);
        }

        public override string ToString()
        {
            return GameCode + " - " + GameName;
        }

        public static DiscHeader Read(string file)
        {
            using (FileStream stream = StreamUtil.OpenRead(file))
            {
                return Read(stream);
            }
        }

        public static DiscHeader Read(FileInfo file)
        {
            return Read(file.FullName);
        }

        /// <summary>Borrows the stream: does not close, reopen or store it.</summary>
        public static DiscHeader Read(Stream stream)
        {
            StreamUtil.AssertReadable(stream);
            byte[] buffer = new byte[Length];
            stream.Seek(0, SeekOrigin.Begin);
            if (StreamUtil.ReadBlock(stream, buffer, Length) < Length)
            {
                throw new EndOfStreamException("Unexpected end of file while reading the disc header. The image may be truncated.");
            }
            if (!ByteArrays.StartsWith(buffer, 0x1C, Magic))
            {
                throw new InvalidDataException("This doesn't seem to be a GameCube disc, or its endianness is wrong.");
            }
            return new DiscHeader(buffer);
        }
    }

    public class TGCHeader
    {
        public const int Length = 0x38;
        internal static readonly byte[] Magic = { 0xAE, 0x0F, 0x38, 0xA2 };

        /// <summary>Offset of this header in the image (0 for a standalone .tgc).</summary>
        public uint OwnOffset { get; set; }
        public byte[] TGCMagic { get; set; } = new byte[4];
        public byte[] Unknown1 { get; set; } = new byte[4];
        public uint HeaderSize { get; set; }
        public uint RelativeFSTOffset { get; set; }
        public uint FSTSize { get; set; }
        public uint FSTSizeMax { get; set; }
        public uint MainExecutableOffset { get; set; }
        public uint MainExecutableSize { get; set; }
        public uint FileAreaOffset { get; set; }
        public byte[] Unknown2 { get; set; } = new byte[4];
        public uint BannerOffset { get; set; }
        public uint BannerSize { get; set; }
        public uint VirtualFileAreaOffset { get; set; }

        /// <summary>Offset of the FST in the image.</summary>
        public uint FSTOffset => unchecked(OwnOffset + RelativeFSTOffset);

        /// <summary>Added to the file offsets of the FST to get the offsets in the image.</summary>
        public int TGCOffsetShift => unchecked((int)(FileAreaOffset - VirtualFileAreaOffset + OwnOffset));

        public TGCHeader() { }

        public TGCHeader(byte[] value)
        {
            if (value == null || value.Length < Length)
            {
                throw new ArgumentException("Invalid length of the byte array: it must be at least 56 bytes long.", nameof(value));
            }
            TGCMagic = ByteArrays.Slice(value, 0x0000, 4);
            Unknown1 = ByteArrays.Slice(value, 0x0004, 4);
            HeaderSize = BigEndian.ReadUInt32(value, 0x0008);
            RelativeFSTOffset = BigEndian.ReadUInt32(value, 0x0010);
            FSTSize = BigEndian.ReadUInt32(value, 0x0014);
            FSTSizeMax = BigEndian.ReadUInt32(value, 0x0018);
            MainExecutableOffset = BigEndian.ReadUInt32(value, 0x001c);
            MainExecutableSize = BigEndian.ReadUInt32(value, 0x0020);
            FileAreaOffset = BigEndian.ReadUInt32(value, 0x0024);
            Unknown2 = ByteArrays.Slice(value, 0x0028, 4);
            BannerOffset = BigEndian.ReadUInt32(value, 0x002c);
            BannerSize = BigEndian.ReadUInt32(value, 0x0030);
            VirtualFileAreaOffset = BigEndian.ReadUInt32(value, 0x0034);
        }

        public static TGCHeader Read(string file)
        {
            using (FileStream stream = StreamUtil.OpenRead(file))
            {
                return Read(stream, 0);
            }
        }

        public static TGCHeader Read(FileInfo file)
        {
            return Read(file.FullName);
        }

        public static TGCHeader Read(FileEntry entry)
        {
            using (FileStream stream = StreamUtil.OpenRead(entry.ImagePath))
            {
                return Read(stream, entry.FileOffset);
            }
        }

        /// <summary>Borrows the stream: does not close, reopen or store it.</summary>
        public static TGCHeader Read(Stream stream, uint fileOffset)
        {
            StreamUtil.AssertReadable(stream);
            byte[] buffer = new byte[Length];
            stream.Seek(fileOffset, SeekOrigin.Begin);
            if (StreamUtil.ReadBlock(stream, buffer, Length) < Length)
            {
                throw new EndOfStreamException("Unexpected end of image while reading the TGC header at offset " + fileOffset + ". The image may be truncated.");
            }
            if (!ByteArrays.StartsWith(buffer, 0, Magic))
            {
                throw new InvalidDataException("This doesn't seem to be a TGC file, or its endianness is wrong." + Environment.NewLine
                    + "If you are sure this is a valid file, it is probably missing a TGC header." + Environment.NewLine
                    + "Please report the name of the ROM this is from and its hash here: https://github.com/Spodi/GCIE-PS/issues ." + Environment.NewLine
                    + "Do NOT send or link the file/ROM!");
            }
            return new TGCHeader(buffer) { OwnOffset = fileOffset };
        }
    }
}
