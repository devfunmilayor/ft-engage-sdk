using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace FtEngage
{
    /// <summary>
    /// Seals every call on top of TLS. A success that is not sealed is refused. A server without a key gets plain calls
    /// unless sealing is required; any other failure to get a key, or a key that is not pinned, sends nothing.
    /// </summary>
    public sealed class SealedTransport : ITransport
    {
        private sealed class ServerKey
        {
            public string Kid;
            public byte[] Bytes;
            public long Skew;
        }

        private readonly ITransport inner;
        private readonly string endpoint;
        private readonly Func<DateTimeOffset> clock;
        private readonly byte[][] pins;
        private readonly bool required;
        private ServerKey key;
        private bool plain;

        public SealedTransport(ITransport inner, Uri endpoint, Func<DateTimeOffset> clock = null, bool requireSealed = false, IEnumerable<string> pinnedServerKeys = null)
        {
            pins = (pinnedServerKeys ?? Enumerable.Empty<string>()).Select(Convert.FromBase64String).ToArray();
            required = requireSealed || pins.Length > 0;
            this.inner = inner;
            this.endpoint = endpoint.ToString().TrimEnd('/');
            this.clock = clock ?? (() => DateTimeOffset.UtcNow);
        }

        public Task<EngageResponse> SendAsync(string method, Uri url, IDictionary<string, string> headers, string body) => Send(method, url, headers, body, false);

        /// <summary>The sealing for one live socket, or null when the server has no key and sealing is not required.</summary>
        internal async Task<SealedStream> StreamAsync()
        {
            if (!plain && key == null)
            {
                key = await Load();
                plain = key == null;
            }
            return plain ? null : new SealedStream(key.Kid, key.Bytes);
        }

        private async Task<ServerKey> Load()
        {
            var res = await inner.SendAsync("GET", new Uri(endpoint + "/v1/envelope/key"), new Dictionary<string, string>(), null);
            if (res.Status == 404)
            {
                if (required) throw new InvalidOperationException("envelope_required");
                return null;
            }
            var json = Json.ReadObject(res.Body);
            if (res.Status != 200 || json == null) throw new InvalidOperationException("envelope_key");
            var skew = json.TryGetValue("now", out var now) && now is long server ? server - clock().ToUnixTimeMilliseconds() : 0;
            var bytes = Convert.FromBase64String((string)json["publicKey"]);
            if (pins.Length > 0 && !pins.Any(pin => pin.SequenceEqual(bytes))) throw new InvalidOperationException("envelope_key_not_pinned");
            return new ServerKey { Kid = (string)json["kid"], Bytes = bytes, Skew = skew };
        }

        private async Task<EngageResponse> Send(string method, Uri url, IDictionary<string, string> headers, string body, bool retried)
        {
            if (!plain && (key == null || retried))
            {
                key = await Load();
                plain = key == null;
            }
            if (plain) return await inner.SendAsync(method, url, headers, body);

            var used = key;
            var inside = new Dictionary<string, string>();
            foreach (var header in headers)
                if (!header.Key.Equals("content-type", StringComparison.OrdinalIgnoreCase)) inside[header.Key.ToLowerInvariant()] = header.Value;
            var now = clock().ToUnixTimeMilliseconds() + used.Skew;
            Func<SealedCall> make = () => SealedCall.Make(used.Kid, used.Bytes, method, url.PathAndQuery, inside, body, now);
#if UNITY_WEBGL && !UNITY_EDITOR
            var call = make();
#else
            var call = await Task.Run(make);
#endif
            var res = await inner.SendAsync("POST", new Uri(endpoint + "/v1/x"), new Dictionary<string, string> { { "content-type", "application/json" } }, call.Request);
            var wire = Json.ReadObject(res.Body);
            if (res.Status != 200 || wire == null || !wire.ContainsKey("ct") || !wire.ContainsKey("iv"))
            {
                var code = wire != null && wire.TryGetValue("error", out var error) ? error as string : null;
                if (!retried && (code == "stale_request" || code == "invalid_envelope")) return await Send(method, url, headers, body, true);
                // Only the server holding the key can seal an answer, so a success that is not sealed did not come from it.
                if (res.Status >= 200 && res.Status < 300) throw new InvalidOperationException("unsealed_reply");
                return res;
            }
            var answer = Json.ReadObject(call.Open((string)wire["iv"], (string)wire["ct"]));
            var text = answer.TryGetValue("x", out var raw) && raw is string s ? s : Json.Write(answer.TryGetValue("b", out var b) && b != null ? b : new Dictionary<string, object>());
            return new EngageResponse((int)(long)answer["s"], text);
        }
    }
}
