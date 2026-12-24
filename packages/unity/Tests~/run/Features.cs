using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using FtEngage;

internal static partial class Program
{
    private static string Feed(params object[] messages) => Json.Write(new Dictionary<string, object> { { "messages", messages } });

    private static async Task Features()
    {
        await Test("in-app messages behave as the shared cases say", async () =>
        {
            var spec = Json.ReadObject(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "in_app.json")));
            var known = (Dictionary<string, object>)spec["messages"];
            var start = DateTimeOffset.Parse((string)spec["start"]);
            var layouts = (Dictionary<string, object>)spec["layouts"];
            foreach (Dictionary<string, object> one in (List<object>)spec["cases"])
            {
                var name = (string)one["name"];
                now = start;
                var feed = Feed(((List<object>)one["feed"]).Select(id => known[(string)id]).ToArray());
                var api = new FakeApi { Answer = c => new EngageResponse(200, c.Path == "/v1/in-app" ? feed : "{}") };
                var client = Client(new MemoryStore(), api);
                var offered = new List<InAppMessage>();
                client.OnInApp = offered.Add;
                var all = new Dictionary<string, InAppMessage>();
                string Offered()
                {
                    client.Tick();
                    var got = offered.Count > 0 ? offered[offered.Count - 1] : null;
                    offered.Clear();
                    if (got == null) return null;
                    all[got.Id] = got;
                    return got.Id;
                }
                foreach (Dictionary<string, object> step in (List<object>)one["steps"])
                {
                    var held = api.Events().Count(e => (string)e["name"] == "inapp.held");
                    var expect = step.GetValueOrDefault("expect") as string;
                    if (step.ContainsKey("refresh"))
                    {
                        Check(await client.RefreshInAppAsync(true), name + ": refresh");
                        Check(Offered() == expect, name + ": refresh offers " + expect);
                    }
                    else if (step.ContainsKey("event"))
                    {
                        client.Track((string)step["event"], null, step.GetValueOrDefault("screen") as string);
                        var got = Offered();
                        Check(got == expect, name + ": " + step["event"] + " offered " + got + " not " + expect);
                        await client.FlushAsync(true);
                        var after = api.Events().Where(e => (string)e["name"] == "inapp.held").ToList();
                        if (step.GetValueOrDefault("reportedHeld") is string id)
                            Check(after.Count == held + 1 && (string)((Dictionary<string, object>)after.Last()["props"])["message"] == id, name + ": held");
                        else Check(after.Count == held, name + ": held again");
                    }
                    else if (step.ContainsKey("shown")) client.InAppShown(all[(string)step["shown"]]);
                    else if (step.ContainsKey("clicked")) client.InAppClicked(all[(string)step["clicked"]]);
                    else if (step.ContainsKey("dismissed")) client.InAppDismissed(all[(string)step["dismissed"]]);
                    else if (step.ContainsKey("advanceHours")) now = now.AddHours((long)step["advanceHours"]);
                    else Check(false, name + ": unknown step");
                }
            }

            // What each message draws.
            var everything = Feed(layouts.Keys.Select(id => known[id]).ToArray());
            var all_ = Client(new MemoryStore(), new FakeApi { Answer = c => new EngageResponse(200, c.Path == "/v1/in-app" ? everything : "{}") });
            await all_.RefreshInAppAsync(true);
            Check(all_.InAppMessages.Count == layouts.Count, "every layout case read");
            foreach (var message in all_.InAppMessages)
            {
                var want = (Dictionary<string, object>)layouts[message.Id];
                Check(message.Position.ToString().ToLowerInvariant() == (string)want["position"], message.Id + " position");
                var parts = message.Parts.Select(p => p.ToString().ToLowerInvariant());
                Check(parts.SequenceEqual(((List<object>)want["parts"]).Cast<string>()), message.Id + " parts");
            }
        });

        await Test("in-app: the feed is kept, reactions are reported and limits survive a restart", async () =>
        {
            var message = new Dictionary<string, object>
            {
                { "id", "m1" }, { "trigger", new Dictionary<string, object> { { "event", "level.completed" } } }, { "layout", "modal" },
                { "title", "Well done" }, { "body", "Again?" }, { "actionUrl", "javascript:alert(1)" }, { "delaySeconds", 5 },
            };
            var feed = Feed(message);
            var api = new FakeApi { Answer = c => new EngageResponse(200, c.Path == "/v1/in-app" ? feed : "{}") };
            var store = new MemoryStore();
            var client = Client(store, api);
            var offered = new List<InAppMessage>();
            client.OnInApp = offered.Add;
            client.Start();
            var fetch = api.To("/v1/in-app").Single();
            Check(fetch.Method == "GET" && fetch.Headers["authorization"] == "Bearer pk_test_abc" && !fetch.Headers.ContainsKey("content-type"), "fetch");
            Check(api.Calls[0].Path == "/v1/register", "registered before the fetch");
            client.Foreground();
            Check(api.To("/v1/in-app").Count == 1, "at most every five minutes");

            api.Offline = true;
            var later = Client(store, api);
            later.OnInApp = offered.Add;
            later.Track("level.completed");
            later.Tick();
            Check(offered.Count == 0, "waits for its delay");
            now = now.AddSeconds(5);
            later.Tick();
            var shown = offered.Single();
            Check(shown.ActionUrl == null && shown.Title == "Well done", "script address dropped");
            later.InAppShown(shown);
            later.InAppClicked(shown);
            api.Offline = false;
            Check(await later.FlushAsync(true), "flush");
            var names = api.Events().Where(e => ((string)e["name"]).StartsWith("inapp.")).Select(e => (string)e["name"]).ToList();
            Check(names.SequenceEqual(new[] { "inapp.shown", "inapp.clicked" }), string.Join(",", names));

            var again = Client(store, api);
            again.OnInApp = offered.Add;
            again.Track("level.completed");
            now = now.AddSeconds(5);
            again.Tick();
            Check(offered.Count == 1, "shown once only");
            again.Forget();
            Check(again.InAppMessages.Count == 0 && store.Get("in_app_history") == null, "forgotten");
        });

        await Test("in-app: nothing is fetched without consent, when switched off or before registering", async () =>
        {
            var config = Config();
            config.RequireConsent = true;
            var api = new FakeApi();
            var waiting = Client(new MemoryStore(), api, config);
            Check(!await waiting.RefreshInAppAsync() && api.Calls.Count == 0, "consent");

            var off = Config();
            off.InAppMessages = false;
            Check(!await Client(new MemoryStore(), api, off).RefreshInAppAsync() && api.Calls.Count == 0, "off");

            var down = new FakeApi { Answer = _ => new EngageResponse(503, "") };
            Check(!await Client(new MemoryStore(), down).RefreshInAppAsync() && down.To("/v1/in-app").Count == 0, "not registered");
        });

        await Test("in-app: the fetch is sealed, with the install id inside", async () =>
        {
            var server = new SealedServer();
            var client = Client(new MemoryStore(), server, Config(true));
            await client.RefreshInAppAsync();
            Check(server.Plain == 0 && server.Opened.Contains("/v1/in-app?installId=" + client.InstallId), string.Join(",", server.Opened));
        });

        await Test("the push token is kept across restarts and a new install", async () =>
        {
            var api = new FakeApi();
            var store = new MemoryStore();
            var token = new string('t', 40);
            var client = Client(store, api);
            client.SetPush("granted", token);
            var sent = api.To("/v1/register").Last().Body;
            Check((string)sent["pushStatus"] == "granted" && (string)sent["pushToken"] == token, "sent");

            var again = Client(store, api);
            var count = api.To("/v1/register").Count;
            await again.FlushAsync(true);
            Check(api.To("/v1/register").Count == count, "unchanged, so not sent again");
            again.Forget();
            await again.FlushAsync(true);
            sent = api.To("/v1/register").Last().Body;
            Check((string)sent["installId"] == again.InstallId && (string)sent["pushToken"] == token, "new install keeps it");

            again.SetPush("denied", token);
            sent = api.To("/v1/register").Last().Body;
            Check((string)sent["pushStatus"] == "denied" && !sent.ContainsKey("pushToken"), "denied has no token");
            again.SetPush("granted", "short");
            sent = api.To("/v1/register").Last().Body;
            Check((string)sent["pushStatus"] == "granted" && !sent.ContainsKey("pushToken"), "a token the server refuses is left out");

            again.SetPush("granted", token);
            again.SetPush("unknown");
            sent = api.To("/v1/register").Last().Body;
            Check(!sent.ContainsKey("pushToken"), "the token is sent only while granted");
            again.SetPush("granted");
            sent = api.To("/v1/register").Last().Body;
            Check((string)sent["pushToken"] == token, "a call without a token keeps it");
        });

        const string attributed = "{\"ok\":true,\"attributed\":true,\"source\":\"meta\",\"medium\":\"paid\",\"campaign\":\"launch\",\"method\":\"referrer\",\"confidence\":\"exact\","
            + "\"deepLinkValue\":{\"route\":\"/cards/:id\",\"params\":{\"id\":\"gold\"},\"deferred\":true}}";

        await Test("the install source is kept until answered, sent once, and delivers the deferred link", async () =>
        {
            var api = new FakeApi { Offline = true };
            var store = new MemoryStore();
            var client = Client(store, api);
            client.ReportInstallSource("utm_source=meta");
            Check(!client.NeedsInstallSource && client.Attribution == null, "kept offline");

            api.Offline = false;
            api.Answer = c => c.Path == "/v1/attribution/install" ? new EngageResponse(404, "{\"error\":\"unknown_install\"}") : new EngageResponse(200, "{}");
            var again = Client(store, api);
            again.Track("a");
            Check(await again.FlushAsync(true) && again.Pending == 0, "events are not held back");
            await again.FlushAsync(true);
            Check(api.To("/v1/attribution/install").Count == 1, "waits before asking again");
            now = now.AddSeconds(31);
            api.Answer = c => new EngageResponse(200, c.Path == "/v1/attribution/install" ? attributed : "{}");
            await again.FlushAsync(true);
            var body = api.To("/v1/attribution/install").Last().Body;
            Check((string)body["referrer"] == "utm_source=meta" && (string)body["installId"] == again.InstallId && body.Count == 2, "body");
            Check(again.Attribution.Source == "meta" && again.Attribution.Campaign == "launch", "stored");
            again.ReportInstallSource("utm_source=other");
            await again.FlushAsync(true);
            Check(api.To("/v1/attribution/install").Count == 2, "once");

            var links = new List<DeepLink>();
            var next = Client(store, api);
            next.Tick();
            next.OnDeepLink = links.Add;
            next.Tick();
            next.Tick();
            var link = links.Single();
            Check(link.Route == "/cards/:id" && link.Params["id"] == "gold" && link.Deferred, "deferred link, once");
        });

        await Test("an Apple token is asked about at most three times; a probable match carries the OS version", async () =>
        {
            var api = new FakeApi { Answer = c => new EngageResponse(200, c.Path == "/v1/attribution/install" ? "{\"ok\":true,\"attributed\":false,\"retry\":true}" : "{}") };
            var client = Client(new MemoryStore(), api);
            client.ReportInstallSource(appleToken: "token");
            for (var i = 0; i < 5; i++)
            {
                now = now.AddSeconds(31);
                await client.FlushAsync(true);
            }
            var calls = api.To("/v1/attribution/install");
            Check(calls.Count == 3 && calls.All(c => c.Body.Count == 2 && (string)c.Body["appleToken"] == "token"), "tries " + calls.Count);

            var other = new FakeApi { Answer = _ => new EngageResponse(200, "{}") };
            Client(new MemoryStore(), other).ReportInstallSource(probable: true, osVersion: "17.2");
            var body = other.To("/v1/attribution/install").Single().Body;
            Check((bool)body["probable"] && (string)body["osVersion"] == "17.2", "probable");
        });

        await Test("an opened link is recorded, sent to the server and answered with where to go", async () =>
        {
            var api = new FakeApi { Offline = true };
            var store = new MemoryStore();
            var client = Client(store, api);
            var url = "https://go.example.com/sale?utm_source=news&utm_campaign=june+sale&fbclid=abc%3D1";
            client.OpenLink(url);
            client.OpenLink(url);
            Check(client.Pending == 1, "once");

            api.Offline = false;
            api.Answer = c => new EngageResponse(200, c.Path == "/v1/attribution/open" ? "{\"ok\":true,\"deepLinkValue\":{\"route\":\"/shop\",\"params\":{}}}" : "{\"ok\":true,\"attributed\":false}");
            var again = Client(store, api);
            var links = new List<DeepLink>();
            again.OnDeepLink = links.Add;
            Check(await again.FlushAsync(true), "flush");
            again.Tick();
            Check(links.Single().Route == "/shop" && !links[0].Deferred, "deep link");
            var open = api.To("/v1/attribution/open").Single().Body;
            Check((string)open["url"] == url && open.Count == 2, "open body");
            var props = (Dictionary<string, object>)api.Events().Single(e => (string)e["name"] == "link.opened")["props"];
            Check((string)props["url_host"] == "go.example.com" && (string)props["source"] == "news" && (string)props["click_id_type"] == "meta"
                && (string)props["medium"] == "paid" && !props.ContainsKey("campaign"), "props " + Json.Write(props));
            var referrer = (string)api.To("/v1/attribution/install").Single().Body["referrer"];
            Check(referrer == "utm_source=news&utm_campaign=june%20sale&fbclid=abc%3D1", referrer);
            Check(again.NeedsInstallSource, "the store's referrer can still be reported");

            var before = api.Calls.Count;
            again.OpenLink("mygame://home");
            again.OpenLink("not a link");
            await again.FlushAsync(true);
            Check(api.Calls.Count == before, "nothing to report");
        });

        await Test("withdrawing consent drops links and sources still waiting", async () =>
        {
            var api = new FakeApi { Offline = true };
            var store = new MemoryStore();
            var client = Client(store, api);
            client.ReportInstallSource("utm_source=a");
            client.OpenLink("https://go.example.com/x?utm_source=a");
            client.SetConsent(false);
            client.OpenLink("https://go.example.com/y");
            api.Offline = false;
            client.SetConsent(true);
            await client.FlushAsync(true);
            Check(!api.Calls.Any(c => c.Path.StartsWith("/v1/attribution/")), "dropped");
        });
    }
}
