using System;
using System.Collections.Generic;
using System.Globalization;

namespace FtEngage
{
    public sealed partial class EngageClient
    {
        /// <summary>Call once when the app starts.</summary>
        public void Start()
        {
            BeginOrResume();
            Enqueue("app.opened", null, null, null, config.Clock());
            _ = FlushAsync(true);
            _ = RefreshInAppAsync();
        }

        public void Foreground()
        {
            BeginOrResume();
            Enqueue("app.foregrounded", null, null, null, config.Clock());
            _ = FlushAsync();
            _ = RefreshInAppAsync();
        }

        public void Background()
        {
            Enqueue("app.backgrounded", null, null, null, config.Clock());
            if (CanCollect) Touch();
            _ = FlushAsync();
        }

        private string SessionId() => Json.ReadObject(store.Get(SessionKey))?["sid"] as string ?? "";

        private void Touch()
        {
            var session = Json.ReadObject(store.Get(SessionKey));
            if (session == null) return;
            session["last"] = config.Clock().ToUnixTimeMilliseconds();
            store.Set(SessionKey, Json.Write(session));
        }

        private void BeginOrResume()
        {
            if (!CanCollect) return;
            var now = config.Clock();
            var old = Json.ReadObject(store.Get(SessionKey));
            var number = 1L;
            if (old != null)
            {
                var last = DateTimeOffset.FromUnixTimeMilliseconds(Convert.ToInt64(old["last"], CultureInfo.InvariantCulture));
                if (now - last <= config.SessionTimeout)
                {
                    Touch();
                    return;
                }
                var began = DateTimeOffset.FromUnixTimeMilliseconds(Convert.ToInt64(old["start"], CultureInfo.InvariantCulture));
                var previous = Convert.ToInt64(old["number"], CultureInfo.InvariantCulture);
                var seconds = (long)Math.Max(0, Math.Min(86400, (last - began).TotalSeconds));
                Enqueue("session.ended", new Dictionary<string, object> { { "sid", old["sid"] }, { "session_number", previous }, { "duration_seconds", seconds } }, null, null, last);
                number = previous + 1;
            }
            var sid = "ses_" + RandomText(16);
            var next = new Dictionary<string, object> { { "sid", sid }, { "number", number }, { "start", now.ToUnixTimeMilliseconds() }, { "last", now.ToUnixTimeMilliseconds() } };
            store.Set(SessionKey, Json.Write(next));
            Enqueue("session.started", new Dictionary<string, object> { { "sid", sid }, { "session_number", number }, { "first", number == 1 } }, null, null, now);
        }
    }
}
