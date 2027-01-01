using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace FtEngage
{
    public sealed class EngageReaction
    {
        public string Emoji;
        /// <summary>The player's own, not the team's.</summary>
        public bool Mine;
    }

    public sealed class EngageChatMessage
    {
        public string Id;
        public long Seq;
        /// <summary>"text", "image", "voice", "file", "system", "rating" and so on.</summary>
        public string Kind;
        /// <summary>"customer", "agent", "bot" or "system".</summary>
        public string Author;
        public string AuthorName;
        public string Body;
        public string ReplyTo;
        public string ClientId;
        public bool Deleted;
        public DateTimeOffset At;
        /// <summary>One per side. Empty while the project has reactions off.</summary>
        public List<EngageReaction> Reactions = new List<EngageReaction>();

        public bool Mine => Author == "customer";

        internal static EngageChatMessage From(Dictionary<string, object> json) => new EngageChatMessage
        {
            Id = ChatJson.Text(json, "id"),
            Seq = ChatJson.Number(json, "seq"),
            Kind = ChatJson.Text(json, "kind") ?? "text",
            Author = ChatJson.Text(json, "author"),
            AuthorName = ChatJson.Text(json, "authorName"),
            Body = ChatJson.Text(json, "body") ?? "",
            ReplyTo = ChatJson.Text(json, "replyTo"),
            ClientId = ChatJson.Text(json, "clientId"),
            Reactions = ChatJson.Maps(json, "reactions").Select(r => new EngageReaction { Emoji = ChatJson.Text(r, "emoji"), Mine = ChatJson.Text(r, "by") == "customer" }).ToList(),
            Deleted = json.GetValueOrDefault("deleted") is bool deleted && deleted,
            At = DateTimeOffset.TryParse(ChatJson.Text(json, "at"), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var at) ? at : default,
        };
    }

    public sealed class EngageConversation
    {
        public string Id;
        /// <summary>"bot", "queued", "agent" or "ended". An ended chat takes no more messages.</summary>
        public string State;
        public string AgentName;
        public long LastSeq;
        public long CustomerReadSeq;
        public long AgentReadSeq;
        public int? Rating;

        public bool Ended => State == "ended";

        internal static EngageConversation From(Dictionary<string, object> json) => new EngageConversation
        {
            Id = ChatJson.Text(json, "id"),
            State = ChatJson.Text(json, "state") ?? "bot",
            AgentName = ChatJson.Text(json, "agentName"),
            LastSeq = ChatJson.Number(json, "lastSeq"),
            CustomerReadSeq = ChatJson.Number(json, "customerReadSeq"),
            AgentReadSeq = ChatJson.Number(json, "agentReadSeq"),
            Rating = json.GetValueOrDefault("rating") == null ? (int?)null : (int)ChatJson.Number(json, "rating"),
        };
    }

    /// <summary>The server refused a chat call. Code is its error name, such as "chat_paused".</summary>
    public sealed class EngageChatException : Exception
    {
        public int Status { get; }
        public string Code { get; }

        public EngageChatException(int status, string code) : base("Chat refused: " + code + " (" + status + ")")
        {
            Status = status;
            Code = code;
        }
    }

    internal static class ChatJson
    {
        public static string Text(Dictionary<string, object> json, string key) => json.GetValueOrDefault(key) as string;

        public static long Number(Dictionary<string, object> json, string key)
        {
            var value = json.GetValueOrDefault(key);
            return value is long whole ? whole : value is double part ? (long)part : 0;
        }

        public static Dictionary<string, object> Map(Dictionary<string, object> json, string key) => json.GetValueOrDefault(key) as Dictionary<string, object>;

        public static IEnumerable<Dictionary<string, object>> Maps(Dictionary<string, object> json, string key)
        {
            if (!(json.GetValueOrDefault(key) is List<object> list)) yield break;
            foreach (var item in list)
                if (item is Dictionary<string, object> map) yield return map;
        }
    }
}
