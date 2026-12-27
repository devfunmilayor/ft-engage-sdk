using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace FtEngage
{
    public sealed partial class EngageClient
    {
        private const int Batch = 50;

        private enum Outcome { Sent, Dropped, Retry }

        private Task<bool> running;
        private int failures;
        private DateTimeOffset retryAt = DateTimeOffset.MinValue;

        /// <summary>Sends what is waiting. True when nothing is left to retry. It never throws.</summary>
        public Task<bool> FlushAsync(bool force = false)
        {
            if (running != null && !running.IsCompleted) return running;
            if (!CanCollect || (!force && config.Clock() < retryAt)) return Task.FromResult(false);
            return running = Run();
        }

        private async Task<bool> Run()
        {
            var mine = generation;
            try
            {
                var done = await Register(mine) && await Unlink(mine) && await Link(mine) && await SendReceipts(mine) && await SendEvents(mine);
                if (done) failures = 0;
                // Attribution goes last and never holds events back.
                if (done && mine == generation) await SendSource(InstallSourceKey, mine);
                if (done && mine == generation) await SendSource(LinkSourceKey, mine);
                if (done && mine == generation) await SendLink(mine);
                return done;
            }
            catch (Exception)
            {
                Backoff();
                return false;
            }
        }

        private void Backoff()
        {
            failures++;
            retryAt = config.Clock().AddSeconds(Math.Min(300, 5 * Math.Pow(2, Math.Min(failures - 1, 6))));
        }

        private Task<EngageResponse> Post(string path, string body) => Request("POST", path, body);

        private Task<EngageResponse> Request(string method, string path, string body)
        {
            var headers = new Dictionary<string, string> { { "authorization", "Bearer " + config.PublicKey }, { "x-engage-device-secret", deviceSecret } };
            if (body != null) headers["content-type"] = "application/json";
            if (config.AppId != null) headers["x-engage-app"] = config.AppId;
            return transport.SendAsync(method, new Uri(endpoint + path), headers, body);
        }

        private Outcome Judge(EngageResponse res)
        {
            if (res.Status == 200 || res.Status == 201 || res.Status == 202) return Outcome.Sent;
            if (res.Status == 400 || res.Status == 422) return Outcome.Dropped;
            Backoff();
            return Outcome.Retry;
        }

        private async Task<bool> Register(int mine)
        {
            var push = Json.ReadObject(store.Get(PushKey));
            var pushStatus = push?.GetValueOrDefault("status") as string ?? "unknown";
            var pushToken = pushStatus == "granted" ? push?.GetValueOrDefault("token") as string : null;
            var body = new Dictionary<string, object> { { "installId", InstallId }, { "platform", config.Platform }, { "sdkVersion", SdkVersion }, { "pushStatus", pushStatus } };
            var optional = new[]
            {
                ("appVersion", config.AppVersion), ("appId", config.AppId), ("timezone", config.Timezone),
                ("locale", config.Locale), ("deviceModel", config.DeviceModel), ("pushToken", pushToken),
            };
            foreach (var (name, value) in optional)
                if (!string.IsNullOrEmpty(value)) body[name] = value;
            var text = Json.Write(body);
            if (store.Get(RegisteredKey) == text) return true;
            var outcome = Judge(await Post("/v1/register", text));
            if (mine != generation || outcome == Outcome.Retry) return false;
            store.Set(RegisteredKey, text);
            return true;
        }

        private async Task<bool> Unlink(int mine)
        {
            if (store.Get(LogoutKey) == null) return true;
            var outcome = Judge(await Post("/v1/logout", Json.Write(new Dictionary<string, object> { { "installId", InstallId } })));
            if (mine != generation || outcome == Outcome.Retry) return false;
            store.Delete(LogoutKey);
            return true;
        }

        private async Task<bool> Link(int mine)
        {
            var body = store.Get(IdentifyKey);
            if (body == null) return true;
            var res = await Post("/v1/identify", body);
            if (mine != generation) return false;
            var reason = res.Status == 401 ? Json.ReadObject(res.Body)?.GetValueOrDefault("error") as string : null;
            if (reason != null && reason.StartsWith("identity_", StringComparison.Ordinal))
            {
                if (store.Get(IdentifyKey) != body) return false;
                store.Delete(IdentifyKey);
                store.Delete(UserKey);
                UserId = null;
                config.OnIdentityRefused?.Invoke(reason);
                return true;
            }
            if (Judge(res) == Outcome.Retry) return false;
            if (store.Get(IdentifyKey) == body) store.Delete(IdentifyKey);
            return true;
        }

        private async Task<bool> SendReceipts(int mine)
        {
            foreach (var receipt in Receipts())
            {
                var outcome = Judge(await Post("/v1/consent", receipt));
                if (mine != generation || outcome == Outcome.Retry) return false;
                var left = Receipts();
                left.Remove(receipt);
                store.Set(ReceiptsKey, string.Join("\n", left));
            }
            return true;
        }

        private async Task<bool> SendEvents(int mine)
        {
            while (queue.Count > 0)
            {
                var batch = queue.Take(Batch).ToList();
                var body = "{\"sentAt\":" + Json.Write(Iso(config.Clock())) + ",\"events\":[" + string.Join(",", batch) + "]}";
                var outcome = Judge(await Post("/v1/events", body));
                if (mine != generation || outcome == Outcome.Retry) return false;
                var gone = new HashSet<string>(batch);
                queue.RemoveAll(gone.Contains);
                SaveQueue();
            }
            return true;
        }
    }
}
