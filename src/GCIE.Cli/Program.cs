using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using GC;

namespace GCIE.Cli
{
    /// <summary>
    /// GameCube Image Extractor. Port of GCIE-PS.ps1 and validateHMHash.ps1, see README.md for the parameters and exit codes.
    /// </summary>
    internal static class Program
    {
        private const string Usage =
@"GameCube Image Extractor

Extracts or lists files from uncompressed GameCube images (gcm/iso) and standalone .tgc files,
and verifies N64 ROMs against the lists of supported ROMs of the Harbour Masters ports.
Each file is handled by its content: from images the supported OoT, MQ and MM ROMs are extracted
and verified, N64 ROMs are verified. With - as file, the paths are read from stdin, one per line.
-LiteralExtract takes full paths in the image (as listed by -ListFiles). With -, they are read from stdin:
one per line, or the JSON / JSON Lines output of -ListFiles.

Usage:
  GCIE [-FileIn] <file> [<file> ...] [-NoPause] [-NoUpdate] [-JsonLines] [-Force] [-Destination <folder>] [-Verbose]
  GCIE [-FileIn] <file> -ListFiles <Text|Json|JsonLines> [-Force] [-Destination <folder>]
  GCIE [-FileIn] <file> -Extract <regex> [-NoPause] [-NoUpdate] [-JsonLines] [-TGCAsFile] [-Force] [-Destination <folder>] [-Verbose]
  GCIE [-FileIn] <file> -LiteralExtract <path> [<path> ...] [-NoPause] [-NoUpdate] [-JsonLines] [-Force] [-Destination <folder>] [-Verbose]
  GCIE -UpdateHashes [-Verbose]

Exit codes: 0 = no errors, 1 = no file could be processed, 2 = errors, but at least one file was processed.";

        // Without a known first-bytes pattern a file still counts as N64 ROM if it has one of these extensions
        private static readonly string[] RomExtensions = { ".z64", ".v64", ".n64" };

        private static readonly ConsoleLog Log = new ConsoleLog();

        private static List<string> files;
        private static string extract;
        private static List<string> literalExtract;
        private static string listFiles;
        private static bool noPause;
        private static bool noUpdate;
        private static bool updateHashes;
        private static bool tgcAsFile;
        private static bool force;
        private static bool jsonLines;
        private static string destination;

        // State of the image that is processed at the moment
        private static bool imageError;
        private static bool imageWritten;

        // Writes the files below the output folder (one per run, so each blocking file is only reported once)
        private static FileExporter exporter;
        private static HashCheck hashCheck;

        private static int Main(string[] args)
        {
            ConsoleUtil.RegisterEncodings();
            if (!ParseArguments(args))
            {
                return 1;
            }
            Log.InfoToStdErr = listFiles == "JsonLines" || jsonLines;

            int exitCode;
            try
            {
                int stdinIndex = files.IndexOf(StdinName);
                if (stdinIndex >= 0)
                {
                    // "-" stands for the paths from stdin, at its position among the other files
                    List<string> fromStdin = ConsoleUtil.ReadInputPaths();
                    files.RemoveAt(stdinIndex);
                    files.InsertRange(stdinIndex, fromStdin);
                    if (files.Count == 0)
                    {
                        Log.Error("No files given: the standard input contains no paths.");
                        return 1;
                    }
                    if ((extract != null || literalExtract != null || listFiles != null) && files.Count > 1)
                    {
                        Log.Error("-Extract, -LiteralExtract and -ListFiles only accept a single file.");
                        return 1;
                    }
                }
                int literalStdinIndex = literalExtract?.IndexOf(StdinName) ?? -1;
                if (literalStdinIndex >= 0)
                {
                    List<string> fromStdin;
                    try
                    {
                        fromStdin = ReadImagePathList(ConsoleUtil.ReadInputText());
                    }
                    catch (FormatException e)
                    {
                        Log.Error("Could not read the paths for -LiteralExtract from standard input: " + e.Message);
                        return 1;
                    }
                    literalExtract.RemoveAt(literalStdinIndex);
                    literalExtract.InsertRange(literalStdinIndex, fromStdin);
                    if (literalExtract.Count == 0)
                    {
                        Log.Error("No paths given for -LiteralExtract: the standard input contains none.");
                        return 1;
                    }
                }
                exitCode = updateHashes ? UpdateHashes() : ProcessFiles();
            }
            catch (Exception e)
            {
                // Unexpected error (the expected ones are handled where they happen). Reported like the others, so the
                // pause still works instead of the program crashing.
                Log.Error("Unexpected error: " + Errors.GetInnerMessage(e));
                Log.Verbose(e.ToString());
                exitCode = 1;
            }
            // Always pause (also after errors), otherwise the console window that was opened by drag and drop closes
            // before the messages can be read. Never in list mode (its output may be piped), and only if there is a console
            // to answer (not if the paths came from stdin).
            if (!noPause && listFiles == null && !updateHashes)
            {
                ConsoleUtil.Pause();
            }
            return exitCode;
        }

        // A file argument that stands for the paths from stdin (a file named "-" can be given as "./-")
        private const string StdinName = "-";

        private static bool ParseArguments(string[] args)
        {
            ArgParser parser = new ArgParser()
                .Add("FileIn", ParamKind.List)
                .Add("Extract", ParamKind.Value)
                .Add("LiteralExtract", ParamKind.List)
                .Add("ListFiles", ParamKind.Value, "Text", "Json", "JsonLines")
                .Add("NoPause", ParamKind.Switch)
                .Add("NoUpdate", ParamKind.Switch)
                .Add("UpdateHashes", ParamKind.Switch)
                .Add("TGCAsFile", ParamKind.Switch)
                .Add("Force", ParamKind.Switch)
                .Add("Destination", ParamKind.Value)
                .Add("JsonLines", ParamKind.Switch)
                .Add("Verbose", ParamKind.Switch)
                .Add("Help", ParamKind.Switch)
                .Positional("FileIn");
            try
            {
                if (args.Length == 1 && (args[0] == "-?" || args[0] == "/?"))
                {
                    args = new[] { "-Help" };
                }
                parser.Parse(args);
                if (parser.Has("Help"))
                {
                    Console.WriteLine(Usage);
                    return false;
                }
                files = parser.GetList("FileIn").ToList();
                extract = parser.Get("Extract");
                literalExtract = parser.Has("LiteralExtract") ? parser.GetList("LiteralExtract").ToList() : null;
                listFiles = parser.Get("ListFiles");
                noPause = parser.Has("NoPause");
                noUpdate = parser.Has("NoUpdate");
                updateHashes = parser.Has("UpdateHashes");
                tgcAsFile = parser.Has("TGCAsFile");
                force = parser.Has("Force");
                jsonLines = parser.Has("JsonLines");
                destination = parser.Get("Destination");
                Log.ShowVerbose = parser.Has("Verbose");

                // The parameter sets
                if (updateHashes)
                {
                    if (args.Any(a => !string.Equals(a.TrimStart('-', '/'), "Verbose", StringComparison.OrdinalIgnoreCase)
                        && !string.Equals(a.TrimStart('-', '/'), "UpdateHashes", StringComparison.OrdinalIgnoreCase)))
                    {
                        throw new ArgumentException("-UpdateHashes can't be used with other parameters (except -Verbose).");
                    }
                    return true;
                }
                if ((extract != null ? 1 : 0) + (literalExtract != null ? 1 : 0) + (listFiles != null ? 1 : 0) > 1)
                {
                    throw new ArgumentException("-Extract, -LiteralExtract and -ListFiles can't be used together.");
                }
                if (listFiles != null && (noPause || noUpdate || jsonLines))
                {
                    throw new ArgumentException("-NoPause, -NoUpdate and -JsonLines can't be used with -ListFiles.");
                }
                if (tgcAsFile && extract == null)
                {
                    throw new ArgumentException("-TGCAsFile can only be used with -Extract.");
                }
                if ((extract != null || literalExtract != null || listFiles != null) && files.Count > 1)
                {
                    throw new ArgumentException("-Extract, -LiteralExtract and -ListFiles only accept a single file.");
                }
                if (files.Count(f => f == StdinName) + (literalExtract?.Count(f => f == StdinName) ?? 0) > 1)
                {
                    throw new ArgumentException("- (standard input) can only be given once.");
                }
                if (files.Count == 0)
                {
                    // Paths are only read from stdin with "-". A redirected stdin alone could also be an accident (e.g. a
                    // script that redirects it for other reasons), so it is not read without being asked for.
                    string stdinHint = Console.IsInputRedirected
                        ? " To read the paths from standard input, pass - as file (... | GCIE -)."
                        : "";
                    if (args.Length > 0 || Console.IsInputRedirected)
                    {
                        throw new ArgumentException("Missing the file to read (-FileIn)." + stdinHint);
                    }
                    // Started without anything (e.g. by double click): ask for the file, like PowerShell does for a mandatory parameter
                    Console.WriteLine(Usage);
                    Console.WriteLine();
                    Console.Write("FileIn: ");
                    string answer = (Console.ReadLine() ?? "").Trim().Trim('"');
                    if (answer.Length == 0)
                    {
                        throw new ArgumentException("Missing the file to read (-FileIn).");
                    }
                    files.Add(answer);
                }
                return true;
            }
            catch (ArgumentException e)
            {
                Log.Error(e.Message);
                Console.Error.WriteLine();
                Console.Error.WriteLine(Usage);
                return false;
            }
        }

        /// <summary>-UpdateHashes: only updates the lists of supported ROMs (exit codes like validateHMHash.ps1 -UpdateHashes).</summary>
        private static int UpdateHashes()
        {
            HashList hashes = new HashList(AppPaths.CacheDirectory, Log);
            if (!hashes.Load(false))
            {
                return 1;
            }
            return hashes.UpdateFailed ? 2 : 0;
        }

        /// <summary>Handles every file by its content. Returns the exit code.</summary>
        private static int ProcessFiles()
        {
            int succeeded = 0;
            int failed = 0;
            bool anyError = false;
            List<string> romInputs = new List<string>();

            foreach (string file in files)
            {
                imageError = false;
                imageWritten = false;
                bool isRom;
                bool ok = ProcessFile(file, out isRom);
                if (isRom)
                {
                    // Checked in the background, the result is counted when the check is done
                    romInputs.Add(file);
                    continue;
                }
                if (!ok || imageError)
                {
                    anyError = true;
                }
                if (ok && (!imageError || imageWritten))
                {
                    succeeded++;
                }
                else
                {
                    failed++;
                }
                hashCheck?.Receive();
            }

            if (hashCheck != null)
            {
                HashCheckSummary summary = hashCheck.Finish();
                succeeded += summary.InputsChecked;
                failed += romInputs.Count - summary.InputsChecked;
                anyError |= summary.Errors > 0;
            }

            if (succeeded == 0)
            {
                return 1;
            }
            return anyError || failed > 0 ? 2 : 0;
        }

        /// <summary>
        /// Handles one file: GameCube image or TGC -> extract or list, N64 ROM -> verify (queued). Returns false if the
        /// file could not be handled at all. Errors while extracting set imageError instead.
        /// </summary>
        private static bool ProcessFile(string path, out bool isRom)
        {
            isRom = false;
            if (!File.Exists(path))
            {
                Log.Error("File \"" + path + "\" not found.");
                return false;
            }
            string fullPath = Path.GetFullPath(path);

            ImageFormat format;
            N64.RomByteOrder romOrder;
            try
            {
                using (FileStream stream = StreamUtil.OpenRead(fullPath))
                {
                    // The format is detected by the content, the file extension doesn't matter (except for ROMs, see below).
                    format = ImageFile.GetFormat(stream);
                    romOrder = N64.RomHeader.GetByteOrder(stream);
                }
            }
            catch (Exception e)
            {
                Log.Error("Could not read \"" + path + "\": " + Errors.GetInnerMessage(e));
                return false;
            }

            if (format == ImageFormat.GCM || format == ImageFormat.TGC)
            {
                ProcessImage(fullPath, format);
                return true;
            }
            if (format != ImageFormat.Unknown)
            {
                Log.Error("\"" + Path.GetFileName(fullPath) + "\": " + format + " images are not supported. Please convert the image to ISO with Dolphin first.");
                return false;
            }
            bool romByName = RomExtensions.Any(e => string.Equals(Path.GetExtension(fullPath), e, StringComparison.OrdinalIgnoreCase));
            if (romOrder != N64.RomByteOrder.Unknown || romByName)
            {
                if (extract != null || listFiles != null)
                {
                    Log.Error("\"" + Path.GetFileName(fullPath) + "\" is an N64 ROM, not a GameCube image. -Extract and -ListFiles only work with images.");
                    return false;
                }
                isRom = true;
                GetHashCheck().Add(fullPath, true);
                return true;
            }
            Log.Error("\"" + Path.GetFileName(fullPath) + "\" is neither a GameCube disc image (iso / gcm), nor a TGC file, nor an N64 ROM.");
            return false;
        }

        private static HashCheck GetHashCheck()
        {
            if (hashCheck == null)
            {
                hashCheck = new HashCheck(noUpdate, Log, jsonLines);
            }
            return hashCheck;
        }

        private static void ProcessImage(string fileIn, ImageFormat format)
        {
            FileInfo fileInfo = new FileInfo(fileIn);
            string outDir = Path.GetFullPath(string.IsNullOrEmpty(destination) ? "." : destination);

            // The image is opened only once. The stream is handed to everything that needs it and closed at the end.
            using (FileStream stream = StreamUtil.OpenRead(fileIn))
            {
                FSEntry[] allEntries;
                string gcHeader;
                try
                {
                    // TGC files are always read (readTGC: true), also nested ones: each one is an entry of its own and a folder
                    // with contents. -TGCAsFile only decides what -Extract does with a matching TGC (see ExtractMatching).
                    if (format == ImageFormat.GCM)
                    {
                        Disc disc = new Disc(stream, true);
                        allEntries = disc.GetAllEntries();
                        gcHeader = disc.ToString();
                    }
                    else
                    {
                        TGC tgc = new TGC(stream, true);
                        allEntries = tgc.GetAllEntries();
                        gcHeader = "-"; // A TGC has no disc header (no game ID or game name)
                    }
                }
                catch (Exception e)
                {
                    Log.Error("Error while reading the image \"" + fileInfo.Name + "\": " + Errors.GetInnerMessage(e));
                    imageError = true;
                    return;
                }

                Log.Info("------ Input: ------", ConsoleColor.Cyan);
                Log.Info(ConsoleUtil.FormatList(new[]
                {
                    new KeyValuePair<string, string>("Name", fileInfo.Name),
                    new KeyValuePair<string, string>("Path", fileInfo.DirectoryName),
                    new KeyValuePair<string, string>("Format", format.ToString()),
                    new KeyValuePair<string, string>("GC_Header", gcHeader),
                    // No SHA1 of the image: hashing the whole image (up to 1.4 GB) takes too long.
                }));
                Log.Info("--------------------", ConsoleColor.Cyan);

                List<FileEntry> list = allEntries.OfType<FileEntry>().ToList();

                // A .tgc that could not be read stays a plain file (see FSEntry.Read). Tell the user why,
                // otherwise its contents (e.g. the ROMs) are simply missing without any hint.
                foreach (FileEntry entry in list.Where(e => e.LoadError != null))
                {
                    Log.Warning("Could not read \"" + entry.FullName + "\" as TGC, it is treated as a normal file: " + entry.LoadError);
                }

                // Creates the output folder if it doesn't exist yet (-Destination). Not needed when the list only goes to stdout.
                if (listFiles != "JsonLines")
                {
                    try
                    {
                        Directory.CreateDirectory(outDir);
                    }
                    catch (Exception e)
                    {
                        Log.Error("Could not create the output folder \"" + outDir + "\": " + Errors.GetInnerMessage(e));
                        imageError = true;
                        return;
                    }
                }

                if (listFiles != null)
                {
                    ListEntries(list, outDir);
                }
                else if (extract != null)
                {
                    ExtractMatching(list, stream, outDir);
                }
                else if (literalExtract != null)
                {
                    ExtractLiteral(list, stream, outDir);
                }
                else
                {
                    bool found = false;
                    foreach (FileEntry entry in list)
                    {
                        string romName = KnownRoms.GetOutputName(entry.Name);
                        if (romName != null)
                        {
                            found = true;
                            AddExtractedFile(ExportEntry(entry, romName, outDir, stream));
                        }
                    }
                    if (!found)
                    {
                        Log.Error("Could not find any supported OoT, MQ or MM ROM in \"" + fileInfo.Name + "\".");
                        imageError = true;
                    }
                }
            }
        }

        private static void ListEntries(List<FileEntry> list, string outDir)
        {
            if (listFiles == "JsonLines")
            {
                // Unsorted, in the order of the file system (FST): every entry is written as soon as it is formatted.
                // Non-ASCII characters are escaped, so the names survive any console encoding.
                foreach (FileEntry entry in list)
                {
                    Console.Out.WriteLine(Json.Serialize(EntryToJson(entry), false, true));
                }
                imageWritten = true;
                return;
            }

            // OrderBy is stable: entries with the same offset keep the order of the file system
            List<FileEntry> table = list.OrderBy(e => e.FileOffset).ToList();
            string fileName;
            string content;
            if (listFiles == "Json")
            {
                fileName = "FileList.json";
                content = Json.Serialize(table.Select(e => new JsonObject
                {
                    { "FileOffset", e.FileOffset },
                    { "Size", e.Size },
                    { "Path", e.Path },
                    { "Name", e.Name },
                }).ToList());
            }
            else
            {
                fileName = "FileList.txt";
                content = FormatTable(table);
            }
            string listPath = Path.Combine(outDir, fileName);
            if (!force && File.Exists(listPath))
            {
                Log.Warning("Skipped \"" + fileName + "\": the file already exists. Use -Force to overwrite it.");
                return;
            }
            try
            {
                File.WriteAllText(listPath, content + Environment.NewLine, new UTF8Encoding(false));
                Log.Info("File list written to \"" + listPath + "\".");
                imageWritten = true;
            }
            catch (Exception e)
            {
                Log.Error("Could not write \"" + listPath + "\": " + Errors.GetInnerMessage(e));
                imageError = true;
            }
        }

        private static JsonObject EntryToJson(FileEntry entry)
        {
            JsonObject obj = new JsonObject
            {
                { "Type", entry.Type },
                { "Index", entry.Index },
                { "FileOffset", entry.FileOffset },
                { "Size", entry.Size },
                { "Path", entry.Path },
                { "Name", entry.Name },
                { "FullName", entry.FullName },
                { "IsTGC", entry is TGC },
            };
            if (entry.LoadError != null)
            {
                obj.Add("LoadError", entry.LoadError);
            }
            return obj;
        }

        /// <summary>A table like Format-Table -AutoSize: numbers aligned right, text aligned left, the last column not padded.</summary>
        private static string FormatTable(List<FileEntry> table)
        {
            string[] headers = { "FileOffset", "Size", "Path", "Name" };
            List<string[]> rows = table.Select(e => new[] { e.FileOffset.ToString(), e.Size.ToString(), e.Path, e.Name }).ToList();
            bool[] rightAligned = { true, true, false, false };
            int[] widths = new int[headers.Length];
            for (int c = 0; c < headers.Length; c++)
            {
                widths[c] = Math.Max(headers[c].Length, rows.Count > 0 ? rows.Max(r => DisplayWidth(r[c])) : 0);
            }

            StringBuilder sb = new StringBuilder();
            void AppendRow(string[] cells)
            {
                for (int c = 0; c < cells.Length; c++)
                {
                    bool last = c == cells.Length - 1;
                    string padding = new string(' ', widths[c] - DisplayWidth(cells[c]));
                    string cell = rightAligned[c] ? padding + cells[c] : (last ? cells[c] : cells[c] + padding);
                    sb.Append(cell);
                    if (!last)
                    {
                        sb.Append(' ');
                    }
                }
                sb.AppendLine();
            }
            AppendRow(headers);
            AppendRow(headers.Select(h => new string('-', h.Length)).ToArray());
            foreach (string[] row in rows)
            {
                AppendRow(row);
            }
            return sb.ToString().TrimEnd();
        }

        /// <summary>
        /// Width of a text in console cells: East Asian wide and full-width characters (e.g. Japanese names) take two cells.
        /// Simplified version of the check PowerShell does for Format-Table.
        /// </summary>
        private static int DisplayWidth(string text)
        {
            int width = 0;
            foreach (char c in text)
            {
                bool wide = (c >= 0x1100 && c <= 0x115F) || (c >= 0x2E80 && c <= 0xA4CF) || (c >= 0xAC00 && c <= 0xD7A3)
                    || (c >= 0xF900 && c <= 0xFAFF) || (c >= 0xFE30 && c <= 0xFE4F) || (c >= 0xFF00 && c <= 0xFF60) || (c >= 0xFFE0 && c <= 0xFFE6);
                width += wide ? 2 : 1;
            }
            return width;
        }

        private static void ExtractMatching(List<FileEntry> list, Stream stream, string outDir)
        {
            Regex regex;
            try
            {
                // Ignores case like -match in PowerShell
                regex = new Regex(extract, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
            }
            catch (ArgumentException e)
            {
                Log.Error("Invalid regular expression \"" + extract + "\": " + e.Message);
                imageError = true;
                return;
            }
            List<FileEntry> selected = list.Where(e => regex.IsMatch(e.FullName)).ToList();
            List<FileEntry> skipped = new List<FileEntry>();
            if (tgcAsFile)
            {
                // A matching TGC is extracted as a file. Its contents (at any depth) are not extracted, otherwise the file
                // and a folder with the same name would be written in the same run.
                HashSet<FSEntry> tgcFiles = new HashSet<FSEntry>(selected.Where(e => e is TGC));
                List<FileEntry> inside = selected.Where(e => IsInside(e, tgcFiles)).ToList();
                selected = selected.Where(e => !IsInside(e, tgcFiles)).ToList();
                // Tell the user about matching files that are skipped because of this, grouped by the TGC that is extracted
                // (the outermost one: a matching TGC inside of another matching TGC is skipped, too).
                foreach (IGrouping<FSEntry, FileEntry> group in inside.GroupBy(e => GetOutermost(e, tgcFiles)))
                {
                    int count = group.Count();
                    Log.Info("\"" + group.Key.FullName + "\" is extracted as a file (-TGCAsFile), so " + count + " matching "
                        + (count == 1 ? "file inside of it is" : "files inside of it are") + " not extracted. Run without -TGCAsFile to extract "
                        + (count == 1 ? "it." : "them."));
                    foreach (FileEntry entry in group)
                    {
                        Log.Verbose("Not extracted: \"" + entry.FullName + "\"");
                    }
                }
            }
            else
            {
                // A TGC is a folder: it is not written as a file, only its contents are (they are matched on their own).
                skipped = selected.Where(e => e is TGC).ToList();
                selected = selected.Where(e => !(e is TGC)).ToList();
                foreach (FileEntry tgc in skipped)
                {
                    Log.Info("\"" + tgc.FullName + "\" is read as a folder, so it is not extracted as a file. Its contents are matched on their own. Use -TGCAsFile to extract the .tgc itself.");
                }
            }
            if (selected.Count > 0)
            {
                foreach (FileEntry entry in selected)
                {
                    AddExtractedFile(ExportEntry(entry, null, outDir, stream));
                }
            }
            else
            {
                if (skipped.Count == 0)
                {
                    Log.Error("Could not find any file or path matching the regular expression \"" + extract + "\".");
                }
                // Nothing to extract
                imageError = true;
            }
        }

        /// <summary>
        /// -LiteralExtract: extracts the files with exactly these paths in the image (case is ignored, like -Extract).
        /// A listed TGC is extracted as a file. Listed files inside of it are not extracted then, as the file and a folder
        /// with the same name can't both be written (the same as -Extract with -TGCAsFile).
        /// </summary>
        private static void ExtractLiteral(List<FileEntry> list, Stream stream, string outDir)
        {
            ILookup<string, FileEntry> byPath = list.ToLookup(e => e.FullName, StringComparer.OrdinalIgnoreCase);
            List<FileEntry> selected = new List<FileEntry>();
            HashSet<FileEntry> seen = new HashSet<FileEntry>();
            int missing = 0;
            foreach (string given in literalExtract)
            {
                string path = NormalizeImagePath(given);
                List<FileEntry> found = byPath[path].ToList();
                if (found.Count == 0)
                {
                    missing++;
                    Log.Warning(GetNotFoundMessage(path, list));
                    continue;
                }
                // The same path given twice is extracted once
                selected.AddRange(found.Where(seen.Add));
            }

            HashSet<FSEntry> tgcFiles = new HashSet<FSEntry>(selected.Where(e => e is TGC));
            List<FileEntry> inside = selected.Where(e => IsInside(e, tgcFiles)).ToList();
            selected = selected.Where(e => !IsInside(e, tgcFiles)).ToList();
            foreach (IGrouping<FSEntry, FileEntry> group in inside.GroupBy(e => GetOutermost(e, tgcFiles)))
            {
                int count = group.Count();
                Log.Info("\"" + group.Key.FullName + "\" is in the list, so it is extracted as a file, and " + count + " listed "
                    + (count == 1 ? "file inside of it is" : "files inside of it are") + " not extracted. Remove it from the list to extract "
                    + (count == 1 ? "it." : "them."));
                foreach (FileEntry entry in group)
                {
                    Log.Verbose("Not extracted: \"" + entry.FullName + "\"");
                }
            }

            if (missing > 0)
            {
                // Reported above. The files that were found are still extracted (exit code 2).
                imageError = true;
            }
            if (selected.Count == 0)
            {
                Log.Error("None of the given paths was found in the image.");
                imageError = true;
                return;
            }
            foreach (FileEntry entry in selected)
            {
                AddExtractedFile(ExportEntry(entry, null, outDir, stream));
            }
        }

        /// <summary>
        /// A path in the image as given by the user: "/" as separator (also for "\"), always from the root. A leading "./"
        /// is removed, so "./Force" works like "Force" (on Windows, "/Force" would be read as the parameter -Force).
        /// </summary>
        private static string NormalizeImagePath(string path)
        {
            path = path.Trim().Replace('\\', '/');
            if (path.StartsWith("./", StringComparison.Ordinal))
            {
                path = path.Substring(2);
            }
            return path.StartsWith("/", StringComparison.Ordinal) ? path : "/" + path;
        }

        /// <summary>The warning for a path that is not in the image, with the paths of files that have the same name.</summary>
        private static string GetNotFoundMessage(string path, List<FileEntry> list)
        {
            string name = path.Substring(path.LastIndexOf('/') + 1);
            List<string> candidates = list.Where(e => string.Equals(e.Name, name, StringComparison.OrdinalIgnoreCase))
                .Select(e => "\"" + e.FullName + "\"").ToList();
            string message = "Not found in the image: \"" + path + "\".";
            const int maxShown = 5;
            if (candidates.Count == 1)
            {
                message += " Did you mean " + candidates[0] + "? -LiteralExtract expects the full path in the image.";
            }
            else if (candidates.Count > 1)
            {
                message += " Files with this name: " + string.Join(", ", candidates.Take(maxShown))
                    + (candidates.Count > maxShown ? " and " + (candidates.Count - maxShown) + " more" : "")
                    + ". -LiteralExtract expects the full path in the image.";
            }
            return message;
        }

        /// <summary>
        /// The paths for -LiteralExtract from standard input. By the first character: a JSON array (FileList.json of
        /// -ListFiles Json), JSON Lines (-ListFiles JsonLines) or one path per line. From JSON the full path is taken
        /// (FullName, or Path and Name as written by the PowerShell version).
        /// </summary>
        private static List<string> ReadImagePathList(string text)
        {
            string start = text.TrimStart('\uFEFF', ' ', '\t', '\r', '\n');
            List<string> paths = new List<string>();
            if (start.StartsWith("[", StringComparison.Ordinal))
            {
                if (!(ParseJson(start, "the JSON array") is List<object> items))
                {
                    throw new FormatException("the JSON array could not be read.");
                }
                for (int i = 0; i < items.Count; i++)
                {
                    paths.Add(GetImagePath(items[i], "entry " + (i + 1)));
                }
            }
            else if (start.StartsWith("{", StringComparison.Ordinal))
            {
                string[] lines = start.Split(new[] { "\r\n", "\n", "\r" }, StringSplitOptions.None);
                for (int i = 0; i < lines.Length; i++)
                {
                    if (lines[i].Trim().Length > 0)
                    {
                        paths.Add(GetImagePath(ParseJson(lines[i], "line " + (i + 1)), "line " + (i + 1)));
                    }
                }
            }
            else
            {
                paths = ConsoleUtil.SplitLines(text);
            }
            return paths;
        }

        private static object ParseJson(string text, string where)
        {
            try
            {
                return Json.Parse(text);
            }
            catch (FormatException e)
            {
                throw new FormatException(where + ": " + e.Message);
            }
        }

        private static string GetImagePath(object item, string where)
        {
            if (item is JsonObject obj)
            {
                if (obj["FullName"] is string fullName && fullName.Length > 0)
                {
                    return fullName;
                }
                if (obj["Path"] is string folder && obj["Name"] is string name)
                {
                    return folder.TrimEnd('/') + "/" + name;
                }
            }
            throw new FormatException(where + " has no FullName (or Path and Name).");
        }

        /// <summary>The outermost of the given TGC files that contains the entry (at any depth), or null.</summary>
        private static FSEntry GetOutermost(FSEntry entry, HashSet<FSEntry> tgcFiles)
        {
            FSEntry outermost = null;
            for (FSEntry parent = entry.GetParentFile(); parent != null; parent = parent.GetParentFile())
            {
                if (tgcFiles.Contains(parent))
                {
                    outermost = parent;
                }
            }
            return outermost;
        }

        /// <summary>Whether the entry is stored inside (at any depth) one of the given TGC files.</summary>
        private static bool IsInside(FSEntry entry, HashSet<FSEntry> tgcFiles)
        {
            for (FSEntry parent = entry.GetParentFile(); parent != null; parent = parent.GetParentFile())
            {
                if (tgcFiles.Contains(parent))
                {
                    return true;
                }
            }
            return false;
        }

        /// <summary>
        /// Extracts one file from the (already open) image below outDir (see FileExporter: existing files are skipped with a
        /// warning unless -Force is given). Any other error is reported, but does not stop the program, so the remaining
        /// files still get extracted. relativePath null: the folder structure of the image.
        /// </summary>
        private static FileInfo ExportEntry(FileEntry entry, string relativePath, string outDir, Stream stream)
        {
            if (exporter == null || exporter.Destination != Path.GetFullPath(outDir))
            {
                exporter = new FileExporter(outDir, force, Log);
            }
            try
            {
                return exporter.Export(entry, stream, relativePath);
            }
            catch (Exception e)
            {
                Log.Error("Could not extract \"" + entry.FullName + "\": " + Errors.GetInnerMessage(e));
                // Whether this is fatal is decided after all files were extracted (fatal if none was written)
                imageError = true;
            }
            return null;
        }

        /// <summary>Remembers an extracted file. ROMs (by extension, which the export sets by content) are passed on to the check right away.</summary>
        private static void AddExtractedFile(FileInfo file)
        {
            if (file == null)
            {
                return;
            }
            imageWritten = true;
            if (FileExporter.IsRomFileName(file.Name))
            {
                GetHashCheck().Add(file.FullName, false);
            }
            hashCheck?.Receive();
        }
    }

    internal struct HashCheckSummary
    {
        /// <summary>Number of files given as input (not extracted ones) that could be checked.</summary>
        public int InputsChecked;
        /// <summary>Number of files whose check reported an error.</summary>
        public int Errors;
    }

    /// <summary>
    /// Checks ROMs in the background: first it updates the lists of supported ROMs, then it checks every ROM as soon as
    /// it is added, while the extraction goes on. Messages and results are passed on by the main thread (Receive),
    /// so they don't get mixed into other output.
    /// </summary>
    internal sealed class HashCheck
    {
        private readonly BlockingCollection<KeyValuePair<string, bool>> input = new BlockingCollection<KeyValuePair<string, bool>>();
        private readonly QueuedLog queue = new QueuedLog();
        private readonly ILog log;
        private readonly bool jsonLines;
        private readonly Task task;
        private int queued;
        private int inputsChecked;
        private int errors;

        public HashCheck(bool noUpdate, ILog log, bool jsonLines)
        {
            this.log = log;
            this.jsonLines = jsonLines;
            task = Task.Run(() =>
            {
                HashList hashes = new HashList(AppPaths.CacheDirectory, queue);
                hashes.Load(noUpdate);
                foreach (KeyValuePair<string, bool> item in input.GetConsumingEnumerable())
                {
                    RomCheckResult result = hashes.Check(item.Key, out bool error);
                    if (error)
                    {
                        Interlocked.Increment(ref errors);
                    }
                    if (result != null)
                    {
                        if (item.Value)
                        {
                            Interlocked.Increment(ref inputsChecked);
                        }
                        queue.Enqueue(_ => Print(result));
                    }
                }
            });
        }

        /// <param name="isInput">true: a file given as input; false: a ROM extracted from an image.</param>
        public void Add(string path, bool isInput)
        {
            input.Add(new KeyValuePair<string, bool>(path, isInput));
            queued++;
        }

        /// <summary>Passes on the messages and results that arrived so far.</summary>
        public void Receive()
        {
            queue.Drain(log);
        }

        /// <summary>No more ROMs follow: waits for the remaining ones and passes on everything.</summary>
        public HashCheckSummary Finish()
        {
            input.CompleteAdding();
            if (queued == 0)
            {
                // No ROM was passed on (none found, none extracted or an error before): nothing to check, so don't wait
                // for the update. The task runs on a background thread and ends with the program (files are written atomically).
                Receive();
                return new HashCheckSummary();
            }
            try
            {
                while (!task.Wait(50))
                {
                    Receive();
                }
            }
            catch (AggregateException e)
            {
                Receive();
                log.Error("Error while checking the ROMs: " + Errors.GetInnerMessage(e));
                return new HashCheckSummary { InputsChecked = inputsChecked, Errors = errors + 1 };
            }
            Receive();
            return new HashCheckSummary { InputsChecked = inputsChecked, Errors = errors };
        }

        private void Print(RomCheckResult result)
        {
            if (jsonLines)
            {
                Console.Out.WriteLine(Json.Serialize(result.ToJson(), false, true));
            }
            else
            {
                Console.Out.WriteLine();
                Console.Out.WriteLine(ConsoleUtil.FormatResult(result));
            }
        }
    }
}
