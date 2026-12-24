using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace FtEngage
{
    /// <summary>Where the server says this install came from.</summary>
    public sealed class Attribution
    {
        public string Source { get; internal set; }
        public string Medium { get; internal set; }
        public string Campaign { get; internal set; }
        public string Method { get; internal set; }
        /// <summary>"exact", or "probable" for a match by network and OS version.</summary>
        public string Confidence { get; internal set; }
    }

    /// <summary>Where a link wants to take the player: a screen of your game (Route and Params) or an address (Url).</summary>
    public sealed class DeepLink
    {
        public string Route { get; private set; }
        public IReadOnlyDictionary<string, string> Params { get; private set; }
        public string Url { get; private set; }
        public string Source { get; private set; }
        public string Campaign { get; private set; }
        public string Link { get; private set; }
        /// <summary>True when the player tapped the link before installing the game.</summary>
        public bool Deferred { get; private set; }
        public string Method { get; private set; }
        public string Confidence { get; private set; }

        internal static DeepLink Parse(object raw)
        {
            if (!(raw is Dictionary<string, object> j)) return null;
            string Text(string key) => j.GetValueOrDefault(key) is string s && s.Length > 0 ? s : null;
            if (Text("route") == null && Text("url") == null) return null;
            var values = j.GetValueOrDefault("params") as Dictionary<string, object> ?? new Dictionary<string, object>();
            return new DeepLink
            {
                Route = Text("route"),
                Params = values.ToDictionary(p => p.Key, p => Convert.ToString(p.Value, System.Globalization.CultureInfo.InvariantCulture)),
                Url = Text("url"),
                Source = Text("source"),
                Campaign = Text("campaign"),
                Link = Text("link"),
                Deferred = j.GetValueOrDefault("deferred") is bool deferred && deferred,
                Method = Text("method"),
                Confidence = Text("confidence") ?? "exact",
            };
        }
    }

    /// <summary>What the campaign tags and ad click ids of a link say, the same way the other SDKs read them.</summary>
    internal sealed class LinkSource
    {
        private static readonly (string, string)[] ClickIds =
        {
            ("fbclid", "meta"), ("ttclid", "tiktok"), ("ScCid", "snapchat"), ("sccid", "snapchat"), ("gclid", "google"),
            ("gbraid", "google"), ("wbraid", "google"), ("twclid", "x"), ("li_fat_id", "linkedin"),
        };

        private static readonly Regex Tag = new Regex(@"^[A-Za-z0-9_.-]{1,64}\z");

        public string Source;
        public string Medium;
        public string Campaign;
        public string ClickIdType;
        public string Referrer;

        public static LinkSource Read(Uri url)
        {
            var query = new Dictionary<string, string>();
            foreach (var pair in url.Query.TrimStart('?').Split('&'))
            {
                var at = pair.IndexOf('=');
                if (at > 0) query[pair.Substring(0, at)] = Uri.UnescapeDataString(pair.Substring(at + 1).Replace('+', ' '));
            }
            string Value(string key) => query.TryGetValue(key, out var v) && v.Length > 0 ? v : null;
            string Clean(string v) => v != null && Tag.IsMatch(v) ? v : null;
            string Short(string v, int length) => v.Length <= length ? v : v.Substring(0, length);

            var kept = new List<string>();
            void Keep(string key, int length)
            {
                if (Value(key) != null) kept.Add(key + "=" + Uri.EscapeDataString(Short(Value(key), length)));
            }
            foreach (var key in new[] { "utm_source", "utm_medium", "utm_campaign", "utm_content", "utm_term" }) Keep(key, 100);
            string type = null;
            foreach (var (key, network) in ClickIds)
            {
                if (type != null || Value(key) == null) continue;
                type = network;
                Keep(key, 500);
            }
            var source = Clean(Value("utm_source")) ?? type;
            if (source == null) return null;
            var referrer = string.Join("&", kept);
            return new LinkSource
            {
                Source = source,
                Medium = Clean(Value("utm_medium")) ?? (type != null ? "paid" : null),
                Campaign = Clean(Value("utm_campaign")),
                ClickIdType = type,
                Referrer = Short(referrer, 1000),
            };
        }
    }
}
