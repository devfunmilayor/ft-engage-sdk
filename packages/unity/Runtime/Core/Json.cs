using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace FtEngage
{
    public static class Json
    {
        public static string Write(object value)
        {
            var text = new StringBuilder();
            Write(text, value);
            return text.ToString();
        }

        private static void Write(StringBuilder to, object value)
        {
            switch (value)
            {
                case null: to.Append("null"); break;
                case bool b: to.Append(b ? "true" : "false"); break;
                case string s: WriteString(to, s); break;
                case double d: to.Append(d.ToString("R", CultureInfo.InvariantCulture)); break;
                case float f: to.Append(((double)f).ToString("R", CultureInfo.InvariantCulture)); break;
                case IDictionary map:
                    to.Append('{');
                    var firstKey = true;
                    foreach (DictionaryEntry entry in map)
                    {
                        if (!firstKey) to.Append(',');
                        firstKey = false;
                        WriteString(to, (string)entry.Key);
                        to.Append(':');
                        Write(to, entry.Value);
                    }
                    to.Append('}');
                    break;
                case IEnumerable items:
                    to.Append('[');
                    var first = true;
                    foreach (var item in items)
                    {
                        if (!first) to.Append(',');
                        first = false;
                        Write(to, item);
                    }
                    to.Append(']');
                    break;
                default: to.Append(Convert.ToString(value, CultureInfo.InvariantCulture)); break;
            }
        }

        private static void WriteString(StringBuilder to, string value)
        {
            to.Append('"');
            foreach (var c in value)
            {
                switch (c)
                {
                    case '"': to.Append("\\\""); break;
                    case '\\': to.Append("\\\\"); break;
                    case '\n': to.Append("\\n"); break;
                    case '\r': to.Append("\\r"); break;
                    case '\t': to.Append("\\t"); break;
                    case '\b': to.Append("\\b"); break;
                    case '\f': to.Append("\\f"); break;
                    default:
                        if (c < ' ') to.Append("\\u").Append(((int)c).ToString("x4"));
                        else to.Append(c);
                        break;
                }
            }
            to.Append('"');
        }

        public static object Read(string text)
        {
            var at = 0;
            var value = ReadValue(text, ref at, 0);
            Skip(text, ref at);
            if (at != text.Length) throw new FormatException("json");
            return value;
        }

        public static Dictionary<string, object> ReadObject(string text)
        {
            if (string.IsNullOrEmpty(text)) return null;
            try { return Read(text) as Dictionary<string, object>; }
            catch (FormatException) { return null; }
        }

        private static void Skip(string s, ref int at)
        {
            while (at < s.Length && char.IsWhiteSpace(s[at])) at++;
        }

        private static char Peek(string s, ref int at)
        {
            Skip(s, ref at);
            if (at >= s.Length) throw new FormatException("json");
            return s[at];
        }

        private static object ReadValue(string s, ref int at, int depth)
        {
            if (depth > 32) throw new FormatException("json");
            var c = Peek(s, ref at);
            if (c == '"') return ReadString(s, ref at);
            if (c == '{')
            {
                at++;
                var map = new Dictionary<string, object>();
                if (Peek(s, ref at) == '}') { at++; return map; }
                while (true)
                {
                    if (Peek(s, ref at) != '"') throw new FormatException("json");
                    var key = ReadString(s, ref at);
                    if (Peek(s, ref at) != ':') throw new FormatException("json");
                    at++;
                    map[key] = ReadValue(s, ref at, depth + 1);
                    var next = Peek(s, ref at);
                    at++;
                    if (next == '}') return map;
                    if (next != ',') throw new FormatException("json");
                }
            }
            if (c == '[')
            {
                at++;
                var list = new List<object>();
                if (Peek(s, ref at) == ']') { at++; return list; }
                while (true)
                {
                    list.Add(ReadValue(s, ref at, depth + 1));
                    var next = Peek(s, ref at);
                    at++;
                    if (next == ']') return list;
                    if (next != ',') throw new FormatException("json");
                }
            }
            var start = at;
            while (at < s.Length && ",]} \r\n\t".IndexOf(s[at]) < 0) at++;
            var word = s.Substring(start, at - start);
            if (word == "true") return true;
            if (word == "false") return false;
            if (word == "null") return null;
            if (long.TryParse(word, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var whole)) return whole;
            if (double.TryParse(word, NumberStyles.Float, CultureInfo.InvariantCulture, out var real)) return real;
            throw new FormatException("json");
        }

        private static string ReadString(string s, ref int at)
        {
            var text = new StringBuilder();
            at++;
            while (at < s.Length)
            {
                var c = s[at++];
                if (c == '"') return text.ToString();
                if (c != '\\') { text.Append(c); continue; }
                if (at >= s.Length) break;
                var e = s[at++];
                switch (e)
                {
                    case 'n': text.Append('\n'); break;
                    case 'r': text.Append('\r'); break;
                    case 't': text.Append('\t'); break;
                    case 'b': text.Append('\b'); break;
                    case 'f': text.Append('\f'); break;
                    case 'u':
                        if (at + 4 > s.Length) throw new FormatException("json");
                        text.Append((char)int.Parse(s.Substring(at, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture));
                        at += 4;
                        break;
                    default: text.Append(e); break;
                }
            }
            throw new FormatException("json");
        }
    }
}
