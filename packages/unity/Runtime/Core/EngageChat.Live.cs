using System;
using System.Collections.Generic;
using System.IO;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace FtEngage
{
    /// <summary>One open socket carrying text frames.</summary>
    public interface IEngageSocket : IDisposable
    {
        Task SendAsync(string text);

        /// <summary>The next frame, or null once the socket has closed.</summary>
        Task<string> ReceiveAsync();
    }

    public interface IEngageSocketFactory
    {
        Task<IEngageSocket> ConnectAsync(Uri url, string protocol);
    }

    /// <summary>The .NET socket. Unity's WebGL player has none: pass your own factory there.</summary>
    public sealed class ClientSocketFactory : IEngageSocketFactory
    {
        public async Task<IEngageSocket> ConnectAsync(Uri url, string protocol)
        {
            var socket = new ClientWebSocket();
            socket.Options.AddSubProtocol(protocol);
            await socket.ConnectAsync(url, CancellationToken.None);
            return new Socket(socket);
        }

        private sealed class Socket : IEngageSocket
        {
            private readonly ClientWebSocket socket;
            private readonly byte[] buffer = new byte[8192];

            public Socket(ClientWebSocket socket) => this.socket = socket;

            public Task SendAsync(string text) =>
                socket.SendAsync(new ArraySegment<byte>(Encoding.UTF8.GetBytes(text)), WebSocketMessageType.Text, true, CancellationToken.None);

            public async Task<string> ReceiveAsync()
            {
                using (var frame = new MemoryStream())
                {
                    while (true)
                    {
                        var read = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), CancellationToken.None);
                        if (read.MessageType == WebSocketMessageType.Close) return null;
                        frame.Write(buffer, 0, read.Count);
                        if (read.EndOfMessage) return Encoding.UTF8.GetString(frame.ToArray());
                    }
                }
            }

            public void Dispose() => socket.Dispose();
        }
    }

    public sealed partial class EngageChat
    {
        private IEngageSocket socket;
        private int listening;

        /// <summary>
        /// Receives the team's replies as they happen, until the socket closes or StopListening. Call it when your
        /// chat screen appears, after there is a Conversation, and do not await it there. It is sealed like other calls.
        /// When it returns while the screen is still open, wait a few seconds and call it again.
        /// </summary>
        public async Task ListenAsync()
        {
            if (Conversation == null || Conversation.Ended) return;
            StopListening();
            var mine = listening;
            IEngageSocket open = null;
            try
            {
                await Open(false);
                var seal = await client.LiveSeal();
                open = await sockets.ConnectAsync(client.Live, "graphql-transport-ws");
                if (mine != listening) return;
                socket = open;
                if (seal != null)
                {
                    await open.SendAsync(seal.Hello);
                    // The server answers the hello before anything sealed.
                    if (await open.ReceiveAsync() == null) return;
                }
                Task Write(Dictionary<string, object> frame) => open.SendAsync(seal == null ? Json.Write(frame) : seal.Seal(Json.Write(frame)));
                await Write(new Dictionary<string, object> { { "type", "connection_init" }, { "payload", new Dictionary<string, object> { { "chatToken", token } } } });
                var since = messages.Count == 0 ? 0 : messages[messages.Count - 1].Seq;
                while (mine == listening)
                {
                    var raw = await open.ReceiveAsync();
                    if (raw == null || mine != listening) return;
                    var frame = Json.ReadObject(seal == null ? raw : seal.Open(raw));
                    if (frame == null) continue;
                    var type = ChatJson.Text(frame, "type");
                    if (type == "ping") await Write(new Dictionary<string, object> { { "type", "pong" } });
                    else if (type == "connection_ack")
                        await Write(new Dictionary<string, object>
                        {
                            { "id", "1" },
                            { "type", "subscribe" },
                            { "payload", new Dictionary<string, object>
                                {
                                    { "query", "subscription ($c: ID!, $s: Int) { chatEvents(conversationId: $c, since: $s) }" },
                                    { "variables", new Dictionary<string, object> { { "c", Conversation.Id }, { "s", since } } },
                                } },
                        });
                    else if (type == "next")
                    {
                        var payload = ChatJson.Map(frame, "payload");
                        var data = payload == null ? null : ChatJson.Map(payload, "data");
                        var e = data == null ? null : ChatJson.Map(data, "chatEvents");
                        if (e != null) OnEvent(e);
                    }
                    else if (type == "error" || type == "complete") return;
                }
            }
            catch (EngageChatException) { throw; }
            catch (Exception)
            {
                // The connection dropped: the caller listens again.
            }
            finally
            {
                if (socket == open) socket = null;
                open?.Dispose();
            }
        }

        public void StopListening()
        {
            listening++;
            socket?.Dispose();
            socket = null;
            Typing = null;
        }

        private void OnEvent(Dictionary<string, object> e)
        {
            var type = ChatJson.Text(e, "type");
            var conversation = ChatJson.Map(e, "conversation");
            if (conversation != null) Take(EngageConversation.From(conversation));
            if (type == "sync") Merge(ChatJson.Maps(e, "messages"));
            else if (type == "message")
            {
                var message = ChatJson.Map(e, "message");
                if (message == null) return;
                Merge(new[] { message });
                if (ChatJson.Text(message, "author") != "customer") Typing = null;
            }
            else if (type == "cursor" && Conversation != null)
            {
                Conversation.CustomerReadSeq = ChatJson.Number(e, "customerReadSeq");
                Conversation.AgentReadSeq = ChatJson.Number(e, "agentReadSeq");
            }
            else if (type == "typing")
                Typing = e.GetValueOrDefault("on") is bool on && on ? ChatJson.Text(e, "name") ?? Conversation?.AgentName ?? "The team" : null;
            Raise();
        }
    }
}
