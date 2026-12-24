using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace FtEngage
{
    public enum InAppLayout { Modal, Banner }

    public enum InAppPosition { Top, Center, Bottom }

    public enum InAppPart { Image, Title, Body, Button }

    /// <summary>A message the server wants shown. The SDK decides when; your game draws it.</summary>
    public sealed class InAppMessage
    {
        public string Id { get; private set; }
        public string TriggerEvent { get; private set; }
        public string TriggerScreen { get; private set; }
        public InAppLayout Layout { get; private set; }
        public InAppPosition Position { get; private set; }
        /// <summary>What to draw, in order. Title and body are always there.</summary>
        public IReadOnlyList<InAppPart> Parts { get; private set; }
        public string Title { get; private set; }
        public string Body { get; private set; }
        public string ButtonLabel { get; private set; }
        /// <summary>Where the button leads, or null. Check it against what your game knows before following it.</summary>
        public string ActionUrl { get; private set; }
        /// <summary>An https picture, or null.</summary>
        public string ImageUrl { get; private set; }
        public TimeSpan Delay { get; private set; }
        public int MaxShows { get; private set; }
        public int MinHoursBetween { get; private set; }
        public DateTimeOffset? UpdatedAt { get; private set; }
        /// <summary>A reply or message for this person, offered as soon as it arrives.</summary>
        public bool Direct { get; private set; }
        public int Priority { get; private set; }
        /// <summary>Held back to measure the message's effect. It is never offered.</summary>
        public bool Holdout { get; private set; }

        /// <summary>The messages in a feed, leaving out broken ones. Null when the text is not a feed.</summary>
        internal static List<InAppMessage> ParseFeed(string text)
        {
            if (!(Json.ReadObject(text)?.GetValueOrDefault("messages") is List<object> list)) return null;
            return list.Select(Parse).Where(m => m != null).ToList();
        }

        private static InAppMessage Parse(object raw)
        {
            if (!(raw is Dictionary<string, object> j) || !(j.GetValueOrDefault("trigger") is Dictionary<string, object> trigger)) return null;
            string Text(string key) => j.GetValueOrDefault(key) as string;
            int Number(string key, int low, int high, int fallback) => j.GetValueOrDefault(key) is long n ? (int)Math.Max(low, Math.Min(high, n)) : fallback;

            var id = Text("id");
            var on = trigger.GetValueOrDefault("event") as string;
            if (id == null || on == null || Text("title") == null || Text("body") == null) return null;

            var layout = Text("layout") == "banner" ? InAppLayout.Banner : InAppLayout.Modal;
            var image = Uri.TryCreate(Text("imageUrl"), UriKind.Absolute, out var uri) && uri.Scheme == "https" && uri.Host.Length > 0 ? Text("imageUrl") : null;
            var label = string.IsNullOrEmpty(Text("buttonLabel")) ? null : Text("buttonLabel");
            var order = j.GetValueOrDefault("blocks") is List<object> blocks
                ? blocks.Select(b => Named<InAppPart>(b as string)).Where(p => p.HasValue).Select(p => p.Value)
                : new[] { InAppPart.Image, InAppPart.Title, InAppPart.Body, InAppPart.Button };
            var parts = order.Where(p => (p != InAppPart.Image || image != null) && (p != InAppPart.Button || label != null)).ToList();
            foreach (var needed in new[] { InAppPart.Title, InAppPart.Body })
                if (!parts.Contains(needed)) parts.Add(needed);

            return new InAppMessage
            {
                Id = id,
                TriggerEvent = on,
                TriggerScreen = trigger.GetValueOrDefault("screen") as string,
                Layout = layout,
                Position = Named<InAppPosition>(Text("position")) ?? (layout == InAppLayout.Modal ? InAppPosition.Center : InAppPosition.Top),
                Parts = parts,
                Title = Text("title"),
                Body = Text("body"),
                ButtonLabel = label,
                ActionUrl = Followable(Text("actionUrl")),
                ImageUrl = image,
                Delay = TimeSpan.FromSeconds(Number("delaySeconds", 0, 60, 0)),
                MaxShows = Number("maxShows", 1, 20, 1),
                MinHoursBetween = Number("minHoursBetween", 0, 720, 24),
                UpdatedAt = DateTimeOffset.TryParse(Text("updatedAt"), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var at) ? at : (DateTimeOffset?)null,
                Direct = j.GetValueOrDefault("direct") is bool direct && direct,
                Priority = Number("priority", 0, 100, 50),
                Holdout = j.GetValueOrDefault("holdout") is bool holdout && holdout,
            };
        }

        private static T? Named<T>(string wire) where T : struct, Enum
        {
            foreach (T value in Enum.GetValues(typeof(T)))
                if (value.ToString().ToLowerInvariant() == wire) return value;
            return null;
        }

        private static string Followable(string url)
        {
            if (string.IsNullOrEmpty(url)) return null;
            var scheme = url.Split(':')[0].Trim().ToLowerInvariant();
            return scheme == "javascript" || scheme == "data" || scheme == "vbscript" || scheme == "file" ? null : url;
        }
    }
}
