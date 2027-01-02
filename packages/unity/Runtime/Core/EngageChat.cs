using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace FtEngage
{
    public sealed partial class EngageClient
    {
        /// <summary>
        /// Support chat for this player. It draws nothing: show Messages in your own UI. Pass userHash when your
        /// project asks for a signed identity. Call its methods from one thread, as for the client.
        /// </summary>
        public EngageChat Chat(string chatKey, string name = null, string email = null, string userHash = null, long? userHashExpiresAt = null,
            IEngageSocketFactory sockets = null)
        {
            if (string.IsNullOrEmpty(chatKey) || !chatKey.StartsWith("ck_", StringComparison.Ordinal))
                throw new ArgumentException("Chat uses a chat key (ck_...).");
            Rules.Identity(UserId ?? "anonymous", null, null, null, userHash, userHashExpiresAt);
            return new EngageChat(this, chatKey, name, email, userHash, userHashExpiresAt, sockets ?? new ClientSocketFactory());
        }

        internal Task<EngageResponse> SendRaw(string method, string path, Dictionary<string, string> headers, string body) =>
            transport.SendAsync(method, new Uri(endpoint + path), headers, body);

        internal string Secret => deviceSecret;

        internal Uri LiveAddress => new Uri("ws" + endpoint.Substring("http".Length) + "/v1/graphql/ws");

        internal Uri Live => config.LiveEndpoint == null ? LiveAddress : new Uri(config.LiveEndpoint);

        internal Task<SealedStream> LiveSeal() => transport is SealedTransport sealing ? sealing.StreamAsync() : Task.FromResult<SealedStream>(null);
    }

    public sealed partial class EngageChat
    {
        private readonly EngageClient client;
        private readonly string chatKey;
        private readonly string name;
        private readonly string email;
        private readonly string userHash;
        private readonly long? userHashExpiresAt;
        private readonly IEngageSocketFactory sockets;
        private readonly List<EngageChatMessage> messages = new List<EngageChatMessage>();
        private readonly List<Dictionary<string, object>> outbox = new List<Dictionary<string, object>>();
        private string token;
        private DateTimeOffset expires;
        private string owner;
        private bool sending;

        internal EngageChat(EngageClient client, string chatKey, string name, string email, string userHash, long? userHashExpiresAt, IEngageSocketFactory sockets)
        {
            this.client = client;
            this.chatKey = chatKey;
            this.name = name;
            this.email = email;
            this.userHash = userHash;
            this.userHashExpiresAt = userHashExpiresAt;
            this.sockets = sockets;
        }

        /// <summary>Raised after messages, the conversation or the team's typing changed.</summary>
        public event Action Changed;

        /// <summary>The chat on screen, or null before the first message.</summary>
        public EngageConversation Conversation { get; private set; }

        /// <summary>Messages of this chat, oldest first.</summary>
        public IReadOnlyList<EngageChatMessage> Messages => messages;

        /// <summary>Who is typing, or null.</summary>
        public string Typing { get; private set; }

        /// <summary>Messages written but not yet accepted by the server.</summary>
        public int Waiting => outbox.Count;

        /// <summary>Opens the chat, reads what is new and sends anything waiting. Call it when your chat screen appears.</summary>
        public async Task RefreshAsync()
        {
            await Open(false);
            if (Conversation != null) await Read(Conversation.Id, messages.Count == 0 ? 0 : messages[messages.Count - 1].Seq);
            await Flush();
            Raise();
        }

        /// <summary>
        /// Sends a text. With no connection it is kept and sent again by the next call or RefreshAsync. A refusal
        /// from the server throws EngageChatException and the message is dropped.
        /// </summary>
        public Task SendAsync(string text, string replyTo = null, string topicId = null)
        {
            if (string.IsNullOrWhiteSpace(text)) throw new ArgumentException("A message needs some text.");
            var message = new Dictionary<string, object> { { "clientId", Guid.NewGuid().ToString("N") }, { "kind", "text" }, { "body", text } };
            if (replyTo != null) message["replyTo"] = replyTo;
            // Only a new chat takes a topic.
            if (topicId != null && (Conversation == null || Conversation.Ended)) message["topicId"] = topicId;
            outbox.Add(message);
            return Flush();
        }

        /// <summary>Marks everything shown as read. Call it while your chat screen shows the newest message.</summary>
        public async Task MarkReadAsync()
        {
            if (Conversation == null || messages.Count == 0) return;
            await Call("POST", "/v1/chat/read", new Dictionary<string, object> { { "conversationId", Conversation.Id }, { "seq", messages[messages.Count - 1].Seq } });
        }

        public Task TalkToPersonAsync() => Act("/v1/chat/handoff", null);

        public Task EndAsync() => Act("/v1/chat/end", null);

        /// <summary>Rates an ended chat from 1 to 5.</summary>
        public Task RateAsync(int rating, string comment = null)
        {
            if (rating < 1 || rating > 5) throw new ArgumentOutOfRangeException(nameof(rating));
            var body = new Dictionary<string, object> { { "rating", rating } };
            if (comment != null) body["comment"] = comment;
            return Act("/v1/chat/rating", body);
        }

        /// <summary>Leaves an ended chat, so that the next message starts a new one.</summary>
        public void StartNewChat()
        {
            if (Conversation == null || !Conversation.Ended) return;
            StopListening();
            Conversation = null;
            messages.Clear();
            fresh = true;
            Raise();
        }

        private bool fresh;

        private async Task Act(string path, Dictionary<string, object> body)
        {
            if (Conversation == null) return;
            body = body ?? new Dictionary<string, object>();
            body["conversationId"] = Conversation.Id;
            var answer = await Call("POST", path, body);
            var next = ChatJson.Map(answer, "conversation");
            if (next != null) Take(EngageConversation.From(next));
            Raise();
        }

        private async Task Flush()
        {
            if (sending) return;
            sending = true;
            try
            {
                while (outbox.Count > 0)
                {
                    await Open(false);
                    var body = new Dictionary<string, object>(outbox[0]);
                    if (Conversation != null && !Conversation.Ended) body["conversationId"] = Conversation.Id;
                    if (name != null) body["name"] = name;
                    if (email != null) body["email"] = email;
                    Dictionary<string, object> answer;
                    try { answer = await Call("POST", "/v1/chat/messages", body); }
                    catch (EngageChatException refused) when (refused.Status >= 400 && refused.Status < 500 && refused.Status != 401 && refused.Status != 402 && refused.Status != 408 && refused.Status != 429)
                    {
                        outbox.RemoveAt(0);
                        throw;
                    }
                    outbox.RemoveAt(0);
                    var conversation = ChatJson.Map(answer, "conversation");
                    if (conversation != null)
                    {
                        var next = EngageConversation.From(conversation);
                        if (Conversation?.Id != next.Id) messages.Clear();
                        Conversation = next;
                        fresh = false;
                    }
                    Merge(ChatJson.Maps(answer, "messages"));
                    Raise();
                }
            }
            catch (EngageChatException) { throw; }
            catch (Exception)
            {
                // No connection: the message stays and goes with the next call.
            }
            finally { sending = false; }
        }

        private async Task Read(string conversationId, long since)
        {
            var path = "/v1/chat/messages?conversationId=" + Uri.EscapeDataString(conversationId) + (since > 0 ? "&since=" + since : "");
            var answer = await Call("GET", path, null);
            // A new chat was started while this was on its way.
            if (Conversation?.Id != conversationId) return;
            var conversation = ChatJson.Map(answer, "conversation");
            if (conversation != null) Take(EngageConversation.From(conversation));
            Merge(ChatJson.Maps(answer, "messages"));
        }

        /// <summary>A reply can arrive after the live updates it caused, so an older state never replaces a newer one.</summary>
        private void Take(EngageConversation next)
        {
            if (Conversation != null && Conversation.Id == next.Id && Rank(next.State) < Rank(Conversation.State)) return;
            Conversation = next;
        }

        private static int Rank(string state) => state == "bot" ? 0 : state == "queued" ? 1 : state == "agent" ? 2 : 3;

        private void Merge(IEnumerable<Dictionary<string, object>> incoming)
        {
            foreach (var message in incoming.Select(EngageChatMessage.From))
            {
                var at = messages.FindIndex(m => m.Id == message.Id);
                if (at >= 0) messages[at] = message;
                else messages.Add(message);
            }
            messages.Sort((a, b) => a.Seq.CompareTo(b.Seq));
        }

        private void Raise() => Changed?.Invoke();

        private async Task Open(bool force)
        {
            var who = client.InstallId + "|" + client.UserId;
            if (owner != who)
            {
                if (owner != null)
                {
                    // Another player on this device: nothing of the last one stays.
                    StopListening();
                    Conversation = null;
                    messages.Clear();
                    outbox.Clear();
                    fresh = false;
                }
                owner = who;
                token = null;
            }
            if (!force && token != null && expires - client.Now > TimeSpan.FromMinutes(5)) return;
            var body = new Dictionary<string, object> { { "installId", client.InstallId }, { "notify", true } };
            if (client.UserId != null) body["userId"] = client.UserId;
            if (userHash != null) body["userHash"] = userHash;
            if (userHashExpiresAt.HasValue) body["userHashExpiresAt"] = userHashExpiresAt.Value;
            var headers = new Dictionary<string, string>
            {
                { "authorization", "Bearer " + chatKey },
                { "content-type", "application/json" },
                { "x-engage-device-secret", client.Secret },
            };
            var response = await client.SendRaw("POST", "/v1/chat/session", headers, Json.Write(body));
            var answer = Json.ReadObject(response.Body) ?? new Dictionary<string, object>();
            if (response.Status != 200) throw new EngageChatException(response.Status, ChatJson.Text(answer, "error") ?? "session_failed");
            token = ChatJson.Text(answer, "token");
            expires = DateTimeOffset.Parse(ChatJson.Text(answer, "expiresAt"), System.Globalization.CultureInfo.InvariantCulture);
            if (Conversation == null && !fresh)
            {
                var open = ChatJson.Maps(answer, "conversations").Select(EngageConversation.From).FirstOrDefault(c => !c.Ended);
                if (open != null) Conversation = open;
            }
        }

        private async Task<Dictionary<string, object>> Call(string method, string path, Dictionary<string, object> body, bool retried = false)
        {
            await Open(false);
            var headers = new Dictionary<string, string> { { "authorization", "Bearer " + token } };
            if (body != null) headers["content-type"] = "application/json";
            var response = await client.SendRaw(method, path, headers, body == null ? null : Json.Write(body));
            var answer = Json.ReadObject(response.Body) ?? new Dictionary<string, object>();
            if (response.Status == 401 && !retried)
            {
                await Open(true);
                return await Call(method, path, body, true);
            }
            if (response.Status >= 300) throw new EngageChatException(response.Status, ChatJson.Text(answer, "error") ?? "failed");
            return answer;
        }
    }
}
