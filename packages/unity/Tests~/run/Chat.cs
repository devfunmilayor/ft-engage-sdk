using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using FtEngage;

internal sealed class ChatServer : ITransport
{
    public readonly FakeApi Api = new FakeApi();
    public readonly List<Dictionary<string, object>> Sent = new List<Dictionary<string, object>>();
    public int Sessions;
    public int Unauthorized;
    public int MessageStatus = 200;

    public ChatServer() => Api.Answer = Answer;

    /// <summary>Set to hold back the next read of messages, as a slow network would.</summary>
    public TaskCompletionSource<bool> HoldRead;

    public async Task<EngageResponse> SendAsync(string method, Uri url, IDictionary<string, string> headers, string body)
    {
        var hold = method == "GET" && url.AbsolutePath == "/v1/chat/messages" ? HoldRead : null;
        if (hold != null) await hold.Task;
        return await Api.SendAsync(method, url, headers, body);
    }

    private static string Conversation(string state) => "{\"id\":\"c1\",\"state\":\"" + state + "\",\"lastSeq\":2}";

    public static string Message(int seq, string author, string body) =>
        "{\"id\":\"m" + seq + "\",\"seq\":" + seq + ",\"author\":\"" + author + "\",\"body\":\"" + body + "\",\"at\":\"2027-01-01T10:00:00.000Z\"}";

    private EngageResponse Answer(Sent call)
    {
        if (call.Path == "/v1/chat/session")
        {
            Sessions++;
            return new EngageResponse(200, "{\"token\":\"t" + Sessions + "\",\"expiresAt\":\"2099-01-01T00:00:00.000Z\",\"conversations\":[]}");
        }
        if (!call.Path.StartsWith("/v1/chat/")) return new EngageResponse(200, "{}");
        if (Unauthorized > 0)
        {
            Unauthorized--;
            return new EngageResponse(401, "{\"error\":\"unauthorized\"}");
        }
        if (call.Path == "/v1/chat/messages" && call.Method == "POST")
        {
            if (MessageStatus != 200) return new EngageResponse(MessageStatus, "{\"error\":\"refused\"}");
            Sent.Add(call.Body);
            return new EngageResponse(200, "{\"conversation\":" + Conversation("bot") + ",\"messages\":[" + Message(1, "customer", "hi") + "," + Message(2, "bot", "hello") + "]}");
        }
        if (call.Path == "/v1/chat/messages")
            return new EngageResponse(200, "{\"conversation\":" + Conversation("ended") + ",\"messages\":[" + Message(2, "bot", "hello") + "]}");
        if (call.Path == "/v1/chat/state")
            return new EngageResponse(200, "{\"features\":{\"reactions\":true,\"tickets\":true,\"mute\":true,\"topics\":[{\"id\":\"t1\",\"title\":\"Payments\"}],\"mutedChats\":[\"c1\"]}}");
        if (call.Path.EndsWith("/reaction"))
            return new EngageResponse(200, "{\"message\":" + Message(2, "bot", "hello").TrimEnd('}') + ",\"reactions\":" + (call.Method == "PUT" ? "[{\"emoji\":\"ok\",\"by\":\"customer\"}]" : "[]") + "}}");
        if (call.Path == "/v1/chat/tickets")
            return new EngageResponse(200, "{\"tickets\":[{\"id\":\"k1\",\"number\":12,\"subject\":\"Coins\",\"status\":\"open\",\"conversationId\":\"c1\",\"dueAt\":\"2027-02-01T00:00:00Z\"}]}");
        if (call.Path == "/v1/chat/help")
            return new EngageResponse(200, "{\"mostRead\":[{\"id\":\"h1\",\"title\":\"Refunds\"}],\"articles\":[]}");
        if (call.Path == "/v1/chat/help/h1") return new EngageResponse(200, "{\"id\":\"h1\",\"title\":\"Refunds\",\"body\":\"Text\"}");
        if (call.Path == "/v1/chat/handoff") return new EngageResponse(200, "{\"conversation\":" + Conversation("queued") + "}");
        if (call.Path == "/v1/chat/end") return new EngageResponse(200, "{\"conversation\":" + Conversation("ended") + "}");
        return new EngageResponse(200, "{}");
    }
}

/// <summary>A live socket whose far end is written with .NET's own primitives, so it checks the SDK's sealing.</summary>
internal sealed class FakeSocket : IEngageSocket, IEngageSocketFactory
{
    private const string Label = "ft-engage-envelope-v1";
    public readonly List<Dictionary<string, object>> Received = new List<Dictionary<string, object>>();
    public readonly Queue<string> Events = new Queue<string>();
    private readonly Queue<string> outgoing = new Queue<string>();
    private readonly ECDiffieHellman server;
    private byte[] up;
    private byte[] down;
    private string epk;
    private long read;
    private long written;

    public FakeSocket(ECDiffieHellman server = null) => this.server = server;

    public Task<IEngageSocket> ConnectAsync(Uri url, string protocol) => Task.FromResult<IEngageSocket>(this);

    public Task SendAsync(string text)
    {
        if (server != null && up == null)
        {
            epk = (string)Json.ReadObject(text)["epk"];
            var point = Convert.FromBase64String(epk);
            using var theirs = ECDiffieHellman.Create(new ECParameters { Curve = ECCurve.NamedCurves.nistP256, Q = new ECPoint { X = point[1..33], Y = point[33..65] } });
            var shared = server.DeriveRawSecretAgreement(theirs.PublicKey);
            up = HKDF.DeriveKey(HashAlgorithmName.SHA256, shared, 32, Encoding.UTF8.GetBytes(Label), Encoding.UTF8.GetBytes("k1|ws-up"));
            down = HKDF.DeriveKey(HashAlgorithmName.SHA256, shared, 32, Encoding.UTF8.GetBytes(Label), Encoding.UTF8.GetBytes("k1|ws-down"));
            outgoing.Enqueue("ready");
            return Task.CompletedTask;
        }
        var frame = Json.ReadObject(server == null ? text : Open(text));
        Received.Add(frame);
        if ((string)frame["type"] == "connection_init") Push("{\"type\":\"connection_ack\"}");
        if ((string)frame["type"] == "subscribe")
            while (Events.Count > 0) Push("{\"type\":\"next\",\"id\":\"1\",\"payload\":{\"data\":{\"chatEvents\":" + Events.Dequeue() + "}}}");
        return Task.CompletedTask;
    }

    public Task<string> ReceiveAsync() => Task.FromResult(outgoing.Count > 0 ? outgoing.Dequeue() : null);

    public void Dispose() { }

    private byte[] Nonce(long n)
    {
        var iv = new byte[12];
        for (var i = 0; i < 8; i++) iv[11 - i] = (byte)(n >> (8 * i));
        return iv;
    }

    private string Open(string frame)
    {
        var data = Convert.FromBase64String(frame);
        var clear = new byte[data.Length - 16];
        var n = read++;
        using (var gcm = new AesGcm(up, 16)) gcm.Decrypt(Nonce(n), data[..^16], data[^16..], clear, Encoding.UTF8.GetBytes(Label + "|ws-up|k1|" + epk + "|" + n));
        var length = (clear[0] << 24) | (clear[1] << 16) | (clear[2] << 8) | clear[3];
        return Encoding.UTF8.GetString(clear, 4, length);
    }

    private void Push(string message)
    {
        if (server == null)
        {
            outgoing.Enqueue(message);
            return;
        }
        var bytes = Encoding.UTF8.GetBytes(message);
        var size = 256;
        while (size < bytes.Length + 4) size *= 2;
        var plain = new byte[size];
        for (var i = 0; i < 4; i++) plain[i] = (byte)(bytes.Length >> (24 - 8 * i));
        bytes.CopyTo(plain, 4);
        var n = written++;
        var sealed_ = new byte[size];
        var tag = new byte[16];
        using (var gcm = new AesGcm(down, 16)) gcm.Encrypt(Nonce(n), plain, sealed_, tag, Encoding.UTF8.GetBytes(Label + "|ws-down|k1|" + epk + "|" + n));
        outgoing.Enqueue(Convert.ToBase64String(sealed_.Concat(tag).ToArray()));
    }
}

internal static partial class Program
{
    private static async Task Chats()
    {        await Test("a slow read does not bring back the chat that was left", async () =>
        {
            var server = new ChatServer();
            var chat = Client(new MemoryStore(), server).Chat("ck_test_abc");
            await chat.SendAsync("hi");
            await chat.EndAsync();
            server.HoldRead = new TaskCompletionSource<bool>();
            var refreshing = chat.RefreshAsync();
            chat.StartNewChat();
            server.HoldRead.SetResult(true);
            await refreshing;
            Check(chat.Conversation == null && chat.Messages.Count == 0, "stays new");
        });
        await Test("a message the server timed out on is sent again", async () =>
        {
            var server = new ChatServer { MessageStatus = 408 };
            var chat = Client(new MemoryStore(), server).Chat("ck_test_abc");
            try { await chat.SendAsync("hi"); }
            catch (EngageChatException) { }
            Check(chat.Waiting == 1, "kept");
            server.MessageStatus = 200;
            await chat.RefreshAsync();
            Check(chat.Waiting == 0 && server.Sent.Count == 1, "sent");
        });

        await Test("chat sends, reads the reply, hands over, ends and starts again", async () =>
        {
            var server = new ChatServer();
            var chat = Client(new MemoryStore(), server).Chat("ck_test_abc", name: "Ada");
            await chat.SendAsync("hi");
            Check(server.Sent.Count == 1 && (string)server.Sent[0]["body"] == "hi" && (string)server.Sent[0]["name"] == "Ada" && !server.Sent[0].ContainsKey("conversationId"), "first message");
            var session = server.Api.To("/v1/chat/session").Single();
            Check(session.Headers["authorization"] == "Bearer ck_test_abc" && session.Headers["x-engage-device-secret"].Length == 64, "session");
            Check(chat.Messages.Count == 2 && chat.Messages[1].Author == "bot" && chat.Conversation.State == "bot" && chat.Waiting == 0, "reply");
            await chat.TalkToPersonAsync();
            Check(chat.Conversation.State == "queued", "queued");
            await chat.MarkReadAsync();
            Check((long)server.Api.To("/v1/chat/read").Single().Body["seq"] == 2, "read mark");
            await chat.EndAsync();
            await chat.RateAsync(5, "good");
            Check(chat.Conversation.Ended && server.Api.To("/v1/chat/rating").Count == 1, "ended and rated");
            chat.StartNewChat();
            Check(chat.Conversation == null && chat.Messages.Count == 0, "new chat");
        });

        await Test("a message waits while offline, and a refused one is dropped", async () =>
        {
            var server = new ChatServer();
            var chat = Client(new MemoryStore(), server).Chat("ck_test_abc");
            server.Api.Offline = true;
            await chat.SendAsync("hi");
            Check(chat.Waiting == 1, "kept");
            server.Api.Offline = false;
            await chat.RefreshAsync();
            Check(chat.Waiting == 0 && server.Sent.Count == 1, "sent later");
            server.MessageStatus = 400;
            var refused = false;
            try { await chat.SendAsync("again"); }
            catch (EngageChatException e) { refused = e.Code == "refused"; }
            Check(refused && chat.Waiting == 0, "dropped");
        });

        await Test("an expired session is renewed once, and another player starts clean", async () =>
        {
            var server = new ChatServer();
            var client = Client(new MemoryStore(), server);
            var chat = client.Chat("ck_test_abc");
            await chat.SendAsync("hi");
            server.Unauthorized = 1;
            await chat.TalkToPersonAsync();
            Check(server.Sessions == 2 && chat.Conversation.State == "queued", "renewed");
            client.Identify("someone-else");
            await chat.RefreshAsync();
            Check(server.Sessions == 3 && chat.Messages.Count == 0 && chat.Conversation == null, "clean");
            Check(Refused(() => client.Chat("pk_test_abc")), "wrong key");
        });

        await Test("topics, reactions, mute, email copy, tickets and help use their own routes", async () =>
        {
            var server = new ChatServer();
            var chat = Client(new MemoryStore(), server).Chat("ck_test_abc");
            var features = await chat.FeaturesAsync();
            Check(features.Reactions && features.Mute && !features.EmailCopy && features.Topics.Single().Title == "Payments" && features.MutedChats.Single() == "c1", "features");
            await chat.SendAsync("hi", topicId: "t1");
            await chat.SendAsync("more", topicId: "t1");
            Check((string)server.Sent[0]["topicId"] == "t1" && !server.Sent[1].ContainsKey("topicId"), "topic on a new chat only");
            await chat.ReactAsync("m2", "ok");
            Check(chat.Messages[1].Reactions.Single().Mine, "reacted");
            await chat.ReactAsync("m2", null);
            Check(chat.Messages[1].Reactions.Count == 0 && server.Api.To("/v1/chat/messages/m2/reaction").Last().Method == "DELETE", "removed");
            await chat.SetMutedAsync(true);
            await chat.EmailCopyAsync();
            Check(server.Api.To("/v1/chat/conversations/c1/mute").Single().Method == "PUT" && server.Api.To("/v1/chat/conversations/c1/email").Count == 1, "mute and email");
            var ticket = (await chat.TicketsAsync()).Single();
            Check(ticket.Number == "12" && ticket.DueAt.Value.Month == 2, "tickets");
            Check((await chat.HelpAsync()).Single().Id == "h1" && (await chat.HelpAsync("refund")).Count == 0, "help lists");
            Check((await chat.HelpArticleAsync("h1")).Body == "Text", "article");
            await chat.HelpFeedbackAsync("h1", true);
            Check((bool)server.Api.To("/v1/chat/help/h1/feedback").Single().Body["helpful"], "feedback");
        });

        await Test("live replies and typing arrive", async () =>
        {
            var socket = new FakeSocket();
            var chat = Client(new MemoryStore(), new ChatServer()).Chat("ck_test_abc", sockets: socket);
            await chat.SendAsync("hi");
            socket.Events.Enqueue("{\"type\":\"typing\",\"on\":true,\"name\":\"Bo\"}");
            socket.Events.Enqueue("{\"type\":\"message\",\"message\":" + ChatServer.Message(3, "agent", "on it") + "}");
            var typed = false;
            chat.Changed += () => typed |= chat.Typing == "Bo";
            await chat.ListenAsync();
            Check(typed && chat.Typing == null && chat.Messages.Last().Body == "on it", "events");
            Check((string)socket.Received[0]["type"] == "connection_init" && (string)((Dictionary<string, object>)socket.Received[0]["payload"])["chatToken"] == "t1", "signed in");
        });

        await Test("sealed live frames match .NET's own encryption", () =>
        {
            using var key = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
            var q = key.ExportParameters(false).Q;
            var stream = new SealedStream("k1", new byte[] { 4 }.Concat(q.X).Concat(q.Y).ToArray());
            var socket = new FakeSocket(key);
            socket.SendAsync(stream.Hello);
            Check(socket.ReceiveAsync().Result == "ready", "hello");
            socket.SendAsync(stream.Seal("{\"type\":\"connection_init\"}"));
            Check(stream.Open(socket.ReceiveAsync().Result) == "{\"type\":\"connection_ack\"}", "both ways");
            return Task.CompletedTask;
        });
    }
}
