using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace FtEngage
{
    public sealed class EngageChatTopic
    {
        public string Id;
        public string Title;
        public string Hint;
    }

    /// <summary>What the project has switched on. Hide what is false.</summary>
    public sealed class EngageChatFeatures
    {
        public bool Reactions;
        public bool Tickets;
        public bool Help;
        public bool Mute;
        public bool EmailCopy;
        public List<EngageChatTopic> Topics = new List<EngageChatTopic>();
        public List<string> MutedChats = new List<string>();
    }

    public sealed class EngageTicket
    {
        public string Id;
        public string Number;
        public string Subject;
        public string Status;
        public string ConversationId;
        public DateTimeOffset? DueAt;
    }

    public sealed class EngageHelpArticle
    {
        public string Id;
        public string Title;
        public string Topic;
        public string Summary;
        /// <summary>Empty in lists. HelpArticleAsync fills it.</summary>
        public string Body;

        internal static EngageHelpArticle From(Dictionary<string, object> json) => new EngageHelpArticle
        {
            Id = ChatJson.Text(json, "id"),
            Title = ChatJson.Text(json, "title"),
            Topic = ChatJson.Text(json, "topic"),
            Summary = ChatJson.Text(json, "summary"),
            Body = ChatJson.Text(json, "body") ?? "",
        };
    }

    public sealed partial class EngageChat
    {
        public async Task<EngageChatFeatures> FeaturesAsync()
        {
            var answer = await Call("GET", "/v1/chat/state", null);
            var json = ChatJson.Map(answer, "features") ?? new Dictionary<string, object>();
            bool On(string key) => json.GetValueOrDefault(key) is bool on && on;
            return new EngageChatFeatures
            {
                Reactions = On("reactions"),
                Tickets = On("tickets"),
                Help = On("help"),
                Mute = On("mute"),
                EmailCopy = On("emailCopy"),
                Topics = ChatJson.Maps(json, "topics")
                    .Select(t => new EngageChatTopic { Id = ChatJson.Text(t, "id"), Title = ChatJson.Text(t, "title"), Hint = ChatJson.Text(t, "hint") }).ToList(),
                MutedChats = json.GetValueOrDefault("mutedChats") is List<object> muted ? muted.OfType<string>().ToList() : new List<string>(),
            };
        }

        /// <summary>Puts the player's reaction on a message, or removes it when emoji is null.</summary>
        public async Task ReactAsync(string messageId, string emoji)
        {
            var path = "/v1/chat/messages/" + Uri.EscapeDataString(messageId) + "/reaction";
            var answer = emoji == null
                ? await Call("DELETE", path, null)
                : await Call("PUT", path, new Dictionary<string, object> { { "emoji", emoji } });
            var message = ChatJson.Map(answer, "message");
            if (message != null) Merge(new[] { message });
            Raise();
        }

        /// <summary>Stops, or restarts, this chat's notifications on this device.</summary>
        public async Task SetMutedAsync(bool muted)
        {
            if (Conversation == null) return;
            await Call("PUT", "/v1/chat/conversations/" + Uri.EscapeDataString(Conversation.Id) + "/mute", new Dictionary<string, object> { { "muted", muted } });
        }

        /// <summary>Emails this chat to the address on record. Needs a signed in player.</summary>
        public async Task EmailCopyAsync()
        {
            if (Conversation == null) return;
            await Call("POST", "/v1/chat/conversations/" + Uri.EscapeDataString(Conversation.Id) + "/email", new Dictionary<string, object>());
        }

        /// <summary>The newest tickets the team raised on this player's chats.</summary>
        public async Task<List<EngageTicket>> TicketsAsync()
        {
            var answer = await Call("GET", "/v1/chat/tickets", null);
            return ChatJson.Maps(answer, "tickets").Select(t => new EngageTicket
            {
                Id = ChatJson.Text(t, "id"),
                Number = t.GetValueOrDefault("number")?.ToString(),
                Subject = ChatJson.Text(t, "subject"),
                Status = ChatJson.Text(t, "status"),
                ConversationId = ChatJson.Text(t, "conversationId"),
                DueAt = DateTimeOffset.TryParse(ChatJson.Text(t, "dueAt"), System.Globalization.CultureInfo.InvariantCulture,
                    System.Globalization.DateTimeStyles.AssumeUniversal, out var due) ? due : (DateTimeOffset?)null,
            }).ToList();
        }

        /// <summary>Published help articles: the most read, or those that match the search.</summary>
        public async Task<List<EngageHelpArticle>> HelpAsync(string search = null)
        {
            var query = string.IsNullOrWhiteSpace(search) ? "" : "?q=" + Uri.EscapeDataString(search.Trim());
            var answer = await Call("GET", "/v1/chat/help" + query, null);
            return ChatJson.Maps(answer, query == "" ? "mostRead" : "articles").Select(EngageHelpArticle.From).ToList();
        }

        public async Task<EngageHelpArticle> HelpArticleAsync(string id) =>
            EngageHelpArticle.From(await Call("GET", "/v1/chat/help/" + Uri.EscapeDataString(id), null));

        public async Task HelpFeedbackAsync(string id, bool helpful) =>
            await Call("POST", "/v1/chat/help/" + Uri.EscapeDataString(id) + "/feedback", new Dictionary<string, object> { { "helpful", helpful } });
    }
}
