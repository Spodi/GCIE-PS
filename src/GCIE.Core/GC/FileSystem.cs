using System;
using System.Collections.Generic;
using System.IO;
using GCIE;

namespace GC
{
    /// <summary>One raw FST entry (12 bytes). The meaning of the fields depends on the type of the entry.</summary>
    public class FSEntryRaw
    {
        public const int Length = 12;

        public byte DirectoryFlag { get; set; }
        public byte[] NameOffsetIntoStringTable { get; set; } = new byte[3];
        public byte[] FileOffset_ParentDirIndex { get; set; } = new byte[4];
        public byte[] Size_NextDirIndex_NumEntries { get; set; } = new byte[4];

        public FSEntryRaw() { }

        public FSEntryRaw(byte[] value)
        {
            if (value == null || value.Length != Length)
            {
                throw new ArgumentException("Invalid length of the byte array: it must be 12 bytes long.", nameof(value));
            }
            DirectoryFlag = value[0];
            NameOffsetIntoStringTable = ByteArrays.Slice(value, 1, 3);
            FileOffset_ParentDirIndex = ByteArrays.Slice(value, 4, 4);
            Size_NextDirIndex_NumEntries = ByteArrays.Slice(value, 8, 4);
        }
    }

    public abstract class FSEntry
    {
        /// <summary>Full path of the image this entry belongs to (null if it was read from a stream without a file name).</summary>
        public string ImagePath { get; internal set; }

        public FSEntryType Type
        {
            get => (FSEntryType)RawData.DirectoryFlag;
            set => RawData.DirectoryFlag = (byte)value;
        }

        public uint Index { get; set; }

        /// <summary>Path of the entry inside of its own file system (the disc or the TGC it is in), always ends with "/".</summary>
        public string RelativePath { get; set; }

        /// <summary>Path including the TGC the entry is in (if any).</summary>
        public string Path
        {
            get
            {
                FSEntry parentFile = GetParentFile();
                return parentFile != null ? parentFile.FullName + RelativePath : RelativePath;
            }
        }

        public uint NameOffsetIntoStringTable
        {
            get => BigEndian.ReadUInt24(RawData.NameOffsetIntoStringTable, 0);
            set => BigEndian.WriteUInt24(value, RawData.NameOffsetIntoStringTable, 0);
        }

        public string Name { get; set; }

        public abstract string FullName { get; }

        public virtual uint ParentDirIndex { get; set; }

        public FSEntryRaw RawData { get; set; } = new FSEntryRaw();

        // The TGC this entry is in (null for entries of a disc or of a standalone TGC).
        // A method instead of a property on purpose: as a property it would be a circular reference (the TGC contains this
        // entry in its Entries), and serializers like ConvertTo-Json would write the whole TGC again for every entry.
        private FSEntry parentFile;

        public FSEntry GetParentFile()
        {
            return parentFile;
        }

        internal void SetParentFile(FSEntry value)
        {
            parentFile = value;
        }

        public override string ToString()
        {
            return FullName;
        }

        /// <summary>Returns the entries and, recursively, the entries of every TGC among them (used by Disc and TGC).</summary>
        internal static FSEntry[] Flatten(IEnumerable<FSEntry> entries)
        {
            List<FSEntry> result = new List<FSEntry>();
            AddFlat(result, entries);
            return result.ToArray();
        }

        private static void AddFlat(List<FSEntry> result, IEnumerable<FSEntry> entries)
        {
            foreach (FSEntry entry in entries)
            {
                result.Add(entry);
                if (entry is TGC tgc && tgc.Entries != null)
                {
                    AddFlat(result, tgc.Entries);
                }
            }
        }

        // --- Owning overloads: open the image once, read everything, close it again ---

        public static FSEntry[] Read(string file)
        {
            using (FileStream stream = StreamUtil.OpenRead(file))
            {
                return Read(stream);
            }
        }

        public static FSEntry[] Read(FileInfo file)
        {
            return Read(file.FullName);
        }

        // --- Borrowing overloads: the stream stays open and is never closed here ---

        public static FSEntry[] Read(Stream stream)
        {
            DiscHeader header = DiscHeader.Read(stream);
            return Read(stream, header.FSTOffset, header.FSTSize, 0, null, true);
        }

        /// <param name="readTGC">
        /// true: every *.tgc file is read as an embedded image and returned as TGC (its entries are reachable via GetAllEntries()).
        /// false: *.tgc files stay plain FileEntry objects, their file system is not read.
        /// </param>
        public static FSEntry[] Read(Stream stream, DiscHeader header, bool readTGC = true)
        {
            return Read(stream, header.FSTOffset, header.FSTSize, 0, null, readTGC);
        }

        public static FSEntry[] Read(Stream stream, TGCHeader header, bool readTGC = true)
        {
            return Read(stream, header.FSTOffset, header.FSTSize, header.TGCOffsetShift, null, readTGC);
        }

        public static FSEntry[] Read(Stream stream, TGCHeader header, FSEntry parentFile, bool readTGC = true)
        {
            return Read(stream, header.FSTOffset, header.FSTSize, header.TGCOffsetShift, parentFile, readTGC);
        }

        public static FSEntry[] Read(Stream stream, uint fstOffset, uint fstSize, int tgcOffsetShift, FSEntry parentFile, bool readTGC)
        {
            StreamUtil.AssertReadable(stream);
            string image = StreamUtil.GetPath(stream);

            byte[] buffer = new byte[FSEntryRaw.Length];
            stream.Seek(fstOffset, SeekOrigin.Begin);
            if (StreamUtil.ReadBlock(stream, buffer, FSEntryRaw.Length) < FSEntryRaw.Length)
            {
                throw new EndOfStreamException("Unexpected end of file while reading the file system table. The image may be truncated.");
            }
            uint entryCount = new RootEntry(buffer).EntryCount;
            // The entry table (12 bytes per entry, root included) has to fit into the FST. Checking this first
            // avoids reading garbage for a corrupt entry count.
            if (entryCount < 1 || (long)entryCount * FSEntryRaw.Length > fstSize)
            {
                throw new InvalidDataException("Invalid FST: " + entryCount + " entries do not fit into the FST size of " + fstSize + " bytes.");
            }

            List<FSEntry> entries = new List<FSEntry>((int)entryCount - 1);
            // Directories that are still open: index and index of the first entry after them
            Stack<KeyValuePair<uint, uint>> dirStack = new Stack<KeyValuePair<uint, uint>>();
            for (uint i = 1; i < entryCount; i++)
            {
                if (StreamUtil.ReadBlock(stream, buffer, FSEntryRaw.Length) != FSEntryRaw.Length)
                {
                    throw new EndOfStreamException("Unexpected end of file while reading the file system table.");
                }
                while (dirStack.Count > 0 && i >= dirStack.Peek().Value)
                {
                    dirStack.Pop();
                }

                byte flag = buffer[0];
                if (flag > 1)
                {
                    throw new InvalidDataException("Invalid FST: entry " + i + " has an unknown type flag (" + flag + ").");
                }
                FSEntry entry;
                if (flag == (byte)FSEntryType.Directory)
                {
                    DirectoryEntry dir = new DirectoryEntry(buffer);
                    dirStack.Push(new KeyValuePair<uint, uint>(i, dir.NextDirIndex));
                    entry = dir;
                }
                else
                {
                    entry = new FileEntry(buffer)
                    {
                        ParentDirIndex = dirStack.Count > 0 ? dirStack.Peek().Key : 0,
                        TGCOffsetShift = tgcOffsetShift,
                    };
                }
                entry.Index = i;
                entry.SetParentFile(parentFile);
                entry.ImagePath = image;
                entries.Add(entry);
            }

            long entryTableSize = stream.Position - fstOffset;
            int stringTableSize = (int)Math.Max(0, Math.Min(fstSize - entryTableSize, stream.Length - stream.Position));
            byte[] stringTable = new byte[stringTableSize];
            StreamUtil.ReadBlock(stream, stringTable, stringTable.Length);

            // One pass: name from the string table, path, and (optionally) reading the TGC.
            // The FST is in index order and a directory always comes before its children, so the path of the parent
            // is already known when its children are processed. That keeps the entries in index order.
            Dictionary<uint, string> dirPath = new Dictionary<uint, string> { { 0, "/" } };
            for (int n = 0; n < entries.Count; n++)
            {
                FSEntry entry = entries[n];
                int start = (int)entry.NameOffsetIntoStringTable;
                if (start > stringTable.Length)
                {
                    throw new InvalidDataException("Invalid FST: the name of entry " + entry.Index + " points outside of the string table.");
                }
                int end = Array.IndexOf(stringTable, (byte)0, start);
                if (end < 0)
                {
                    end = stringTable.Length; // unterminated name: take everything up to the end
                }
                entry.Name = ShiftJis.GetString(stringTable, start, end - start);

                if (!dirPath.TryGetValue(entry.ParentDirIndex, out string relativePath))
                {
                    throw new InvalidDataException("Invalid FST: the parent directory of entry " + entry.Index + " does not come before it.");
                }
                entry.RelativePath = relativePath;
                if (entry is DirectoryEntry)
                {
                    dirPath[entry.Index] = relativePath + entry.Name + "/";
                }

                // Read the TGC. The stream is still open here, so it is simply handed down (no reopening).
                if (readTGC && entry is FileEntry file && entry.Name.EndsWith(".tgc", StringComparison.OrdinalIgnoreCase))
                {
                    try
                    {
                        entries[n] = new TGC(stream, file);
                    }
                    catch (Exception e)
                    {
                        // A .tgc that can't be read stays a plain file. The reason is kept for the caller.
                        file.LoadError = Errors.GetInnerMessage(e);
                    }
                }
            }
            return entries.ToArray();
        }
    }

    public class RootEntry : FSEntry
    {
        public RootEntry() { }

        public RootEntry(byte[] value)
        {
            RawData = new FSEntryRaw(value);
        }

        public uint EntryCount
        {
            get => BigEndian.ReadUInt32(RawData.Size_NextDirIndex_NumEntries, 0);
            set => BigEndian.WriteUInt32(value, RawData.Size_NextDirIndex_NumEntries, 0);
        }

        public override string FullName => "/";
    }

    public class DirectoryEntry : FSEntry
    {
        public DirectoryEntry() { }

        public DirectoryEntry(byte[] value)
        {
            RawData = new FSEntryRaw(value);
        }

        public override uint ParentDirIndex
        {
            get => BigEndian.ReadUInt32(RawData.FileOffset_ParentDirIndex, 0);
            set => BigEndian.WriteUInt32(value, RawData.FileOffset_ParentDirIndex, 0);
        }

        public uint NextDirIndex
        {
            get => BigEndian.ReadUInt32(RawData.Size_NextDirIndex_NumEntries, 0);
            set => BigEndian.WriteUInt32(value, RawData.Size_NextDirIndex_NumEntries, 0);
        }

        public override string FullName => Path + Name + "/";
    }

    public class FileEntry : FSEntry
    {
        public FileEntry() { }

        public FileEntry(byte[] value)
        {
            RawData = new FSEntryRaw(value);
        }

        /// <summary>Offset of the file in the image (the offset stored in the FST plus TGCOffsetShift).</summary>
        public uint FileOffset
        {
            get => unchecked((uint)(BigEndian.ReadUInt32(RawData.FileOffset_ParentDirIndex, 0) + TGCOffsetShift));
            set => BigEndian.WriteUInt32(unchecked((uint)(value - TGCOffsetShift)), RawData.FileOffset_ParentDirIndex, 0);
        }

        public int TGCOffsetShift { get; set; }

        public uint Size
        {
            get => BigEndian.ReadUInt32(RawData.Size_NextDirIndex_NumEntries, 0);
            set => BigEndian.WriteUInt32(value, RawData.Size_NextDirIndex_NumEntries, 0);
        }

        /// <summary>Why a .tgc could not be read as TGC (it is a plain file then), otherwise null.</summary>
        public string LoadError { get; set; }

        public override string FullName => Path + Name;

        /// <summary>Opens the image itself (once) for this file.</summary>
        public FileInfo WriteFile(string fileOut, bool force = false)
        {
            if (!StreamUtil.HasPath(ImagePath))
            {
                throw new InvalidOperationException("The path of the image is unknown (\"" + ImagePath + "\"). This happens if the entries were read from a stream without a file name. Use the overload that takes an open stream.");
            }
            using (FileStream stream = StreamUtil.OpenRead(ImagePath))
            {
                return WriteFile(stream, fileOut, force);
            }
        }

        /// <summary>
        /// Borrows an already open stream of the image (useful to extract many files with a single open).
        /// The data is written to "&lt;fileOut&gt;.part" first and only moved over the target when it is complete.
        /// Relative paths are resolved against the current directory.
        /// </summary>
        public FileInfo WriteFile(Stream stream, string fileOut, bool force = false)
        {
            StreamUtil.AssertReadable(stream);
            // Only comparable if both sides know a real path
            string streamPath = StreamUtil.GetPath(stream);
            if (streamPath != null && StreamUtil.HasPath(ImagePath)
                && !string.Equals(System.IO.Path.GetFullPath(streamPath), System.IO.Path.GetFullPath(ImagePath), StringComparison.OrdinalIgnoreCase))
            {
                throw new ArgumentException("The stream belongs to \"" + streamPath + "\", but \"" + FullName + "\" is stored in \"" + ImagePath + "\".", nameof(stream));
            }

            string fullPath = System.IO.Path.GetFullPath(fileOut);
            string tmpPath = fullPath + ".part";

            if (!force && File.Exists(fullPath))
            {
                throw new FileAlreadyExistsException(fullPath);
            }

            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(fullPath));

            bool success = false;
            try
            {
                using (FileStream write = new FileStream(tmpPath, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    byte[] buffer = new byte[131072];
                    long remaining = Size;
                    stream.Seek(FileOffset, SeekOrigin.Begin);
                    while (remaining > 0)
                    {
                        int n = stream.Read(buffer, 0, (int)Math.Min(buffer.Length, remaining));
                        if (n <= 0)
                        {
                            throw new EndOfStreamException("Unexpected end of image while reading \"" + FullName + "\". The image may be truncated.");
                        }
                        write.Write(buffer, 0, n);
                        remaining -= n;
                    }
                }

                if (File.Exists(fullPath))
                {
                    // Delete and move instead of File.Replace: Replace copies metadata (creation time, permissions, streams, ...)
                    // of the old file to the new one, which can fail. An extracted file should look the same as on the first extraction.
                    File.Delete(fullPath);
                }
                File.Move(tmpPath, fullPath);
                success = true;
            }
            finally
            {
                if (!success)
                {
                    try { File.Delete(tmpPath); }
                    catch (Exception) { /* nothing left to do */ }
                }
            }
            return new FileInfo(fullPath);
        }
    }

    public class TGC : FileEntry
    {
        public TGCHeader Header { get; set; }
        public FSEntry[] Entries { get; set; }

        // --- A standalone .tgc file: opens it once ---
        // readTGC: like for Disc, whether .tgc files inside of it are read, too.

        public TGC(string file, bool readTGC = true)
        {
            using (FileStream stream = StreamUtil.OpenRead(file))
            {
                InitStandalone(stream, readTGC);
            }
        }

        public TGC(FileInfo file, bool readTGC = true) : this(file.FullName, readTGC) { }

        // --- A standalone .tgc file that is already open: the stream is borrowed, the caller closes it ---

        public TGC(Stream stream, bool readTGC = true)
        {
            InitStandalone(stream, readTGC);
        }

        // --- A .tgc entry of an image that is already open: the stream is borrowed (used while reading the FST) ---

        public TGC(Stream stream, FileEntry entry)
        {
            InitFromEntry(stream, entry);
        }

        // --- A .tgc entry of an image that is not open: opens it once ---

        public TGC(FileEntry entry)
        {
            using (FileStream stream = StreamUtil.OpenRead(entry.ImagePath))
            {
                InitFromEntry(stream, entry);
            }
        }

        private void InitStandalone(Stream stream, bool readTGC)
        {
            StreamUtil.AssertReadable(stream);
            ImagePath = StreamUtil.GetPath(stream);
            // A standalone .tgc is its own "image": the file starts at offset 0 and is as big as the file
            Name = ImagePath != null ? System.IO.Path.GetFileName(ImagePath) : null;
            Size = (uint)Math.Min(stream.Length, uint.MaxValue);
            Header = TGCHeader.Read(stream, 0);
            Entries = Read(stream, Header, readTGC);
        }

        private void InitFromEntry(Stream stream, FileEntry entry)
        {
            StreamUtil.AssertReadable(stream);
            Header = TGCHeader.Read(stream, entry.FileOffset);
            // Copy exactly the stored fields (everything else, like Size or FileOffset, is derived from RawData).
            ImagePath = entry.ImagePath;
            Index = entry.Index;
            RelativePath = entry.RelativePath;
            Name = entry.Name;
            ParentDirIndex = entry.ParentDirIndex;
            RawData = entry.RawData;
            TGCOffsetShift = entry.TGCOffsetShift;
            LoadError = entry.LoadError;
            SetParentFile(entry.GetParentFile());
            // this, not entry: the entries of this TGC belong to this object, not to the FileEntry it was created from.
            Entries = Read(stream, Header, this);
        }

        public FSEntry[] GetAllEntries()
        {
            return Flatten(Entries);
        }
    }

    public class Disc
    {
        public DiscHeader Header { get; set; }
        public FSEntry[] Entries { get; set; }

        // readTGC: see FSEntry.Read.

        /// <summary>Opens the image once and closes it again.</summary>
        public Disc(string file, bool readTGC = true)
        {
            using (FileStream stream = StreamUtil.OpenRead(file))
            {
                Init(stream, readTGC);
            }
        }

        public Disc(FileInfo file, bool readTGC = true) : this(file.FullName, readTGC) { }

        /// <summary>Borrows the stream, the caller closes it. The entries only remember the path, not the stream.</summary>
        public Disc(Stream stream, bool readTGC = true)
        {
            Init(stream, readTGC);
        }

        private void Init(Stream stream, bool readTGC)
        {
            StreamUtil.AssertReadable(stream);
            Header = DiscHeader.Read(stream);
            Entries = FSEntry.Read(stream, Header, readTGC);
        }

        public override string ToString()
        {
            return Header.ToString();
        }

        public FSEntry[] GetAllEntries()
        {
            return FSEntry.Flatten(Entries);
        }
    }
}
