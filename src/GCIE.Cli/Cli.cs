using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;

namespace GCIE.Cli
{
    /// <summary>Kind of a command line parameter.</summary>
    internal enum ParamKind
    {
        Switch, // -Name
        Value,  // -Name <value>
        List,   // -Name <value> [<value> ...] (all following values up to the next parameter)
    }

    internal sealed class ParamSpec
    {
        public string Name;
        public ParamKind Kind;
        public string[] AllowedValues; // null: any value
    }

    /// <summary>
    /// Parses PowerShell-like arguments: "-Name value", "-Switch", names ignore case and can be shortened as long as they
    /// are unique (like in PowerShell). "--Name" works too. Values without a name go to the positional parameters in order.
    /// </summary>
    internal sealed class ArgParser
    {
        private readonly List<ParamSpec> specs = new List<ParamSpec>();
        private readonly List<string> positional = new List<string>();
        private readonly Dictionary<string, List<string>> values = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);

        public ArgParser Add(string name, ParamKind kind, params string[] allowedValues)
        {
            specs.Add(new ParamSpec { Name = name, Kind = kind, AllowedValues = allowedValues.Length > 0 ? allowedValues : null });
            return this;
        }

        /// <summary>Names of the positional parameters, in order. The last one may be a List parameter that takes the rest.</summary>
        public ArgParser Positional(params string[] names)
        {
            positional.AddRange(names);
            return this;
        }

        public bool Has(string name)
        {
            return values.ContainsKey(name);
        }

        public string Get(string name)
        {
            return values.TryGetValue(name, out List<string> list) && list.Count > 0 ? list[0] : null;
        }

        public IList<string> GetList(string name)
        {
            return values.TryGetValue(name, out List<string> list) ? list : new List<string>();
        }

        /// <summary>Throws an ArgumentException with a message for the user if the arguments are invalid.</summary>
        public void Parse(string[] args)
        {
            int nextPositional = 0;
            for (int i = 0; i < args.Length; i++)
            {
                string arg = args[i];
                ParamSpec spec = IsParameterName(arg) ? Find(arg.TrimStart('-', '/')) : null;
                if (spec == null && IsParameterName(arg) && !LooksLikeNumber(arg))
                {
                    throw new ArgumentException("A parameter cannot be found that matches parameter name '" + arg.TrimStart('-', '/') + "'.");
                }
                if (spec == null)
                {
                    // A value without a name
                    if (nextPositional >= positional.Count)
                    {
                        throw new ArgumentException("A positional parameter cannot be found that accepts argument '" + arg + "'.");
                    }
                    ParamSpec target = FindExact(positional[nextPositional]);
                    AddValue(target, arg);
                    if (target.Kind != ParamKind.List)
                    {
                        nextPositional++;
                    }
                    continue;
                }
                if (values.ContainsKey(spec.Name) && spec.Kind != ParamKind.List)
                {
                    throw new ArgumentException("Cannot bind parameter because parameter '" + spec.Name + "' is specified more than once.");
                }
                switch (spec.Kind)
                {
                    case ParamKind.Switch:
                        values[spec.Name] = new List<string>();
                        break;
                    case ParamKind.Value:
                        if (i + 1 >= args.Length)
                        {
                            throw new ArgumentException("Missing an argument for parameter '" + spec.Name + "'.");
                        }
                        AddValue(spec, args[++i]);
                        break;
                    case ParamKind.List:
                        if (i + 1 >= args.Length)
                        {
                            throw new ArgumentException("Missing an argument for parameter '" + spec.Name + "'.");
                        }
                        while (i + 1 < args.Length && !(IsParameterName(args[i + 1]) && Find(args[i + 1].TrimStart('-', '/')) != null))
                        {
                            AddValue(spec, args[++i]);
                        }
                        break;
                }
                // A named positional parameter is not filled by position any more
                while (nextPositional < positional.Count && values.ContainsKey(positional[nextPositional]) && FindExact(positional[nextPositional]).Kind != ParamKind.List)
                {
                    nextPositional++;
                }
            }
        }

        private void AddValue(ParamSpec spec, string value)
        {
            if (spec.AllowedValues != null)
            {
                string match = spec.AllowedValues.FirstOrDefault(v => string.Equals(v, value, StringComparison.OrdinalIgnoreCase));
                if (match == null)
                {
                    throw new ArgumentException("Cannot validate argument on parameter '" + spec.Name + "'. The argument \"" + value
                        + "\" does not belong to the set \"" + string.Join(",", spec.AllowedValues) + "\".");
                }
                value = match;
            }
            if (!values.TryGetValue(spec.Name, out List<string> list))
            {
                list = new List<string>();
                values[spec.Name] = list;
            }
            list.Add(value);
        }

        private static bool IsParameterName(string arg)
        {
            // "/" only on Windows: there it is the usual prefix, elsewhere it starts an absolute path
            return arg.Length > 1 && (arg[0] == '-' || (arg[0] == '/' && Environment.OSVersion.Platform == PlatformID.Win32NT && arg.IndexOf('/', 1) < 0 && arg.IndexOf('\\') < 0));
        }

        private static bool LooksLikeNumber(string arg)
        {
            return double.TryParse(arg, NumberStyles.Float, CultureInfo.InvariantCulture, out _);
        }

        private ParamSpec FindExact(string name)
        {
            return specs.First(s => string.Equals(s.Name, name, StringComparison.OrdinalIgnoreCase));
        }

        private ParamSpec Find(string name)
        {
            if (name.Length == 0)
            {
                return null;
            }
            ParamSpec exact = specs.FirstOrDefault(s => string.Equals(s.Name, name, StringComparison.OrdinalIgnoreCase));
            if (exact != null)
            {
                return exact;
            }
            List<ParamSpec> matches = specs.Where(s => s.Name.StartsWith(name, StringComparison.OrdinalIgnoreCase)).ToList();
            if (matches.Count > 1)
            {
                throw new ArgumentException("Parameter cannot be processed because the parameter name '" + name + "' is ambiguous. Possible matches include: "
                    + string.Join(" ", matches.Select(m => "-" + m.Name)) + ".");
            }
            return matches.FirstOrDefault();
        }
    }

    /// <summary>
    /// Writes messages to the console like the PowerShell streams: information to stdout (or stderr, see InfoToStdErr),
    /// warnings, errors and verbose messages to stderr. Colors only if the output goes to a console.
    /// </summary>
    internal sealed class ConsoleLog : ILog
    {
        private readonly object sync = new object();

        public bool ShowVerbose { get; set; }

        /// <summary>Set if stdout carries data (e.g. JSON Lines) that must not be mixed with messages.</summary>
        public bool InfoToStdErr { get; set; }

        /// <summary>Set by Error().</summary>
        public int ErrorCount { get; private set; }

        public void Info(string message)
        {
            Write(InfoToStdErr, null, message, null);
        }

        public void Info(string message, ConsoleColor color)
        {
            Write(InfoToStdErr, null, message, color);
        }

        public void Verbose(string message)
        {
            if (ShowVerbose)
            {
                Write(true, "VERBOSE: ", message, ConsoleColor.Yellow);
            }
        }

        public void Warning(string message)
        {
            Write(true, "WARNING: ", message, ConsoleColor.Yellow);
        }

        public void Error(string message)
        {
            lock (sync)
            {
                ErrorCount++;
            }
            Write(true, "ERROR: ", message, ConsoleColor.Red);
        }

        private void Write(bool toStdErr, string prefix, string message, ConsoleColor? color)
        {
            lock (sync)
            {
                bool redirected = toStdErr ? Console.IsErrorRedirected : Console.IsOutputRedirected;
                bool useColor = color.HasValue && !redirected;
                ConsoleColor previous = Console.ForegroundColor;
                if (useColor)
                {
                    Console.ForegroundColor = color.Value;
                }
                try
                {
                    (toStdErr ? Console.Error : Console.Out).WriteLine(prefix + message);
                }
                finally
                {
                    if (useColor)
                    {
                        Console.ForegroundColor = previous;
                    }
                }
            }
        }
    }

    /// <summary>Remembers messages of a background thread, so the main thread can pass them on in order (see Drain).</summary>
    internal sealed class QueuedLog : ILog
    {
        private readonly System.Collections.Concurrent.ConcurrentQueue<Action<ILog>> queue = new System.Collections.Concurrent.ConcurrentQueue<Action<ILog>>();

        public void Info(string message) { queue.Enqueue(l => l.Info(message)); }
        public void Verbose(string message) { queue.Enqueue(l => l.Verbose(message)); }
        public void Warning(string message) { queue.Enqueue(l => l.Warning(message)); }
        public void Error(string message) { queue.Enqueue(l => l.Error(message)); }

        /// <summary>Queues any other action (e.g. printing a result), so it keeps its place among the messages.</summary>
        public void Enqueue(Action<ILog> action)
        {
            queue.Enqueue(action);
        }

        public void Drain(ILog target)
        {
            while (queue.TryDequeue(out Action<ILog> action))
            {
                action(target);
            }
        }
    }

    internal static class ConsoleUtil
    {
        /// <summary>Shift-JIS and other code pages. .NET (Core) needs the provider; .NET Framework always has them.</summary>
        public static void RegisterEncodings()
        {
#if NETCOREAPP
            Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
#endif
        }

        /// <summary>Like "Pause" in PowerShell. Skipped if there is no console to answer it.</summary>
        public static void Pause()
        {
            if (Console.IsInputRedirected)
            {
                return;
            }
            Console.Write("Press Enter to continue...: ");
            Console.ReadLine();
        }

        /// <summary>Formats name/value pairs like Format-List: the names padded to the same width.</summary>
        public static string FormatList(IList<KeyValuePair<string, string>> items)
        {
            int width = items.Count > 0 ? items.Max(i => i.Key.Length) : 0;
            StringBuilder sb = new StringBuilder();
            foreach (KeyValuePair<string, string> item in items)
            {
                if (sb.Length > 0)
                {
                    sb.AppendLine();
                }
                sb.Append(item.Key.PadRight(width)).Append(" : ").Append(item.Value);
            }
            return sb.ToString();
        }

        /// <summary>Formats the result of a ROM check like the objects of the PowerShell version (Format-List).</summary>
        public static string FormatResult(RomCheckResult result)
        {
            List<KeyValuePair<string, string>> items = new List<KeyValuePair<string, string>>
            {
                new KeyValuePair<string, string>("Name", result.Name),
                new KeyValuePair<string, string>("Path", result.Path),
                new KeyValuePair<string, string>("SHA1", result.SHA1),
                new KeyValuePair<string, string>("N64_Header", result.N64_Header?.ToString()),
            };
            // One line per list that contains the ROM, so the port, the version of its list and the name stay together
            if (result.Matches.Length > 0)
            {
                items.AddRange(result.Matches.Select(m => new KeyValuePair<string, string>("Match", m.ToString())));
            }
            else
            {
                items.Add(new KeyValuePair<string, string>("Match", result.ListAvailable ? "(not in any list)" : "(no list available)"));
            }
            return FormatList(items);
        }

        /// <summary>
        /// Reads paths from the standard input, one per line. Empty lines are skipped, surrounding quotes are removed.
        /// The text is read as UTF-8 if it is valid UTF-8 (PowerShell 7, Linux, macOS, "chcp 65001"), otherwise in the
        /// encoding of the console (e.g. "dir /b" in cmd, which uses the OEM code page). Windows PowerShell 5.1 sends ASCII
        /// by default: other characters are lost before they get here.
        /// </summary>
        public static List<string> ReadInputPaths()
        {
            return SplitLines(ReadInputText());
        }

        /// <summary>
        /// Splits text into lines: empty lines are skipped, surrounding whitespace and quotes are removed.
        /// </summary>
        public static List<string> SplitLines(string text)
        {
            List<string> paths = new List<string>();
            foreach (string line in text.TrimStart('\uFEFF').Split(new[] { "\r\n", "\n", "\r" }, StringSplitOptions.None))
            {
                string path = line.Trim();
                if (path.Length >= 2 && path[0] == '"' && path[path.Length - 1] == '"')
                {
                    path = path.Substring(1, path.Length - 2);
                }
                if (path.Length > 0)
                {
                    paths.Add(path);
                }
            }
            return paths;
        }

        /// <summary>The whole standard input as text (see ReadInputPaths for the encoding).</summary>
        public static string ReadInputText()
        {
            byte[] data;
            using (System.IO.Stream input = Console.OpenStandardInput())
            using (System.IO.MemoryStream buffer = new System.IO.MemoryStream())
            {
                input.CopyTo(buffer);
                data = buffer.ToArray();
            }
            string text;
            try
            {
                text = new UTF8Encoding(false, true).GetString(data);
            }
            catch (DecoderFallbackException)
            {
                text = Console.InputEncoding.GetString(data);
            }
            return text;
        }

    }
}
