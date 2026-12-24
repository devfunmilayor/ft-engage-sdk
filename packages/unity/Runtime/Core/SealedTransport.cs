using System;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace FtEngage
{
    /// <summary>Seals every call on top of TLS. A server without a key gets plain calls, any other failure sends nothing.</summary>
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
        private ServerKey key;
        private bool plain;

        public SealedTransport(ITransport inner, Uri endpoint, Func<DateTimeOffset> clock = null)
        {
            this.inner = inner;
            this.endpoint = endpoint.ToString().TrimEnd('/');
            this.clock = clock ?? (() => DateTimeOffset.UtcNow);
        }

        public Task<EngageResponse> SendAsync(string method, Uri url, IDictionary<string, string> headers, string body) => Send(method, url, headers, body, false);

        private async Task<ServerKey> Load()
        {
            var res = await inner.SendAsync("GET", new Uri(endpoint + "/v1/envelope/key"), new Dictionary<string, string>(), null);
            if (res.Status == 404) return null;
            var json = Json.ReadObject(res.Body);
            if (res.Status != 200 || json == null) throw new InvalidOperationException("envelope_key");
            var skew = json.TryGetValue("now", out var now) && now is long server ? server - clock().ToUnixTimeMilliseconds() : 0;
            return new ServerKey { Kid = (string)json["kid"], Bytes = Convert.FromBase64String((string)json["publicKey"]), Skew = skew };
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
            if (res.Status != 200 || wire == null || !wire.ContainsKey("ct"))
            {
                var code = wire != null && wire.TryGetValue("error", out var error) ? error as string : null;
                if (!retried && (code == "stale_request" || code == "invalid_envelope")) return await Send(method, url, headers, body, true);
                return res;
            }
            var answer = Json.ReadObject(call.Open((string)wire["iv"], (string)wire["ct"]));
            var text = answer.TryGetValue("x", out var raw) && raw is string s ? s : Json.Write(answer.TryGetValue("b", out var b) && b != null ? b : new Dictionary<string, object>());
            return new EngageResponse((int)(long)answer["s"], text);
        }
    }
}
