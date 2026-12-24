using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;

namespace FtEngage
{
    public sealed partial class EngageClient
    {
        private const string InAppKey = "in_app";
        private const string InAppHistoryKey = "in_app_history";
        private const string InAppHeldKey = "in_app_held";
        private static readonly TimeSpan InAppRefresh = TimeSpan.FromMinutes(5);

        private List<InAppMessage> messages = new List<InAppMessage>();
        private InAppMessage due;
        private DateTimeOffset dueAt;
        private string onScreen;
        private DateTimeOffset? fetchedAt;

        /// <summary>
        /// Set this to draw in-app messages. It is called from Tick, one message at a time. Report what happens with
        /// InAppShown, then InAppClicked or InAppDismissed; nothing else is offered until one of the last two.
        /// </summary>
        public Action<InAppMessage> OnInApp;

        /// <summary>The live messages for this install, kept on the device so they work offline.</summary>
        public IReadOnlyList<InAppMessage> InAppMessages => messages;

        private void LoadInApp() => messages = (config.InAppMessages ? InAppMessage.ParseFeed(store.Get(InAppKey)) : null) ?? new List<InAppMessage>();

        /// <summary>Fetches the live messages, at most every five minutes unless forced. It never throws.</summary>
        public async Task<bool> RefreshInAppAsync(bool force = false)
        {
            if (!config.InAppMessages || !CanCollect) return false;
            var now = config.Clock();
            if (!force && fetchedAt.HasValue && now - fetchedAt.Value < InAppRefresh) return false;
            fetchedAt = now;
            var mine = generation;
            try
            {
                await FlushAsync(true);
                if (mine != generation) return false;
                // The server does not know this install until it has registered.
                if (store.Get(RegisteredKey) == null)
                {
                    fetchedAt = null;
                    return false;
                }
                var res = await Request("GET", "/v1/in-app?installId=" + InstallId, null);
                if (mine != generation || res.Status != 200) return false;
                var parsed = InAppMessage.ParseFeed(res.Body);
                if (parsed == null) return false;
                messages = parsed;
                store.Set(InAppKey, res.Body);
                var direct = messages.FirstOrDefault(m => m.Direct && !m.Holdout && Allowed(m));
                if (direct != null && onScreen == null && due == null) Due(direct, TimeSpan.Zero);
                return true;
            }
            catch (Exception)
            {
                return false;
            }
        }

        private void Due(InAppMessage message, TimeSpan delay)
        {
            due = message;
            dueAt = config.Clock() + delay;
        }

        /// <summary>Picks at most one message for an event that was just recorded.</summary>
        private void Match(string name, string where)
        {
            if (!config.InAppMessages || name.StartsWith("inapp.", StringComparison.Ordinal) || onScreen != null || due != null) return;
            var now = config.Clock();
            var matching = messages
                .Where(m => m.TriggerEvent == name && (m.TriggerScreen == null || m.TriggerScreen == where) && Allowed(m))
                .OrderByDescending(m => m.Priority)
                .ThenByDescending(m => m.UpdatedAt ?? now)
                .ToList();
            foreach (var held in matching.Where(m => m.Holdout)) Hold(held);
            var pick = matching.FirstOrDefault(m => !m.Holdout);
            if (pick != null) Due(pick, pick.Delay);
        }

        private void Hold(InAppMessage message)
        {
            var held = (store.Get(InAppHeldKey) ?? "").Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries).ToList();
            if (held.Contains(message.Id)) return;
            held.Add(message.Id);
            store.Set(InAppHeldKey, string.Join("\n", held));
            Reaction("inapp.held", message.Id);
        }

        private bool Allowed(InAppMessage message)
        {
            if (!(History().GetValueOrDefault(message.Id) is Dictionary<string, object> seen)) return true;
            if (Convert.ToInt64(seen["shows"], CultureInfo.InvariantCulture) >= message.MaxShows) return false;
            var last = DateTimeOffset.FromUnixTimeMilliseconds(Convert.ToInt64(seen["last"], CultureInfo.InvariantCulture));
            return config.Clock() - last >= TimeSpan.FromHours(message.MinHoursBetween);
        }

        private Dictionary<string, object> History() => Json.ReadObject(store.Get(InAppHistoryKey)) ?? new Dictionary<string, object>();

        /// <summary>The player saw the message. It counts towards the message's limits.</summary>
        public void InAppShown(InAppMessage message)
        {
            var history = History();
            var shows = history.GetValueOrDefault(message.Id) is Dictionary<string, object> seen ? Convert.ToInt64(seen["shows"], CultureInfo.InvariantCulture) : 0;
            history[message.Id] = new Dictionary<string, object> { { "shows", shows + 1 }, { "last", config.Clock().ToUnixTimeMilliseconds() } };
            store.Set(InAppHistoryKey, Json.Write(history));
            Reaction("inapp.shown", message.Id);
        }

        /// <summary>The player tapped the message's button. The next message can now be offered.</summary>
        public void InAppClicked(InAppMessage message) => Close("inapp.clicked", message);

        /// <summary>The player closed the message without tapping. The next message can now be offered.</summary>
        public void InAppDismissed(InAppMessage message) => Close("inapp.dismissed", message);

        private void Close(string name, InAppMessage message)
        {
            if (onScreen == message.Id) onScreen = null;
            Reaction(name, message.Id);
        }

        private void Reaction(string name, string id)
        {
            Enqueue(name, new Dictionary<string, object> { { "message", id } }, screen, null, config.Clock());
            _ = FlushAsync();
        }

        private void OfferDue()
        {
            if (due == null || config.Clock() < dueAt) return;
            var message = due;
            due = null;
            if (OnInApp == null || onScreen != null || !CanCollect) return;
            onScreen = message.Id;
            OnInApp(message);
        }

        private void ClearInApp(bool everything)
        {
            due = null;
            if (!everything) return;
            messages = new List<InAppMessage>();
            onScreen = null;
            fetchedAt = null;
            foreach (var key in new[] { InAppKey, InAppHistoryKey, InAppHeldKey }) store.Delete(key);
        }
    }
}
