using System;
using System.IO;
using System.Linq;
using System.Management.Automation;
using GC;

namespace GCIE.PowerShell
{
    /// <summary>Reads a GameCube disc image or a standalone TGC file: header and file system.</summary>
    [Cmdlet(VerbsCommon.Get, "GCImage", DefaultParameterSetName = "Path")]
    [OutputType(typeof(Disc), typeof(TGC))]
    public sealed class GetGCImageCommand : PathCmdlet
    {
        protected override void ProcessFile(string path)
        {
            WriteObject(ImageReader.Read(path, Log, out _));
        }
    }

    /// <summary>
    /// Lists the files of a GameCube disc image or a standalone TGC file, including TGC files and their contents (also nested ones).
    /// </summary>
    [Cmdlet(VerbsCommon.Get, "GCFile", DefaultParameterSetName = "Path")]
    [OutputType(typeof(FileEntry))]
    public sealed class GetGCFileCommand : PathCmdlet
    {
        /// <summary>Wildcard pattern for the full path in the image (e.g. "*.thp" or "/tgc/*"). Case is ignored.</summary>
        [Parameter(Position = 1)]
        [SupportsWildcards]
        public string Filter { get; set; }

        protected override void ProcessFile(string path)
        {
            WildcardPattern pattern = string.IsNullOrEmpty(Filter) ? null : new WildcardPattern(Filter, WildcardOptions.IgnoreCase | WildcardOptions.CultureInvariant);
            ImageReader.Read(path, Log, out FSEntry[] entries);
            foreach (FileEntry file in entries.OfType<FileEntry>())
            {
                if (pattern == null || pattern.IsMatch(file.FullName))
                {
                    WriteObject(file);
                }
            }
        }
    }

    /// <summary>
    /// Extracts files (from Get-GCFile) below a destination folder. The folder structure of the image is rebuilt, files
    /// inside a TGC file go into a folder named like the TGC file, and ROMs get the extension of their byte order (like GCIE -Extract).
    /// A TGC file that is passed in is written as a file.
    /// </summary>
    [Cmdlet(VerbsData.Export, "GCFile", SupportsShouldProcess = true)]
    [OutputType(typeof(FileInfo))]
    public sealed class ExportGCFileCommand : PSCmdlet, IDisposable
    {
        [Parameter(Mandatory = true, Position = 0, ValueFromPipeline = true)]
        public FileEntry[] InputObject { get; set; }

        /// <summary>Output folder. Default: the current location.</summary>
        [Parameter(Position = 1)]
        public string Destination { get; set; }

        /// <summary>Overwrites existing files. Folders are never overwritten.</summary>
        [Parameter]
        public SwitchParameter Force { get; set; }

        /// <summary>Returns the written files.</summary>
        [Parameter]
        public SwitchParameter PassThru { get; set; }

        private FileExporter exporter;

        protected override void BeginProcessing()
        {
            exporter = new FileExporter(GetUnresolvedProviderPathFromPSPath(string.IsNullOrEmpty(Destination) ? "." : Destination), Force, new CmdletLog(this));
        }

        protected override void ProcessRecord()
        {
            foreach (FileEntry entry in InputObject)
            {
                try
                {
                    string relative = exporter.GetTargetPath(entry);
                    if (!ShouldProcess(entry.FullName, "Extract to \"" + System.IO.Path.Combine(exporter.Destination, relative) + "\""))
                    {
                        continue;
                    }
                    FileInfo written = exporter.Export(entry, relative);
                    if (written != null && PassThru)
                    {
                        WriteObject(written);
                    }
                }
                catch (PipelineStoppedException)
                {
                    throw;
                }
                catch (Exception e)
                {
                    WriteError(new ErrorRecord(e, "GCIE.ExportFailed", ErrorCategory.WriteError, entry));
                }
            }
        }

        protected override void EndProcessing()
        {
            Dispose();
        }

        public void Dispose()
        {
            exporter?.Dispose();
        }
    }

    /// <summary>
    /// Extracts the N64 ROMs that GameCube releases contain (Ocarina of Time, Master Quest, Majora's Mask) and names them
    /// by game and region, like GCIE does by default. Returns the written files, so they can be piped to Test-N64Rom.
    /// </summary>
    [Cmdlet(VerbsData.Export, "GCN64Rom", DefaultParameterSetName = "Path", SupportsShouldProcess = true)]
    [OutputType(typeof(FileInfo))]
    public sealed class ExportGCN64RomCommand : PathCmdlet, IDisposable
    {
        /// <summary>Output folder. Default: the current location.</summary>
        [Parameter(Position = 1)]
        public string Destination { get; set; }

        /// <summary>Overwrites existing files.</summary>
        [Parameter]
        public SwitchParameter Force { get; set; }

        private FileExporter exporter;

        protected override void BeginProcessing()
        {
            exporter = new FileExporter(ResolveDestination(Destination), Force, Log);
        }

        protected override void ProcessFile(string path)
        {
            ImageReader.Read(path, Log, out FSEntry[] entries);
            bool found = false;
            foreach (FileEntry entry in entries.OfType<FileEntry>())
            {
                string name = KnownRoms.GetOutputName(entry.Name);
                if (name == null)
                {
                    continue;
                }
                found = true;
                name = exporter.GetTargetPath(entry, name);
                if (!ShouldProcess(entry.FullName, "Extract to \"" + System.IO.Path.Combine(exporter.Destination, name) + "\""))
                {
                    continue;
                }
                FileInfo written = exporter.Export(entry, name);
                if (written != null)
                {
                    WriteObject(written);
                }
            }
            if (!found)
            {
                WriteError(new ErrorRecord(new InvalidDataException("Could not find any supported OoT, MQ or MM ROM in \"" + System.IO.Path.GetFileName(path) + "\"."),
                    "GCIE.NoRomFound", ErrorCategory.ObjectNotFound, path));
            }
        }

        protected override void EndProcessing()
        {
            Dispose();
        }

        public void Dispose()
        {
            exporter?.Dispose();
        }
    }

    /// <summary>Reads the header of an N64 ROM (big-endian z64 byte order).</summary>
    [Cmdlet(VerbsCommon.Get, "N64RomHeader", DefaultParameterSetName = "Path")]
    [OutputType(typeof(N64.RomHeader))]
    public sealed class GetN64RomHeaderCommand : PathCmdlet
    {
        protected override void ProcessFile(string path)
        {
            WriteObject(N64.RomHeader.Read(path));
        }
    }

    /// <summary>
    /// Verifies N64 ROMs against the lists of supported ROMs (by default those of Ship of Harkinian and 2 Ship 2 Harkinian).
    /// The lists are downloaded from GitHub and cached for an hour (see Update-N64RomList).
    /// </summary>
    [Cmdlet(VerbsDiagnostic.Test, "N64Rom", DefaultParameterSetName = "Path")]
    [OutputType(typeof(RomCheckResult))]
    public sealed class TestN64RomCommand : PathCmdlet
    {
        /// <summary>Uses only the cached lists, regardless of their age, and does not contact GitHub.</summary>
        [Parameter]
        public SwitchParameter NoUpdate { get; set; }

        private HashList hashes;

        protected override void ProcessFile(string path)
        {
            if (hashes == null)
            {
                hashes = new HashList(AppPaths.CacheDirectory, Log);
                hashes.Load(NoUpdate);
            }
            RomCheckResult result = hashes.Check(path, out _);
            if (result != null)
            {
                WriteObject(result);
            }
        }
    }

    /// <summary>Updates the cached lists of supported ROMs from GitHub.</summary>
    [Cmdlet(VerbsData.Update, "N64RomList")]
    public sealed class UpdateN64RomListCommand : PSCmdlet
    {
        protected override void EndProcessing()
        {
            HashList hashes = new HashList(AppPaths.CacheDirectory, new CmdletLog(this));
            if (!hashes.Load(false))
            {
                WriteError(new ErrorRecord(new InvalidOperationException("No list of supported ROMs is available, neither an updated nor a cached one."),
                    "GCIE.NoList", ErrorCategory.ResourceUnavailable, null));
            }
        }
    }
}
