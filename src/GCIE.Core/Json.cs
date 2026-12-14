using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace GCIE
{
    /// <summary>
    /// Minimal JSON reader and writer. No reflection, so it works the same in .NET Framework and in trimmed .NET builds,
    /// and it needs no extra package.
    /// Reading gives: JsonObject (keys ignore case, like PowerShell properties), List&lt;object&gt;, string, long, double, bool or null.
    /// Writing accepts these, plus other integer types, DateTimeOffset/DateTime (ISO 8601) and any IEnumerable.
    /// </summary>
    public static class Json
    {
        public static object Parse(string text)
        {
            Reader reader = new Reader(text);
            reader.SkipWhiteSpace();
            object value = reader.ReadValue();
            reader.SkipWhiteSpace();
            if (!reader.AtEnd)
            {
                throw reader.Error("Unexpected data after the end of the JSON value");
            }
            return value;
        }

        /// <param name="indent">Line breaks and indentation (4 spaces) like ConvertTo-Json.</param>
        /// <param name="asciiOnly">Escape every character outside of ASCII as \uXXXX, so the text survives any console encoding.</param>
        public static string Serialize(object value, bool indent = true, bool asciiOnly = false)
        {
            StringBuilder sb = new StringBuilder();
            Write(sb, value, indent, asciiOnly, 0);
            return sb.ToString();
        }

        private static void Write(StringBuilder sb, object value, bool indent, bool asciiOnly, int level)
        {
            switch (value)
            {
                case null:
                    sb.Append("null");
                    return;
                case string s:
                    WriteString(sb, s, asciiOnly);
                    return;
                case bool b:
                    sb.Append(b ? "true" : "false");
                    return;
                case char c:
                    WriteString(sb, c.ToString(), asciiOnly);
                    return;
                case byte _:
                case sbyte _:
                case short _:
                case ushort _:
                case int _:
                case uint _:
                case long _:
                case ulong _:
                    sb.Append(Convert.ToString(value, CultureInfo.InvariantCulture));
                    return;
                case float f:
                    sb.Append(f.ToString("R", CultureInfo.InvariantCulture));
                    return;
                case double d:
                    sb.Append(d.ToString("R", CultureInfo.InvariantCulture));
                    return;
                case decimal m:
                    sb.Append(m.ToString(CultureInfo.InvariantCulture));
                    return;
                case DateTimeOffset dto:
                    WriteString(sb, dto.ToString("o", CultureInfo.InvariantCulture), asciiOnly);
                    return;
                case DateTime dt:
                    WriteString(sb, dt.ToString("o", CultureInfo.InvariantCulture), asciiOnly);
                    return;
                case Enum e:
                    WriteString(sb, e.ToString(), asciiOnly);
                    return;
                case IEnumerable<KeyValuePair<string, object>> obj:
                    WriteObject(sb, obj, indent, asciiOnly, level);
                    return;
                case IEnumerable list:
                    WriteArray(sb, list, indent, asciiOnly, level);
                    return;
                default:
                    WriteString(sb, value.ToString(), asciiOnly);
                    return;
            }
        }

        private static void WriteObject(StringBuilder sb, IEnumerable<KeyValuePair<string, object>> obj, bool indent, bool asciiOnly, int level)
        {
            sb.Append('{');
            bool first = true;
            foreach (KeyValuePair<string, object> pair in obj)
            {
                if (!first)
                {
                    sb.Append(',');
                }
                first = false;
                NewLine(sb, indent, level + 1);
                WriteString(sb, pair.Key, asciiOnly);
                sb.Append(indent ? ": " : ":");
                Write(sb, pair.Value, indent, asciiOnly, level + 1);
            }
            if (!first)
            {
                NewLine(sb, indent, level);
            }
            sb.Append('}');
        }

        private static void WriteArray(StringBuilder sb, IEnumerable list, bool indent, bool asciiOnly, int level)
        {
            sb.Append('[');
            bool first = true;
            foreach (object item in list)
            {
                if (!first)
                {
                    sb.Append(',');
                }
                first = false;
                NewLine(sb, indent, level + 1);
                Write(sb, item, indent, asciiOnly, level + 1);
            }
            if (!first)
            {
                NewLine(sb, indent, level);
            }
            sb.Append(']');
        }

        private static void NewLine(StringBuilder sb, bool indent, int level)
        {
            if (indent)
            {
                sb.Append('\n');
                sb.Append(' ', level * 4);
            }
        }

        private static void WriteString(StringBuilder sb, string s, bool asciiOnly)
        {
            sb.Append('"');
            foreach (char c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    case '\b': sb.Append("\\b"); break;
                    case '\f': sb.Append("\\f"); break;
                    default:
                        if (c < 0x20 || (asciiOnly && c > 0x7E))
                        {
                            sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                        }
                        else
                        {
                            sb.Append(c);
                        }
                        break;
                }
            }
            sb.Append('"');
        }

        private sealed class Reader
        {
            private readonly string text;
            private int pos;

            public Reader(string text)
            {
                this.text = text ?? throw new ArgumentNullException(nameof(text));
                // A BOM at the start is not part of the JSON (files written by Windows PowerShell 5.1 can have one)
                if (this.text.Length > 0 && this.text[0] == '﻿')
                {
                    pos = 1;
                }
            }

            public bool AtEnd => pos >= text.Length;

            public FormatException Error(string message)
            {
                return new FormatException(message + " at position " + pos + ".");
            }

            public void SkipWhiteSpace()
            {
                while (pos < text.Length && (text[pos] == ' ' || text[pos] == '\t' || text[pos] == '\n' || text[pos] == '\r'))
                {
                    pos++;
                }
            }

            public object ReadValue()
            {
                if (AtEnd)
                {
                    throw Error("Unexpected end of the JSON text");
                }
                char c = text[pos];
                switch (c)
                {
                    case '{': return ReadObject();
                    case '[': return ReadArray();
                    case '"': return ReadString();
                    case 't': Expect("true"); return true;
                    case 'f': Expect("false"); return false;
                    case 'n': Expect("null"); return null;
                    default:
                        if (c == '-' || (c >= '0' && c <= '9'))
                        {
                            return ReadNumber();
                        }
                        throw Error("Unexpected character '" + c + "'");
                }
            }

            private void Expect(string word)
            {
                if (string.CompareOrdinal(text, pos, word, 0, word.Length) != 0)
                {
                    throw Error("Invalid literal");
                }
                pos += word.Length;
            }

            private JsonObject ReadObject()
            {
                JsonObject obj = new JsonObject();
                pos++; // {
                SkipWhiteSpace();
                if (!AtEnd && text[pos] == '}')
                {
                    pos++;
                    return obj;
                }
                while (true)
                {
                    SkipWhiteSpace();
                    if (AtEnd || text[pos] != '"')
                    {
                        throw Error("Expected a property name");
                    }
                    string key = ReadString();
                    SkipWhiteSpace();
                    if (AtEnd || text[pos] != ':')
                    {
                        throw Error("Expected ':'");
                    }
                    pos++;
                    SkipWhiteSpace();
                    obj[key] = ReadValue();
                    SkipWhiteSpace();
                    if (AtEnd)
                    {
                        throw Error("Unexpected end of the JSON text");
                    }
                    if (text[pos] == ',')
                    {
                        pos++;
                        continue;
                    }
                    if (text[pos] == '}')
                    {
                        pos++;
                        return obj;
                    }
                    throw Error("Expected ',' or '}'");
                }
            }

            private List<object> ReadArray()
            {
                List<object> list = new List<object>();
                pos++; // [
                SkipWhiteSpace();
                if (!AtEnd && text[pos] == ']')
                {
                    pos++;
                    return list;
                }
                while (true)
                {
                    SkipWhiteSpace();
                    list.Add(ReadValue());
                    SkipWhiteSpace();
                    if (AtEnd)
                    {
                        throw Error("Unexpected end of the JSON text");
                    }
                    if (text[pos] == ',')
                    {
                        pos++;
                        continue;
                    }
                    if (text[pos] == ']')
                    {
                        pos++;
                        return list;
                    }
                    throw Error("Expected ',' or ']'");
                }
            }

            private string ReadString()
            {
                StringBuilder sb = new StringBuilder();
                pos++; // opening quote
                while (true)
                {
                    if (AtEnd)
                    {
                        throw Error("Unterminated string");
                    }
                    char c = text[pos++];
                    if (c == '"')
                    {
                        return sb.ToString();
                    }
                    if (c != '\\')
                    {
                        sb.Append(c);
                        continue;
                    }
                    if (AtEnd)
                    {
                        throw Error("Unterminated string");
                    }
                    char e = text[pos++];
                    switch (e)
                    {
                        case '"': sb.Append('"'); break;
                        case '\\': sb.Append('\\'); break;
                        case '/': sb.Append('/'); break;
                        case 'b': sb.Append('\b'); break;
                        case 'f': sb.Append('\f'); break;
                        case 'n': sb.Append('\n'); break;
                        case 'r': sb.Append('\r'); break;
                        case 't': sb.Append('\t'); break;
                        case 'u':
                            if (pos + 4 > text.Length
                                || !int.TryParse(text.Substring(pos, 4), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out int code))
                            {
                                throw Error("Invalid \\u escape");
                            }
                            sb.Append((char)code);
                            pos += 4;
                            break;
                        default:
                            throw Error("Invalid escape sequence");
                    }
                }
            }

            private object ReadNumber()
            {
                int start = pos;
                if (text[pos] == '-')
                {
                    pos++;
                }
                bool isInteger = true;
                while (pos < text.Length)
                {
                    char c = text[pos];
                    if (c >= '0' && c <= '9')
                    {
                        pos++;
                    }
                    else if (c == '.' || c == 'e' || c == 'E' || c == '+' || c == '-')
                    {
                        isInteger = false;
                        pos++;
                    }
                    else
                    {
                        break;
                    }
                }
                string number = text.Substring(start, pos - start);
                if (isInteger && long.TryParse(number, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out long l))
                {
                    return l;
                }
                if (double.TryParse(number, NumberStyles.Float, CultureInfo.InvariantCulture, out double d))
                {
                    return d;
                }
                throw Error("Invalid number");
            }
        }
    }

    /// <summary>A JSON object. Keys ignore case (like PowerShell properties) and keep the order they were added in.</summary>
    public class JsonObject : IEnumerable<KeyValuePair<string, object>>
    {
        private readonly List<KeyValuePair<string, object>> items = new List<KeyValuePair<string, object>>();
        private readonly Dictionary<string, int> index = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

        public object this[string key]
        {
            get => index.TryGetValue(key, out int i) ? items[i].Value : null;
            set
            {
                if (index.TryGetValue(key, out int i))
                {
                    items[i] = new KeyValuePair<string, object>(items[i].Key, value);
                }
                else
                {
                    index[key] = items.Count;
                    items.Add(new KeyValuePair<string, object>(key, value));
                }
            }
        }

        public int Count => items.Count;

        public bool ContainsKey(string key)
        {
            return index.ContainsKey(key);
        }

        /// <summary>The value as text, or null if it is missing or null. Numbers and other values are converted.</summary>
        public string GetString(string key)
        {
            object value = this[key];
            return value == null ? null : Convert.ToString(value, CultureInfo.InvariantCulture);
        }

        public void Add(string key, object value)
        {
            this[key] = value;
        }

        public IEnumerator<KeyValuePair<string, object>> GetEnumerator()
        {
            return items.GetEnumerator();
        }

        IEnumerator IEnumerable.GetEnumerator()
        {
            return GetEnumerator();
        }
    }
}
