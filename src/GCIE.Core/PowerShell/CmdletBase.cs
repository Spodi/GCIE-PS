using System;
using System.Collections.Generic;
using System.IO;
using System.Management.Automation;

namespace GCIE.PowerShell
{
    /// <summary>Passes the messages of the library to the PowerShell streams of a cmdlet (only valid on the pipeline thread).</summary>
    internal sealed class CmdletLog : ILog
    {
        private readonly Cmdlet cmdlet;

        public CmdletLog(Cmdlet cmdlet)
        {
            this.cmdlet = cmdlet;
        }

        // Normal information of the library (e.g. "Updating the lists ...") would only be noise in a pipeline
        public void Info(string message) { cmdlet.WriteVerbose(message); }
        public void Verbose(string message) { cmdlet.WriteVerbose(message); }
        public void Warning(string message) { cmdlet.WriteWarning(message); }

        public void Error(string message)
        {
            cmdlet.WriteError(new ErrorRecord(new InvalidOperationException(message), "GCIE.Error", ErrorCategory.NotSpecified, null));
        }
    }

    /// <summary>
    /// Base of the cmdlets that take files: -Path (with wildcards) or -LiteralPath, also from the pipeline (strings, or
    /// objects with a PSPath or FullName property, e.g. from Get-ChildItem). Paths are resolved like in PowerShell: relative
    /// to the current PowerShell location, not to the working directory of the process.
    /// </summary>
    public abstract class PathCmdlet : PSCmdlet
    {
        [Parameter(Mandatory = true, Position = 0, ValueFromPipeline = true, ParameterSetName = "Path")]
        [SupportsWildcards]
        [ValidateNotNullOrEmpty]
        public string[] Path { get; set; }

        [Parameter(Mandatory = true, ValueFromPipelineByPropertyName = true, ParameterSetName = "LiteralPath")]
        [Alias("PSPath", "LP", "FullName")]
        [ValidateNotNullOrEmpty]
        public string[] LiteralPath { get; set; }

        private CmdletLog log;

        internal CmdletLog Log => log ?? (log = new CmdletLog(this));

        protected override void ProcessRecord()
        {
            foreach (string file in ResolvePaths())
            {
                try
                {
                    ProcessFile(file);
                }
                catch (PipelineStoppedException)
                {
                    throw;
                }
                catch (Exception e)
                {
                    WriteError(new ErrorRecord(e, "GCIE." + GetType().Name, ErrorCategory.ReadError, file));
                }
            }
        }

        /// <summary>Handles one resolved file system path.</summary>
        protected abstract void ProcessFile(string path);

        private List<string> ResolvePaths()
        {
            List<string> result = new List<string>();
            if (ParameterSetName == "LiteralPath")
            {
                foreach (string path in LiteralPath)
                {
                    string resolved = GetUnresolvedProviderPathFromPSPath(path);
                    if (File.Exists(resolved))
                    {
                        result.Add(resolved);
                    }
                    else
                    {
                        WriteError(new ErrorRecord(new FileNotFoundException("File \"" + path + "\" not found.", resolved),
                            "GCIE.FileNotFound", ErrorCategory.ObjectNotFound, path));
                    }
                }
                return result;
            }
            foreach (string path in Path)
            {
                try
                {
                    foreach (string resolved in GetResolvedProviderPathFromPSPath(path, out ProviderInfo provider))
                    {
                        if (provider.Name != "FileSystem")
                        {
                            WriteError(new ErrorRecord(new ArgumentException("\"" + path + "\" is not a path in the file system."),
                                "GCIE.NotFileSystem", ErrorCategory.InvalidArgument, path));
                            break;
                        }
                        if (Directory.Exists(resolved))
                        {
                            continue; // Wildcards can match folders, too
                        }
                        result.Add(resolved);
                    }
                }
                catch (ItemNotFoundException e)
                {
                    WriteError(new ErrorRecord(e, "GCIE.FileNotFound", ErrorCategory.ObjectNotFound, path));
                }
            }
            return result;
        }

        /// <summary>Resolves a destination folder like PowerShell does (relative to the current location, may not exist yet).</summary>
        protected string ResolveDestination(string destination)
        {
            return GetUnresolvedProviderPathFromPSPath(string.IsNullOrEmpty(destination) ? "." : destination);
        }
    }

    internal static class ImageReader
    {
        /// <summary>
        /// Reads a GameCube image or TGC file with all its entries (TGC files are always read, also nested ones).
        /// Warns about TGC files that could not be read.
        /// </summary>
        public static object Read(string path, ILog log, out GC.FSEntry[] entries)
        {
            object image;
            GC.ImageFormat format = GC.ImageFile.GetFormat(path);
            switch (format)
            {
                case GC.ImageFormat.GCM:
                    GC.Disc disc = new GC.Disc(path, true);
                    entries = disc.GetAllEntries();
                    image = disc;
                    break;
                case GC.ImageFormat.TGC:
                    GC.TGC tgc = new GC.TGC(path, true);
                    entries = tgc.GetAllEntries();
                    image = tgc;
                    break;
                case GC.ImageFormat.Unknown:
                    throw new InvalidDataException("\"" + System.IO.Path.GetFileName(path) + "\" is neither a GameCube disc image (iso / gcm) nor a TGC file.");
                default:
                    throw new NotSupportedException(format + " images are not supported. Please convert the image to ISO with Dolphin first.");
            }
            foreach (GC.FSEntry entry in entries)
            {
                if (entry is GC.FileEntry file && file.LoadError != null)
                {
                    log.Warning("Could not read \"" + file.FullName + "\" as TGC, it is treated as a normal file: " + file.LoadError);
                }
            }
            return image;
        }
    }
}
