using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading.Tasks;

namespace FtEngage
{
    public sealed partial class EngageClient
    {
        private const string InstallSourceKey = "install_source";
        private const string LinkSourceKey = "link_source";
        private const string AttributionKey = "attribution";
        private const string PendingLinkKey = "pending_link";
        private const string SeenLinkKey = "seen_link";
        private const string WaitingLinkKey = "waiting_link";
        private const string DeferredDoneKey = "deferred_link_done";
        private const string Done = ".done";

        private bool linkWaiting;

        /// <summary>Set this to open the screen a link points at. It is called from Tick. A link that arrived earlier waits for it.</summary>
        public Action<DeepLink> OnDeepLink;

        /// <summary>Where this install came from, or null while unknown or when nothing matched.</summary>
        public Attribution Attribution
        {
            get
            {
                var j = Json.ReadObject(store.Get(AttributionKey));
                if (j == null) return null;
                return new Attribution
                {
                    Source = j.GetValueOrDefault("source") as string,
                    Medium = j.GetValueOrDefault("medium") as string,
                    Campaign = j.GetValueOrDefault("campaign") as string,
                    Method = j.GetValueOrDefault("method") as string,
                    Confidence = j.GetValueOrDefault("confidence") as string,
                };
            }
        }

        /// <summary>True until the install source has been reported, so the game only reads the referrer once.</summary>
        public bool NeedsInstallSource => store.Get(InstallSourceKey + Done) == null && store.Get(InstallSourceKey) == null;

        /// <summary>
        /// Says where the install came from, once per install: the Google Play install referrer, an Apple AdServices
        /// token, or on an iPhone with neither, probable to ask for a match by network and OS version. Unity cannot read
        /// the first two itself. It is kept until the server has answered.
        /// </summary>
        public void ReportInstallSource(string referrer = null, string appleToken = null, bool probable = false, string osVersion = null)
        {
            if (!CanCollect || !NeedsInstallSource) return;
            var body = new Dictionary<string, object>();
            var r = Cut(referrer?.Trim(), 1000);
            var a = Cut(appleToken?.Trim(), 4096);
            if (r != null) body["referrer"] = r;
            if (a != null) body["appleToken"] = a;
            if (body.Count == 0 && probable)
            {
                body["probable"] = true;
                var os = Cut(osVersion, 32);
                if (os != null) body["osVersion"] = os;
            }
            if (body.Count == 0) return;
            store.Set(InstallSourceKey, Json.Write(body));
            _ = FlushAsync(true);
        }

        private static string Cut(string value, int length) => string.IsNullOrEmpty(value) ? null : value.Length <= length ? value : value.Substring(0, length);

        /// <summary>
        /// Call with the address the game was opened with. Campaign tags and ad click ids are recorded. An https
        /// address is also sent to the server, which answers where it leads when it is on your link domain.
        /// </summary>
        public void OpenLink(string url)
        {
            if (!CanCollect || string.IsNullOrEmpty(url) || !Uri.TryCreate(url, UriKind.Absolute, out var parsed)) return;
            var now = config.Clock().ToUnixTimeMilliseconds();
            var seen = Json.ReadObject(store.Get(SeenLinkKey));
            if (seen != null && seen.GetValueOrDefault("url") as string == url && now - Convert.ToInt64(seen["at"], CultureInfo.InvariantCulture) < 600000) return;
            var entry = Json.Write(new Dictionary<string, object> { { "url", url }, { "at", now } });
            store.Set(SeenLinkKey, entry);

            var found = LinkSource.Read(parsed);
            if (found != null)
            {
                var props = new Dictionary<string, object> { { "source", found.Source } };
                if (parsed.Host.Length > 0) props["url_host"] = parsed.Host;
                if (found.Medium != null) props["medium"] = found.Medium;
                if (found.Campaign != null) props["campaign"] = found.Campaign;
                if (found.ClickIdType != null) props["click_id_type"] = found.ClickIdType;
                Enqueue("link.opened", props, screen, null, config.Clock());
                if (found.Referrer.Length > 0 && store.Get(LinkSourceKey + Done) == null && store.Get(LinkSourceKey) == null)
                    store.Set(LinkSourceKey, Json.Write(new Dictionary<string, object> { { "referrer", found.Referrer } }));
            }
            if (parsed.Scheme == "https" && parsed.Host.Length > 0 && url.Length <= 1000) store.Set(PendingLinkKey, entry);
            _ = FlushAsync(true);
        }

        /// <summary>Sends a kept source. It stays until the server takes it (200) or says it never will (400).</summary>
        private async Task SendSource(string key, int mine)
        {
            var kept = Json.ReadObject(store.Get(key));
            if (kept == null) return;
            var now = config.Clock().ToUnixTimeMilliseconds();
            if (kept.GetValueOrDefault("next") is long next && now < next) return;
            var body = new Dictionary<string, object>(kept);
            body.Remove("next");
            body.Remove("tries");
            body["installId"] = InstallId;
            var res = await Request("POST", "/v1/attribution/install", Json.Write(body));
            if (mine != generation) return;
            var reply = res.Status == 200 ? Json.ReadObject(res.Body) : null;
            if (res.Status != 400 && reply == null)
            {
                Later(key, kept, now);
                return;
            }
            if (reply != null)
            {
                if (reply.GetValueOrDefault("attributed") is bool yes && yes)
                {
                    store.Set(AttributionKey, res.Body);
                    Deferred(reply);
                }
                else
                {
                    // Apple can take a while to know about a new install, so it is asked up to three times.
                    var tries = kept.GetValueOrDefault("tries") is long t ? t : 0;
                    if (reply.GetValueOrDefault("retry") is bool again && again && tries < 2)
                    {
                        kept["tries"] = tries + 1;
                        Later(key, kept, now);
                        return;
                    }
                }
            }
            store.Delete(key);
            store.Set(key + Done, "1");
        }

        private void Later(string key, Dictionary<string, object> kept, long now)
        {
            kept["next"] = now + 30000;
            store.Set(key, Json.Write(kept));
        }

        private void Deferred(Dictionary<string, object> reply)
        {
            if (store.Get(DeferredDoneKey) != null) return;
            if (!(reply.GetValueOrDefault("deepLinkValue") is Dictionary<string, object> value)) return;
            var link = new Dictionary<string, object>(value) { ["deferred"] = true };
            if (reply.GetValueOrDefault("confidence") is string confidence) link["confidence"] = confidence;
            if (DeepLink.Parse(link) == null) return;
            store.Set(DeferredDoneKey, "1");
            Wait(link);
        }

        private void Wait(Dictionary<string, object> link)
        {
            store.Set(WaitingLinkKey, Json.Write(link));
            linkWaiting = true;
        }

        private async Task SendLink(int mine)
        {
            var text = store.Get(PendingLinkKey);
            var pending = Json.ReadObject(text);
            if (pending == null) return;
            var age = config.Clock().ToUnixTimeMilliseconds() - Convert.ToInt64(pending["at"], CultureInfo.InvariantCulture);
            if (age > TimeSpan.FromHours(24).TotalMilliseconds)
            {
                store.Delete(PendingLinkKey);
                return;
            }
            var res = await Request("POST", "/v1/attribution/open", Json.Write(new Dictionary<string, object> { { "installId", InstallId }, { "url", pending["url"] } }));
            if (mine != generation || res.Status == 429 || res.Status >= 500) return;
            if (store.Get(PendingLinkKey) == text) store.Delete(PendingLinkKey);
            if (res.Status != 200) return;
            var reply = Json.ReadObject(res.Body);
            if (!(reply?.GetValueOrDefault("deepLinkValue") is Dictionary<string, object> value) || DeepLink.Parse(value) == null) return;
            Wait(value);
        }

        private void DeliverLink()
        {
            // Tick runs every frame, so the store is only read when a link is known to be waiting.
            if (!linkWaiting || OnDeepLink == null || !CanCollect) return;
            linkWaiting = false;
            var link = DeepLink.Parse(Json.ReadObject(store.Get(WaitingLinkKey)));
            store.Delete(WaitingLinkKey);
            if (link != null) OnDeepLink(link);
        }

        /// <summary>Call often from the main thread (FtEngageUnity does each frame). It calls OnInApp and OnDeepLink.</summary>
        public void Tick()
        {
            DeliverLink();
            OfferDue();
        }

        private void ClearLinks(bool everything)
        {
            linkWaiting = false;
            foreach (var key in new[] { InstallSourceKey, LinkSourceKey, PendingLinkKey, SeenLinkKey, WaitingLinkKey }) store.Delete(key);
            if (!everything) return;
            foreach (var key in new[] { AttributionKey, DeferredDoneKey, InstallSourceKey + Done, LinkSourceKey + Done }) store.Delete(key);
        }
    }
}
