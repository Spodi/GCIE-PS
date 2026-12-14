using System.IO;
using GCIE;

namespace GC
{
    public static class ImageFile
    {
        /// <summary>
        /// Detects the format of a file by the magic numbers at its start. The file extension is not used.
        /// Magic numbers as in Dolphin (Source/Core/DiscIO).
        /// </summary>
        public static ImageFormat GetFormat(string path)
        {
            using (FileStream stream = StreamUtil.OpenRead(path))
            {
                return GetFormat(stream);
            }
        }

        public static ImageFormat GetFormat(FileInfo file)
        {
            return GetFormat(file.FullName);
        }

        /// <summary>Borrows the stream: reads from the start and restores the position afterwards.</summary>
        public static ImageFormat GetFormat(Stream stream)
        {
            StreamUtil.AssertReadable(stream);
            byte[] buffer = new byte[0x20];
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
            if (read < 4)
            {
                return ImageFormat.Unknown;
            }

            // Container formats: magic number at offset 0
            if (ByteArrays.StartsWith(buffer, 0, 0xAE, 0x0F, 0x38, 0xA2)) { return ImageFormat.TGC; }
            if (ByteArrays.StartsWith(buffer, 0, 0x01, 0xC0, 0x0B, 0xB1)) { return ImageFormat.GCZ; }
            if (ByteArrays.StartsWith(buffer, 0, (byte)'C', (byte)'I', (byte)'S', (byte)'O')) { return ImageFormat.CISO; }
            if (ByteArrays.StartsWith(buffer, 0, (byte)'W', (byte)'I', (byte)'A', 0x01)) { return ImageFormat.WIA; }
            if (ByteArrays.StartsWith(buffer, 0, (byte)'R', (byte)'V', (byte)'Z', 0x01)) { return ImageFormat.RVZ; }
            if (read < 0x20)
            {
                return ImageFormat.Unknown;
            }

            // Plain GameCube disc image: magic number in the disc header
            if (ByteArrays.StartsWith(buffer, 0x1C, DiscHeader.Magic)) { return ImageFormat.GCM; }
            return ImageFormat.Unknown;
        }
    }
}
