using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace GCIE
{
    /// <summary>Receives the messages of the classes in this library (the console programs print them).</summary>
    public interface ILog
    {
        /// <summary>Normal information for the user (Write-Host in the PowerShell version).</summary>
        void Info(string message);
        void Verbose(string message);
        void Warning(string message);
        void Error(string message);
    }

    /// <summary>One ROM from a list of supported ROMs (by default the lists of the Harbour Masters ports).</summary>
    public class SupportedHash
    {
        public string Name { get; set; }
        public string Sha1 { get; set; }
        /// <summary>The port the list belongs to, e.g. "SoH" (Ship of Harkinian) or "2S2H" (2 Ship 2 Harkinian).</summary>
        public string Port { get; set; }
        /// <summary>The release tag the list is from, or "default branch".</summary>
        public string Version { get; set; }

        internal JsonObject ToJson()
        {
            return new JsonObject { { "name", Name }, { "sha1", Sha1 }, { "Version", Version }, { "Port", Port } };
        }

        internal static SupportedHash FromJson(object value, string port, string version)
        {
            if (!(value is JsonObject obj))
            {
                return null;
            }
            return new SupportedHash
            {
                Name = obj.GetString("name"),
                Sha1 = obj.GetString("sha1"),
                Port = port ?? obj.GetString("Port"),
                Version = version ?? obj.GetString("Version"),
            };
        }
    }

    /// <summary>One list that contains a checked ROM.</summary>
    public class RomMatch
    {
        /// <summary>The port the list belongs to, e.g. "SoH".</summary>
        public string Port { get; set; }
        /// <summary>The release tag the list is from, or "default branch".</summary>
        public string Version { get; set; }
        /// <summary>The name of the ROM in this list, e.g. "PAL GC".</summary>
        public string Name { get; set; }

        public override string ToString()
        {
            return Port + " " + Version + ", " + Name;
        }

        internal JsonObject ToJson()
        {
            return new JsonObject { { "Port", Port }, { "Version", Version }, { "Name", Name } };
        }
    }

    /// <summary>Result of checking one ROM.</summary>
    public class RomCheckResult
    {
        public string Name { get; set; }
        /// <summary>Folder of the file.</summary>
        public string Path { get; set; }
        public string SHA1 { get; set; }
        public N64.RomHeader N64_Header { get; set; }
        /// <summary>
        /// Every list that contains this ROM, usually one. Empty if the ROM is in no list (or no list was available, see ListAvailable).
        /// </summary>
        public RomMatch[] Matches { get; set; } = new RomMatch[0];
        /// <summary>false if no list of supported ROMs could be loaded, so the ROM could not be matched at all.</summary>
        public bool ListAvailable { get; set; }

        public JsonObject ToJson()
        {
            JsonObject header = null;
            if (N64_Header != null)
            {
                header = new JsonObject
                {
                    { "GameCode", N64_Header.GameCode.ToString() },
                    { "Region", N64_Header.GameCode.Region },
                    { "GameName", N64_Header.GameName },
                    { "Version", N64_Header.Version },
                    { "LibultraVersion", N64_Header.LibultraVersion.ToString() },
                    { "ClockRate", N64_Header.ClockRate },
                    { "BootAddress", N64_Header.BootAddress },
                    { "CheckCode", N64_Header.CheckCode },
                };
            }
            return new JsonObject
            {
                { "Name", Name },
                { "Path", Path },
                { "SHA1", SHA1 },
                { "N64_Header", header },
                { "Matches", Matches.Select(m => m.ToJson()).ToList() },
                { "ListAvailable", ListAvailable },
            };
        }
    }

    /// <summary>
    /// The lists of supported ROMs, by default those of the Harbour Masters ports (Ship of Harkinian and 2 Ship 2 Harkinian).
    /// They are downloaded from GitHub and kept for an hour in "Hashes.json" in the cache folder.
    /// If GitHub can't be reached, the last downloaded lists are used.
    /// </summary>
    public class HashList
    {
        public const string HashFileName = "Hashes.json";
        public const string RateLimitFileName = "GitHub_RateLimits.json";

        /// <summary>
        /// Without a timeout a connection that doesn't answer would block for a long time. On a timeout the request
        /// counts as failed: the last downloaded lists of supported ROMs are used then.
        /// </summary>
        public static readonly TimeSpan WebTimeout = TimeSpan.FromSeconds(15);

        private const string Owner = "HarbourMasters";
        private const string RawFile = "/docs/supportedHashes.json";
        private static readonly KeyValuePair<string, string>[] Ports =
        {
            new KeyValuePair<string, string>("Shipwright", "SoH"),
            new KeyValuePair<string, string>("2ship2harkinian", "2S2H"),
        };

        private readonly ILog log;
        private readonly string hashFile;
        private readonly string rateLimitFile;

        /// <param name="cacheDirectory">Folder of Hashes.json and GitHub_RateLimits.json. It is created when something is written.</param>
        public HashList(string cacheDirectory, ILog log)
        {
            this.log = log ?? throw new ArgumentNullException(nameof(log));
            hashFile = System.IO.Path.Combine(cacheDirectory, HashFileName);
            rateLimitFile = System.IO.Path.Combine(cacheDirectory, RateLimitFileName);
        }

        /// <summary>The loaded hashes (empty if there is no list at all).</summary>
        public IReadOnlyList<SupportedHash> Hashes { get; private set; } = new SupportedHash[0];

        /// <summary>At least one port could not be updated (its old list was used, if there was one).</summary>
        public bool UpdateFailed { get; private set; }

        /// <summary>
        /// Loads the lists: the downloaded ones if they are younger than an hour (or noUpdate is set), otherwise they are updated from GitHub first.
        /// Returns false if there is no list at all.
        /// </summary>
        public bool Load(bool noUpdate)
        {
            List<SupportedHash> old = null;
            DateTimeOffset? lastUpdate = null;
            if (File.Exists(hashFile))
            {
                try
                {
                    JsonObject data = Json.Parse(File.ReadAllText(hashFile, Encoding.UTF8)) as JsonObject;
                    old = ReadHashArray(data?["Hashes"], null, null);
                    lastUpdate = ParseDate(data?["lastUpdate"]);
                }
                catch (Exception e)
                {
                    log.Warning("Could not read \"" + hashFile + "\": " + Errors.GetInnerMessage(e));
                }
            }
            DateTimeOffset now = DateTimeOffset.Now;
            if (old != null && old.Count > 0 && (noUpdate || (lastUpdate.HasValue && lastUpdate.Value.AddHours(1) > now)))
            {
                Hashes = old;
                return true;
            }
            if (noUpdate)
            {
                log.Warning("No downloaded lists of supported ROMs found (\"" + hashFile + "\"). Run once without -NoUpdate to download them.");
                return false;
            }

            log.Info("Updating the lists of supported ROMs from GitHub.");
            List<SupportedHash> hashes = new List<SupportedHash>();
            using (HttpClient client = CreateClient())
            {
                foreach (KeyValuePair<string, string> port in Ports)
                {
                    List<SupportedHash> fresh = GetHashes(client, port.Key, port.Value);
                    if (fresh != null && fresh.Count > 0)
                    {
                        hashes.AddRange(fresh);
                        continue;
                    }
                    // Fall back to the hashes of this port from the last successful update. Outdated hashes are better than none at all.
                    UpdateFailed = true;
                    List<SupportedHash> previous = old?.Where(h => h.Port == port.Value).ToList();
                    if (previous != null && previous.Count > 0)
                    {
                        log.Warning("Could not update the list of supported ROMs of " + port.Value + " from GitHub. Using the list from the last successful update.");
                        hashes.AddRange(previous);
                    }
                    else
                    {
                        log.Warning("Could not update the list of supported ROMs of " + port.Value + " from GitHub.");
                    }
                }
            }
            if (hashes.Count == 0)
            {
                return false;
            }
            Hashes = hashes;

            // Not every port could be updated: the list is saved anyway (new hashes where the update worked, old ones where
            // it failed), but marked as outdated, so the next run tries again instead of waiting an hour.
            JsonObject save = new JsonObject
            {
                { "Hashes", hashes.Select(h => h.ToJson()).ToList() },
                { "lastUpdate", UpdateFailed ? now.AddHours(-1) : now },
            };
            try
            {
                TextFile.WriteAtomic(hashFile, Json.Serialize(save));
            }
            catch (Exception e)
            {
                log.Warning("Could not save the lists of supported ROMs to \"" + hashFile + "\": " + Errors.GetInnerMessage(e));
            }
            return true;
        }

        /// <summary>
        /// Checks one ROM: reads its N64 header (if it is in z64 byte order), computes its SHA1 and looks it up in the lists.
        /// Problems are reported to the log; error is set then. Returns null if the file doesn't exist.
        /// </summary>
        public RomCheckResult Check(string path, out bool error)
        {
            error = false;
            FileInfo file = new FileInfo(System.IO.Path.GetFullPath(path));
            if (!file.Exists)
            {
                log.Error("File \"" + path + "\" not found.");
                error = true;
                return null;
            }
            // The header is read from ROMs in the native byte order (z64). Their first bytes are usually 0x80371240,
            // but valid ROMs can start differently, so a .z64 file is read in any case (like before).
            // Byte-swapped ROMs (v64, n64) are only hashed: their header can't be read, but that is no error.
            N64.RomHeader header = null;
            N64.RomByteOrder order = N64.RomByteOrder.Unknown;
            try
            {
                order = N64.RomHeader.GetByteOrder(file.FullName);
            }
            catch (Exception e)
            {
                log.Error("Could not read \"" + file.Name + "\": " + Errors.GetInnerMessage(e));
                error = true;
            }
            if (order == N64.RomByteOrder.BigEndian
                || (order == N64.RomByteOrder.Unknown && string.Equals(file.Extension, ".z64", StringComparison.OrdinalIgnoreCase)))
            {
                try
                {
                    header = N64.RomHeader.Read(file);
                }
                catch (Exception e)
                {
                    log.Error("Error while reading the N64 ROM \"" + file.Name + "\": " + Errors.GetInnerMessage(e));
                    error = true;
                }
            }
            else if (order == N64.RomByteOrder.ByteSwapped || order == N64.RomByteOrder.WordSwapped)
            {
                log.Warning("\"" + file.Name + "\" is " + (order == N64.RomByteOrder.ByteSwapped ? "byte-swapped (v64)" : "word-swapped (n64)")
                    + ", so its N64 header can't be shown.");
            }
            string sha1 = null;
            try
            {
                sha1 = ComputeSha1(file.FullName);
            }
            catch (Exception e)
            {
                log.Error("Could not compute the SHA1 of \"" + file.Name + "\": " + Errors.GetInnerMessage(e));
                error = true;
            }

            RomCheckResult result = new RomCheckResult
            {
                Name = file.Name,
                Path = file.DirectoryName,
                SHA1 = sha1,
                N64_Header = header,
                ListAvailable = Hashes.Count > 0,
            };
            if (sha1 != null)
            {
                List<SupportedHash> compat = Hashes.Where(h => string.Equals(h.Sha1, sha1, StringComparison.OrdinalIgnoreCase)).ToList();
                if (compat.Count > 0)
                {
                    // A hash can be in more than one list (e.g. of two ports): every list is a match of its own,
                    // but exact duplicates (same port, version and name) are shown only once.
                    result.Matches = compat
                        .GroupBy(h => h.Port + "\n" + h.Version + "\n" + h.Name)
                        .Select(g => new RomMatch { Port = g.First().Port, Version = g.First().Version, Name = g.First().Name })
                        .ToArray();
                }
            }
            return result;
        }

        /// <summary>SHA1 of a file as upper case hex text (like Get-FileHash).</summary>
        public static string ComputeSha1(string path)
        {
            using (FileStream stream = StreamUtil.OpenRead(path))
            using (SHA1 sha = SHA1.Create())
            {
                byte[] hash = sha.ComputeHash(stream);
                StringBuilder sb = new StringBuilder(hash.Length * 2);
                foreach (byte b in hash)
                {
                    sb.Append(b.ToString("X2", CultureInfo.InvariantCulture));
                }
                return sb.ToString();
            }
        }

        private static List<SupportedHash> ReadHashArray(object value, string port, string version)
        {
            if (!(value is List<object> list))
            {
                return null;
            }
            return list.Select(v => SupportedHash.FromJson(v, port, version))
                .Where(h => h != null && !string.IsNullOrEmpty(h.Sha1))
                .ToList();
        }

        /// <summary>Accepts ISO 8601 and the "\/Date(ms)\/" form that Windows PowerShell 5.1 writes.</summary>
        private static DateTimeOffset? ParseDate(object value)
        {
            if (value is JsonObject obj)
            {
                // Windows PowerShell 5.1 writes a DateTimeOffset as an object with all its properties
                value = obj["UtcDateTime"] ?? obj["DateTime"];
            }
            if (!(value is string text))
            {
                return null;
            }
            Match m = Regex.Match(text, @"^/Date\((-?\d+)([+-]\d{4})?\)/$");
            if (m.Success)
            {
                return DateTimeOffset.FromUnixTimeMilliseconds(long.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture));
            }
            if (DateTimeOffset.TryParse(text, CultureInfo.InvariantCulture, DateTimeStyles.AssumeLocal, out DateTimeOffset result))
            {
                return result;
            }
            return null;
        }

        private static HttpClient CreateClient()
        {
            HttpClient client = new HttpClient { Timeout = WebTimeout };
            // GitHub rejects requests without a User-Agent
            client.DefaultRequestHeaders.UserAgent.ParseAdd("GCIE");
            return client;
        }

        /// <summary>Downloads the list of supported ROMs of one port. Returns null if it fails (reported as warning, not as error).</summary>
        private List<SupportedHash> GetHashes(HttpClient client, string repo, string port)
        {
            // The only API request: the tag of the latest release
            string latestTag;
            try
            {
                JsonObject release = InvokeGitHubRestRequest(client, "https://api.github.com/repos/" + Owner + "/" + repo + "/releases/latest") as JsonObject;
                latestTag = release?.GetString("tag_name");
                if (string.IsNullOrEmpty(latestTag))
                {
                    throw new InvalidDataException("The answer contains no tag name.");
                }
            }
            catch (Exception e)
            {
                // A warning, not an error: a failed update is not an error of the check, the old list is used then.
                log.Warning("Could not get the latest release of " + repo + " from GitHub: " + Errors.GetInnerMessage(e));
                return null;
            }

            // raw.githubusercontent.com accepts tag names directly, so the commit of the tag doesn't have to be looked up.
            // "refs/tags/" makes sure the tag is used, even if a branch has the same name.
            List<SupportedHash> content = null;
            try
            {
                content = ReadHashArray(Json.Parse(GetText(client, "https://raw.githubusercontent.com/" + Owner + "/" + repo + "/refs/tags/" + latestTag + RawFile)), port, latestTag);
            }
            catch (Exception e)
            {
                log.Verbose("Could not download the list of supported ROMs of release " + latestTag + " of " + repo + ": " + Errors.GetInnerMessage(e));
            }

            if (content == null || content.Count == 0)
            {
                log.Warning("Could not download the list of supported ROMs of the latest release of " + repo + ". Falling back to the default branch.");
                // "HEAD" stands for the default branch of the repository, so its name doesn't have to be requested from the API.
                try
                {
                    content = ReadHashArray(Json.Parse(GetText(client, "https://raw.githubusercontent.com/" + Owner + "/" + repo + "/HEAD" + RawFile)), port, "default branch");
                }
                catch (Exception e)
                {
                    log.Verbose("Could not download the list of supported ROMs of the default branch of " + repo + ": " + Errors.GetInnerMessage(e));
                }
            }
            return content;
        }

        private static string GetText(HttpClient client, string uri)
        {
            using (HttpResponseMessage response = Send(client, uri))
            {
                response.EnsureSuccessStatusCode();
                return response.Content.ReadAsStringAsync().GetAwaiter().GetResult();
            }
        }

        /// <summary>Sends a GET request. A timeout gets a readable message instead of "A task was canceled".</summary>
        private static HttpResponseMessage Send(HttpClient client, string uri)
        {
            try
            {
                return client.GetAsync(uri).GetAwaiter().GetResult();
            }
            catch (TaskCanceledException e)
            {
                throw new TimeoutException("The request to " + new Uri(uri).Host + " timed out after " + WebTimeout.TotalSeconds + " seconds.", e);
            }
        }

        private sealed class RateLimits
        {
            public int Remaining = 60;
            public DateTimeOffset Reset;
            public DateTimeOffset Retry;

            public DateTimeOffset Next => Remaining > 0 ? Retry : (Reset > Retry ? Reset : Retry);

            public JsonObject ToJson()
            {
                return new JsonObject { { "remaining", Remaining }, { "reset", Reset }, { "retry", Retry } };
            }

            public static RateLimits FromJson(JsonObject obj)
            {
                RateLimits rates = new RateLimits();
                if (obj == null)
                {
                    return rates;
                }
                if (int.TryParse(obj.GetString("remaining"), NumberStyles.Integer, CultureInfo.InvariantCulture, out int remaining))
                {
                    rates.Remaining = remaining;
                }
                rates.Reset = ParseDate(obj["reset"]) ?? default(DateTimeOffset);
                rates.Retry = ParseDate(obj["retry"]) ?? default(DateTimeOffset);
                return rates;
            }
        }

        private static string FormatWait(DateTimeOffset next)
        {
            TimeSpan wait = next - DateTimeOffset.Now;
            if (wait < TimeSpan.Zero)
            {
                wait = TimeSpan.Zero;
            }
            return string.Format(CultureInfo.InvariantCulture, "{0:dd}d:{0:hh}h:{0:mm}m:{0:ss}s", wait) + " (" + next.ToLocalTime() + ")";
        }

        /// <summary>
        /// A request to the GitHub API that respects its rate limits (stored in GitHub_RateLimits.json).
        /// Throws if the request is not allowed yet or fails.
        /// </summary>
        private object InvokeGitHubRestRequest(HttpClient client, string uri)
        {
            RateLimits rates = new RateLimits();
            if (File.Exists(rateLimitFile))
            {
                try
                {
                    rates = RateLimits.FromJson(Json.Parse(File.ReadAllText(rateLimitFile, Encoding.UTF8)) as JsonObject);
                }
                catch (Exception e)
                {
                    log.Verbose("Could not read \"" + rateLimitFile + "\", starting over: " + Errors.GetInnerMessage(e));
                }
            }
            DateTimeOffset now = DateTimeOffset.Now;
            if (rates.Remaining <= 0 && rates.Next > now)
            {
                throw new InvalidOperationException("GitHub API rate limit exceeded. Try again in " + FormatWait(rates.Next) + ".");
            }
            if (rates.Next > now)
            {
                throw new InvalidOperationException("GitHub API requested a wait. Try again in " + FormatWait(rates.Next) + ".");
            }

            HttpResponseMessage response = null;
            string requestError = null;
            int status = 0;
            try
            {
                using (HttpRequestMessage request = new HttpRequestMessage(HttpMethod.Get, uri))
                {
                    request.Headers.Accept.ParseAdd("application/vnd.github+json");
                    try
                    {
                        response = client.SendAsync(request).GetAwaiter().GetResult();
                    }
                    catch (TaskCanceledException e)
                    {
                        throw new TimeoutException("The request to " + new Uri(uri).Host + " timed out after " + WebTimeout.TotalSeconds + " seconds.", e);
                    }
                }
                if (!response.IsSuccessStatusCode)
                {
                    status = (int)response.StatusCode;
                    requestError = "Response status code does not indicate success: " + status + " (" + response.ReasonPhrase + ").";
                }
            }
            catch (Exception e)
            {
                // No connection, timeout, ...: there is no answer and no headers
                requestError = Errors.GetInnerMessage(e);
            }

            try
            {
                string remaining = GetHeader(response, "x-ratelimit-remaining");
                if (remaining != null && int.TryParse(remaining, NumberStyles.Integer, CultureInfo.InvariantCulture, out int r))
                {
                    rates.Remaining = r;
                }
                string reset = GetHeader(response, "x-ratelimit-reset");
                if (reset != null && long.TryParse(reset, NumberStyles.Integer, CultureInfo.InvariantCulture, out long resetSeconds))
                {
                    rates.Reset = DateTimeOffset.FromUnixTimeSeconds(resetSeconds);
                }
                string retryAfter = GetHeader(response, "retry-after");
                if (retryAfter != null && int.TryParse(retryAfter, NumberStyles.Integer, CultureInfo.InvariantCulture, out int retrySeconds))
                {
                    rates.Retry = now.AddSeconds(retrySeconds);
                }
                else if (requestError != null)
                {
                    rates.Retry = now.AddSeconds(60);
                }
                else
                {
                    rates.Retry = now;
                }
                if ((status == 403 || status == 429) && rates.Remaining <= 0)
                {
                    rates.Remaining--;
                }

                try
                {
                    TextFile.WriteAtomic(rateLimitFile, Json.Serialize(rates.ToJson()));
                }
                catch (Exception e)
                {
                    log.Verbose("Could not save \"" + rateLimitFile + "\": " + Errors.GetInnerMessage(e));
                }

                if (requestError != null)
                {
                    if (rates.Remaining < 0)
                    {
                        throw new InvalidOperationException("GitHub API rate limit exceeded. Try again in " + FormatWait(rates.Next) + ".");
                    }
                    throw new HttpRequestException(requestError);
                }
                return Json.Parse(response.Content.ReadAsStringAsync().GetAwaiter().GetResult());
            }
            finally
            {
                response?.Dispose();
            }
        }

        private static string GetHeader(HttpResponseMessage response, string name)
        {
            if (response == null)
            {
                return null;
            }
            if (response.Headers.TryGetValues(name, out IEnumerable<string> values))
            {
                return values.FirstOrDefault();
            }
            return null;
        }
    }

    public static class TextFile
    {
        /// <summary>
        /// Writes UTF-8 without BOM. The text goes to a temp file first and is then moved over the target,
        /// so an interrupted write never leaves a half-written file behind.
        /// </summary>
        public static void WriteAtomic(string path, string text)
        {
            string directory = System.IO.Path.GetDirectoryName(System.IO.Path.GetFullPath(path));
            Directory.CreateDirectory(directory);
            string tmpPath = path + ".tmp";
            File.WriteAllText(tmpPath, text + Environment.NewLine, new UTF8Encoding(false));
            if (File.Exists(path))
            {
                File.Delete(path);
            }
            File.Move(tmpPath, path);
        }
    }
}
