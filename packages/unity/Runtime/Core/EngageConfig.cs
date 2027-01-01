using System;

namespace FtEngage
{
    public sealed class EngageConfig
    {
        public string PublicKey;
        public string Endpoint;
        /// <summary>The live socket address for chat, such as wss://live.example.com/v1/graphql/ws. Taken from Endpoint when empty.</summary>
        public string LiveEndpoint;
        /// <summary>"ios", "android" or "web". The Unity component fills it in.</summary>
        public string Platform;
        public string AppVersion;
        public string AppId;
        public string Timezone;
        public string Locale;
        public string DeviceModel;
        public bool RequireConsent;
        /// <summary>Fetch in-app messages and offer them to OnInApp.</summary>
        public bool InAppMessages = true;
        /// <summary>Seal calls on top of TLS, as the other SDKs do.</summary>
        public bool Encrypt = true;
        /// <summary>Never send plain: a server without a key fails the call. Off by default. Seals even if Encrypt is false.</summary>
        public bool RequireSealed;
        /// <summary>Server public keys (base64) the app accepts. Setting any also requires sealing. See docs/PROTOCOL.md.</summary>
        public string[] PinnedServerKeys;
        public int MaxQueue = 1000;
        public int FlushAt = 20;
        public TimeSpan SessionTimeout = TimeSpan.FromMinutes(30);
        public Func<DateTimeOffset> Clock = () => DateTimeOffset.UtcNow;
        /// <summary>Called when the server refused the identity proof, with the reason.</summary>
        public Action<string> OnIdentityRefused;

        internal Uri Check()
        {
            if (string.IsNullOrEmpty(PublicKey) || !PublicKey.StartsWith("pk_", StringComparison.Ordinal))
                throw new ArgumentException("Apps use a public key (pk_...). Never put a secret key in an app.");
            if (!Uri.TryCreate(Endpoint, UriKind.Absolute, out var url) || (url.Scheme != "https" && !url.IsLoopback))
                throw new ArgumentException("endpoint must be an https address.");
            if (Platform != "ios" && Platform != "android" && Platform != "web")
                throw new ArgumentException("platform is ios, android or web.");
            if (MaxQueue < 1) throw new ArgumentException("MaxQueue is at least 1.");
            return url;
        }
    }
}
