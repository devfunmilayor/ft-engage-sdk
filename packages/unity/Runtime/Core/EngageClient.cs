using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace FtEngage
{
    public enum ConsentState { Unknown, Granted, Denied }

    /// <summary>Call it from one thread. In Unity that is the main thread.</summary>
    public sealed partial class EngageClient
    {
        public const string SdkVersion = "unity-0.3.0";

        private const string InstallKey = "install_id";
        private const string UserKey = "user_id";
        private const string ConsentKey = "consent";
        private const string QueueKey = "queue";
        private const string IdentifyKey = "identify";
        private const string LogoutKey = "logout";
        private const string ReceiptsKey = "receipts";
        private const string RegisteredKey = "registered";
        private const string SessionKey = "session";
        private const string PushKey = "push";
        private const string DeviceSecretKey = "device_secret";

        private readonly EngageConfig config;
        private readonly IEngageStore store;
        private readonly ITransport transport;
        private readonly string endpoint;
        private readonly List<string> queue;
        private string screen;
        private int generation;
        private string deviceSecret;

        public string InstallId { get; private set; }
        public string UserId { get; private set; }
        public ConsentState Consent { get; private set; }
        public int Pending => queue.Count;
        internal DateTimeOffset Now => config.Clock();
        public bool CanCollect => Consent != ConsentState.Denied && (!config.RequireConsent || Consent == ConsentState.Granted);

        public EngageClient(EngageConfig config, IEngageStore store, ITransport transport)
        {
            var url = config.Check();
            this.config = config;
            this.store = store;
            var seal = config.Encrypt || config.RequireSealed || config.PinnedServerKeys?.Length > 0;
            this.transport = seal ? new SealedTransport(transport, url, config.Clock, config.RequireSealed, config.PinnedServerKeys) : transport;
            endpoint = url.ToString().TrimEnd('/');
            queue = (store.Get(QueueKey) ?? "").Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries).Where(line => Json.ReadObject(line) != null).ToList();
            InstallId = store.Get(InstallKey);
            if (InstallId == null) NewInstall();
            else deviceSecret = store.Get(DeviceSecretKey) ?? NewDeviceSecret();
            UserId = store.Get(UserKey);
            Consent = Enum.TryParse(store.Get(ConsentKey), out ConsentState saved) ? saved : ConsentState.Unknown;
            LoadInApp();
            linkWaiting = store.Get(WaitingLinkKey) != null;
        }

        private void NewInstall()
        {
            InstallId = "inst_" + RandomText(24);
            store.Set(InstallKey, InstallId);
            deviceSecret = NewDeviceSecret();
        }

        /// <summary>Only this device holds it. The public key and the install id can be read by others.</summary>
        private string NewDeviceSecret()
        {
            var secret = string.Concat(SealedCall.Random(32).Select(b => b.ToString("x2")));
            store.Set(DeviceSecretKey, secret);
            return secret;
        }

        private static string RandomText(int length)
        {
            const string letters = "0123456789abcdefghijklmnopqrstuvwxyz";
            return new string(SealedCall.Random(length).Select(b => letters[b % 36]).ToArray());
        }

        private static string Iso(DateTimeOffset at) => at.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);

        public void Track(string name, IDictionary<string, object> props = null, string screen = null, Revenue? revenue = null)
        {
            Rules.Name(name);
            Rules.Screen(screen);
            if (props != null) Rules.Props(props);
            if (revenue.HasValue) Rules.Earned(revenue.Value);
            Enqueue(name, props, screen ?? this.screen, revenue, config.Clock());
        }

        private void Enqueue(string name, IDictionary<string, object> props, string where, Revenue? revenue, DateTimeOffset at)
        {
            if (!CanCollect) return;
            var item = new Dictionary<string, object> { { "eventId", "evt_" + RandomText(24) }, { "name", name }, { "installId", InstallId }, { "at", Iso(at) } };
            if (UserId != null) item["userId"] = UserId;
            if (where != null) item["screen"] = where;
            if (revenue.HasValue) item["revenue"] = new Dictionary<string, object> { { "amount", revenue.Value.AmountMinor }, { "currency", revenue.Value.Currency } };
            if (props != null && props.Count > 0) item["props"] = new Dictionary<string, object>(props);
            queue.Add(Json.Write(item));
            if (queue.Count > config.MaxQueue) queue.RemoveRange(0, queue.Count - config.MaxQueue);
            SaveQueue();
            Match(name, where);
            if (config.FlushAt > 0 && queue.Count >= config.FlushAt) _ = FlushAsync();
        }

        private void SaveQueue() => store.Set(QueueKey, string.Join("\n", queue));

        /// <summary>Records that a screen appeared. Later events carry it.</summary>
        /// <summary>
        /// Says where a task of yours begins and ends, such as TaskStarted("renew_licence"), so that FT.Engage can show
        /// where people stop in it. Name the task, never the person or what they typed.
        /// </summary>
        public void TaskStarted(string task) => DeclareTask(task, "started");

        public void TaskFinished(string task) => DeclareTask(task, "finished");

        public void TaskFailed(string task) => DeclareTask(task, "failed");

        private void DeclareTask(string task, string state)
        {
            var name = (task ?? "").Trim();
            if (name.Length > 48) name = name.Substring(0, 48);
            if (name.Length > 0) Track("ft.task", new Dictionary<string, object> { { "task", name }, { "state", state } });
        }

        public void Screen(string name)
        {
            Rules.Screen(name);
            if (name == null || name == screen) return;
            var from = screen;
            screen = name;
            var props = new Dictionary<string, object> { { "sid", SessionId() } };
            if (from != null) props["from"] = from;
            Enqueue("screen.viewed", props, name, null, config.Clock());
        }

        public void Identify(string userId, string email = null, string phone = null, IDictionary<string, object> traits = null,
            IDictionary<string, bool> marketingConsent = null, string userHash = null, long? userHashExpiresAt = null)
        {
            Rules.Identity(userId, email, phone, traits, userHash, userHashExpiresAt);
            if (marketingConsent != null && marketingConsent.Keys.Any(k => k != "email" && k != "sms" && k != "whatsapp"))
                throw new ArgumentException("Marketing consent is for email, sms or whatsapp.");
            UserId = userId;
            store.Set(UserKey, userId);
            if (!CanCollect) return;
            var body = Json.ReadObject(store.Get(IdentifyKey));
            if (body == null || body["userId"] as string != userId) body = new Dictionary<string, object>();
            body["installId"] = InstallId;
            body["userId"] = userId;
            if (email != null) body["email"] = email;
            if (phone != null) body["phone"] = phone;
            if (traits != null && traits.Count > 0) body["traits"] = Merge(body, "traits", traits.ToDictionary(t => t.Key, t => t.Value));
            if (marketingConsent != null && marketingConsent.Count > 0)
                body["consent"] = Merge(body, "consent", marketingConsent.ToDictionary(c => c.Key, c => (object)(c.Value ? "granted" : "denied")));
            if (userHash != null)
            {
                body["userHash"] = userHash;
                body.Remove("userHashExpiresAt");
                if (userHashExpiresAt.HasValue) body["userHashExpiresAt"] = userHashExpiresAt.Value;
            }
            store.Set(IdentifyKey, Json.Write(body));
            _ = FlushAsync(true);
        }

        private static Dictionary<string, object> Merge(Dictionary<string, object> body, string field, Dictionary<string, object> next)
        {
            var merged = body.TryGetValue(field, out var old) && old is Dictionary<string, object> map ? map : new Dictionary<string, object>();
            foreach (var entry in next) merged[entry.Key] = entry.Value;
            return merged;
        }

        public void Logout()
        {
            var had = UserId != null || store.Get(IdentifyKey) != null;
            UserId = null;
            store.Delete(UserKey);
            store.Delete(IdentifyKey);
            if (!had || !CanCollect) return;
            store.Set(LogoutKey, "1");
            _ = FlushAsync(true);
        }

        /// <summary>Whether the app may collect at all. Denied also throws away everything not yet sent.</summary>
        public void SetConsent(bool granted)
        {
            Consent = granted ? ConsentState.Granted : ConsentState.Denied;
            store.Set(ConsentKey, Consent.ToString());
            if (granted)
            {
                BeginOrResume();
                _ = FlushAsync(true);
                return;
            }
            generation++;
            queue.Clear();
            foreach (var key in new[] { QueueKey, IdentifyKey, LogoutKey, ReceiptsKey, RegisteredKey }) store.Delete(key);
            ClearInApp(false);
            ClearLinks(false);
        }

        /// <summary>Keeps a consent receipt on the server, such as analytics or marketing_email. Sent again until accepted.</summary>
        public void RecordConsent(IDictionary<string, bool> purposes, string language = null)
        {
            Rules.Purposes(purposes);
            if (!CanCollect) return;
            var body = new Dictionary<string, object> { { "installId", InstallId }, { "purposes", new Dictionary<string, bool>(purposes) } };
            if (UserId != null) body["userId"] = UserId;
            if (language != null) body["language"] = language;
            var kept = Receipts();
            kept.Add(Json.Write(body));
            if (kept.Count > 20) kept.RemoveRange(0, kept.Count - 20);
            store.Set(ReceiptsKey, string.Join("\n", kept));
            _ = FlushAsync(true);
        }

        private List<string> Receipts() => (store.Get(ReceiptsKey) ?? "").Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries).ToList();

        /// <summary>
        /// Says whether the device may show notifications and, when granted, the push token your game got from Firebase
        /// or Apple. It is kept and sent with every registration. A token the server would refuse (not 20 to 4096
        /// characters) is left out. A call without a usable token keeps the one already stored, unless the status is
        /// denied. The token is sent only while granted.
        /// </summary>
        public void SetPush(string status, string token = null)
        {
            if (status != "granted" && status != "denied" && status != "unknown") throw new ArgumentException("status is granted, denied or unknown.");
            var push = new Dictionary<string, object> { { "status", status } };
            if (token != null && token.Length >= 20 && token.Length <= 4096) push["token"] = token;
            else if (token == null && status != "denied" && Json.ReadObject(store.Get(PushKey))?.GetValueOrDefault("token") is string kept) push["token"] = kept;
            store.Set(PushKey, Json.Write(push));
            _ = FlushAsync(true);
        }

        /// <summary>Unlinks and forgets this device. The next events come from a new install.</summary>
        public void Forget()
        {
            generation++;
            queue.Clear();
            UserId = null;
            screen = null;
            Consent = ConsentState.Unknown;
            // The push state belongs to the device, so a new install id keeps it.
            foreach (var key in new[] { QueueKey, UserKey, ConsentKey, IdentifyKey, LogoutKey, ReceiptsKey, RegisteredKey, SessionKey }) store.Delete(key);
            ClearInApp(true);
            ClearLinks(true);
            NewInstall();
        }
    }
}
