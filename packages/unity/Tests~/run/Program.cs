using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using FtEngage;

internal static partial class Program
{
    private static int failed;
    private static DateTimeOffset now = new DateTimeOffset(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);

    private static void Check(bool ok, string what)
    {
        if (!ok) throw new Exception(what);
    }

    private static async Task Test(string name, Func<Task> body)
    {
        try
        {
            await body();
            Console.WriteLine("ok   " + name);
        }
        catch (Exception e)
        {
            failed++;
            Console.WriteLine("FAIL " + name + ": " + e.Message);
        }
    }

    private static EngageConfig Config(bool encrypt = false) => new EngageConfig
    {
        PublicKey = "pk_test_abc",
        Endpoint = "https://api.example.com",
        Platform = "android",
        AppId = "com.example.game",
        Encrypt = encrypt,
        FlushAt = 0,
        Clock = () => now,
    };

    private static EngageClient Client(IEngageStore store, ITransport api, EngageConfig config = null) => new EngageClient(config ?? Config(), store, api);

    private static bool Refused(Action action)
    {
        try { action(); }
        catch (ArgumentException) { return true; }
        return false;
    }

    private static async Task<int> Main()
    {
        await Test("events, revenue and screen reach the wire in the protocol's shape", async () =>
        {
            var api = new FakeApi();
            var client = Client(new MemoryStore(), api);
            client.Screen("Shop");
            client.Track("purchase.completed", new Dictionary<string, object> { { "item", "gem \"pack\"\n" }, { "count", 3 } }, revenue: new Revenue(150000, "NGN"));
            Check(await client.FlushAsync(true), "flush");
            var register = api.To("/v1/register").Single();
            Check(register.Headers["authorization"] == "Bearer pk_test_abc" && register.Headers["x-engage-app"] == "com.example.game", "headers");
            Check((string)register.Body["installId"] == client.InstallId && client.InstallId.Length == 29, "install id");
            Check(register.Headers["x-engage-device-secret"].Length == 64, "device secret");
            var event_ = api.Events().Single(e => (string)e["name"] == "purchase.completed");
            var money = (Dictionary<string, object>)event_["revenue"];
            Check((long)money["amount"] == 150000 && (string)money["currency"] == "NGN", "revenue");
            Check((string)event_["screen"] == "Shop" && (string)((Dictionary<string, object>)event_["props"])["item"] == "gem \"pack\"\n", "props");
            Check((string)event_["at"] == "2026-01-01T12:00:00.000Z" && client.Pending == 0, "time and queue");
        });

        await Test("money, secrets, card numbers and bad input are refused", () =>
        {
            var client = Client(new MemoryStore(), new FakeApi());
            foreach (var key in new[] { "amount", "fee_total", "user_pin", "card", "Upper" })
                Check(Refused(() => client.Track("a", new Dictionary<string, object> { { key, 1 } })), key);
            Check(Refused(() => client.Track("a", new Dictionary<string, object> { { "note", "4111 1111 1111 1111" } })), "card value");
            Check(Refused(() => client.Track("Bad Name")), "name");
            Check(Refused(() => client.Track("a", revenue: new Revenue(1, "naira"))), "currency");
            Check(Refused(() => client.Track("a", new Dictionary<string, object> { { "x", double.NaN } })), "nan");
            Check(Refused(() => client.Identify("u1", phone: "0801")), "phone");
            Check(Refused(() => new EngageClient(new EngageConfig { PublicKey = "sk_live_x", Endpoint = "https://a.example", Platform = "ios" }, new MemoryStore(), new FakeApi())), "secret key");
            Check(client.Pending == 0, "nothing queued");
            return Task.CompletedTask;
        });

        await Test("the queue survives a restart, keeps the newest and backs off while offline", async () =>
        {
            var folder = Path.Combine(Path.GetTempPath(), "ft_" + Guid.NewGuid().ToString("N"));
            var config = Config();
            config.MaxQueue = 60;
            var api = new FakeApi { Offline = true };
            var client = Client(new FileStore(folder), api, config);
            for (var i = 0; i < 70; i++) client.Track("step", new Dictionary<string, object> { { "n", i } });
            Check(!await client.FlushAsync(true) && client.Pending == 60, "kept offline");
            var id = client.InstallId;

            api.Offline = false;
            var again = Client(new FileStore(folder), api, config);
            Check(again.Pending == 60 && again.InstallId == id, "reloaded");
            api.Answer = c => c.Path == "/v1/events" ? new EngageResponse(503, "") : new EngageResponse(200, "{}");
            Check(!await again.FlushAsync(true) && again.Pending == 60, "server error keeps");
            var calls = api.Calls.Count;
            Check(!await again.FlushAsync() && api.Calls.Count == calls, "waits before retrying");
            now = now.AddMinutes(10);
            api.Answer = _ => new EngageResponse(200, "{}");
            Check(await again.FlushAsync() && again.Pending == 0, "sent");
            var sizes = api.To("/v1/events").Skip(1).Select(c => ((List<object>)c.Body["events"]).Count).ToList();
            Check(sizes.SequenceEqual(new[] { 50, 10 }), "batches " + string.Join(",", sizes));
            Check(Client(new FileStore(folder), api, config).Pending == 0, "empty after restart");
            Directory.Delete(folder, true);
        });

        await Test("a rejected batch is dropped, not retried", async () =>
        {
            var api = new FakeApi { Answer = _ => new EngageResponse(422, "{}") };
            var client = Client(new MemoryStore(), api);
            client.Track("a");
            Check(await client.FlushAsync(true) && client.Pending == 0, "dropped");
        });

        await Test("identify merges, logout unlinks and a refused proof goes back to anonymous", async () =>
        {
            var api = new FakeApi { Offline = true };
            string reason = null;
            var config = Config();
            config.OnIdentityRefused = r => reason = r;
            var client = Client(new MemoryStore(), api, config);
            client.Identify("u1", email: "a@example.com", traits: new Dictionary<string, object> { { "level", 2 } });
            client.Identify("u1", marketingConsent: new Dictionary<string, bool> { { "email", true } }, userHash: new string('a', 64), userHashExpiresAt: 1900000000);
            api.Offline = false;
            Check(await client.FlushAsync(true), "flush");
            var body = api.To("/v1/identify").Single().Body;
            Check((string)body["email"] == "a@example.com" && (string)((Dictionary<string, object>)body["consent"])["email"] == "granted", "merged");
            Check((long)((Dictionary<string, object>)body["traits"])["level"] == 2 && (long)body["userHashExpiresAt"] == 1900000000, "traits");

            client.Logout();
            await client.FlushAsync(true);
            Check(client.UserId == null && api.To("/v1/logout").Count == 1, "logout");

            api.Answer = c => c.Path == "/v1/identify" ? new EngageResponse(401, "{\"error\":\"identity_expired\"}") : new EngageResponse(200, "{}");
            client.Identify("u2");
            await client.FlushAsync(true);
            Check(reason == "identity_expired" && client.UserId == null, "refused");
        });

        await Test("nothing is sent before consent, and denying throws the queue away", async () =>
        {
            var api = new FakeApi();
            var store = new MemoryStore();
            var config = Config();
            config.RequireConsent = true;
            var client = Client(store, api, config);
            client.Start();
            client.Track("a");
            client.RecordConsent(new Dictionary<string, bool> { { "analytics", true } });
            await client.FlushAsync(true);
            Check(api.Calls.Count == 0 && client.Pending == 0, "silent");
            client.SetConsent(true);
            client.Track("a");
            await client.FlushAsync(true);
            Check(api.Events().Select(e => (string)e["name"]).Contains("session.started"), "session after consent");
            api.Offline = true;
            client.Track("b");
            client.SetConsent(false);
            api.Offline = false;
            var calls = api.Calls.Count;
            client.Track("c");
            await client.FlushAsync(true);
            Check(client.Pending == 0 && api.Calls.Count == calls, "denied");
        });

        await Test("consent receipts are sent again until accepted", async () =>
        {
            var api = new FakeApi { Offline = true };
            var client = Client(new MemoryStore(), api);
            client.RecordConsent(new Dictionary<string, bool> { { "marketing_email", false } }, "en-NG");
            await client.FlushAsync(true);
            api.Offline = false;
            await client.FlushAsync(true);
            await client.FlushAsync(true);
            var receipt = api.To("/v1/consent").Single().Body;
            Check((bool)((Dictionary<string, object>)receipt["purposes"])["marketing_email"] == false && (string)receipt["language"] == "en-NG", "receipt");
        });

        await Test("sessions end after thirty idle minutes and forget starts a new install", async () =>
        {
            var api = new FakeApi();
            var client = Client(new MemoryStore(), api);
            client.Start();
            now = now.AddMinutes(5);
            client.Background();
            now = now.AddMinutes(31);
            client.Foreground();
            await client.FlushAsync(true);
            await client.FlushAsync(true);
            var events = api.Events();
            var ended = (Dictionary<string, object>)events.Single(e => (string)e["name"] == "session.ended")["props"];
            Check((long)ended["duration_seconds"] == 300 && (long)ended["session_number"] == 1, "ended");
            Check(events.Count(e => (string)e["name"] == "session.started") == 2, "two sessions");
            var id = client.InstallId;
            client.Forget();
            Check(client.InstallId != id && client.Pending == 0, "forgot");
        });

        await Test("sealed calls match the shared vector byte for byte", () =>
        {
            var v = Json.ReadObject(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "envelope_vector.json")));
            var call = (Dictionary<string, object>)v["call"];
            var headers = ((Dictionary<string, object>)call["h"]).ToDictionary(h => h.Key, h => (string)h.Value);
            byte[] Bytes(string key) => Convert.FromBase64String((string)v[key]);
            var made = SealedCall.Make((string)v["kid"], Bytes("serverPublicKey"), (string)call["m"], (string)call["p"], headers, null,
                (long)call["t"], Bytes("ephemeralPrivate"), Bytes("iv"), (string)v["nonce"]);
            var want = (Dictionary<string, object>)v["request"];
            var got = Json.ReadObject(made.Request);
            foreach (var field in want.Keys) Check(Equals(got[field], want[field]), field);
            var reply = (Dictionary<string, object>)v["reply"];
            var opened = Json.Write(Json.Read(made.Open((string)reply["iv"], (string)reply["ct"])));
            Check(opened == Json.Write(v["answer"]), opened);
            return Task.CompletedTask;
        });

        await Test("P-256 and AES-GCM agree with the .NET implementations", () =>
        {
            for (var round = 0; round < 200; round++)
            {
                using var other = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
                using var mine = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
                var secret = mine.ExportParameters(true);
                var q = other.ExportParameters(false).Q;
                var theirs = new byte[] { 4 }.Concat(q.X).Concat(q.Y).ToArray();
                var publicKey = new byte[] { 4 }.Concat(secret.Q.X).Concat(secret.Q.Y).ToArray();
                Check(P256.PublicKey(secret.D).SequenceEqual(publicKey), "public key");
                var expected = mine.DeriveKeyFromHash(other.PublicKey, HashAlgorithmName.SHA256);
                Check(SHA256.HashData(P256.Agree(secret.D, theirs)).SequenceEqual(expected), "agreement");

                var key = RandomNumberGenerator.GetBytes(32);
                var iv = RandomNumberGenerator.GetBytes(12);
                var aad = RandomNumberGenerator.GetBytes(round);
                var plain = RandomNumberGenerator.GetBytes(round * 17);
                var cipher = new byte[plain.Length];
                var tag = new byte[16];
                using var gcm = new AesGcm(key, 16);
                gcm.Encrypt(iv, plain, cipher, tag, aad);
                var made = Gcm.Seal(key, iv, aad, plain);
                Check(made.SequenceEqual(cipher.Concat(tag)), "gcm");
                Check(Gcm.Open(key, iv, aad, made).SequenceEqual(plain), "gcm open");
                made[^1] ^= 1;
                var refused = false;
                try { Gcm.Open(key, iv, aad, made); }
                catch (CryptographicException) { refused = true; }
                Check(refused, "tamper");
            }
            return Task.CompletedTask;
        });

        await Test("P256 handles the edges of the private key and refuses bad points", () =>
        {
            byte[] Key(string hex) => Convert.FromHexString(hex);
            var one = Key("0000000000000000000000000000000000000000000000000000000000000001");
            var order = Key("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551");
            var below = Key("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632550");
            var above = Key("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632552");
            var g = P256.PublicKey(one);
            Check(Convert.ToHexString(g).ToLowerInvariant() == "046b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c2964fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5", "generator");
            Check(P256.PublicKey(above).SequenceEqual(g), "above the order");
            Check(P256.PublicKey(below).Take(33).SequenceEqual(g.Take(33)) && !P256.PublicKey(below).SequenceEqual(g), "order less one");
            Check(P256.Agree(below, g).SequenceEqual(g.Skip(1).Take(32)), "agreement at order less one");

            void Refused(Action action, string what)
            {
                try { action(); }
                catch (CryptographicException) { return; }
                Check(false, what);
            }
            Refused(() => P256.PublicKey(order), "order");
            Refused(() => P256.PublicKey(new byte[32]), "zero");
            Refused(() => P256.PublicKey(new byte[31]), "short key");
            var off = (byte[])g.Clone();
            off[64] ^= 1;
            Refused(() => P256.Agree(one, off), "off the curve");
            var large = (byte[])g.Clone();
            for (var i = 1; i <= 32; i++) large[i] = 0xff;
            Refused(() => P256.Agree(one, large), "coordinate not below p");
            var zeros = new byte[65];
            zeros[0] = 4;
            Refused(() => P256.Agree(one, zeros), "zero point");
            return Task.CompletedTask;
        });

        await Test("sealed by default, retries a stale key, and never falls back to plain on an error", async () =>
        {
            var server = new SealedServer { Stale = 1 };
            var client = Client(new MemoryStore(), server, Config(true));
            client.Track("a");
            Check(await client.FlushAsync(true), "flush");
            Check(server.Plain == 0 && server.Opened.SequenceEqual(new[] { "/v1/register", "/v1/events" }), string.Join(",", server.Opened));

            var broken = new SealedServer { KeyStatus = 500 };
            var held = Client(new MemoryStore(), broken, Config(true));
            held.Track("a");
            Check(!await held.FlushAsync(true) && broken.Plain == 0 && held.Pending == 1, "held");

            var older = new SealedServer { KeyStatus = 404 };
            var open = Client(new MemoryStore(), older, Config(true));
            open.Track("a");
            Check(await open.FlushAsync(true) && older.Plain == 2, "plain on 404");
        });

        await Test("a success that is not sealed is refused, an unsealed error keeps its status", async () =>
        {
            var url = new Uri("https://api.example.com");
            var events = new Uri("https://api.example.com/v1/events");
            foreach (var reply in new[] { new EngageResponse(200, "{\"ok\":true}"), new EngageResponse(202, "{}"), new EngageResponse(200, "<html>") })
            {
                var t = new SealedTransport(new SealedServer { Unsealed = reply }, url);
                var refused = "";
                try { await t.SendAsync("POST", events, new Dictionary<string, string>(), "{}"); }
                catch (InvalidOperationException e) { refused = e.Message; }
                Check(refused == "unsealed_reply", "accepted " + reply.Status);
            }
            var limited = new SealedTransport(new SealedServer { Unsealed = new EngageResponse(429, "slow") }, url);
            Check((await limited.SendAsync("POST", events, new Dictionary<string, string>(), "{}")).Status == 429, "status");
        });

        await Test("required sealing never sends plain, and only a pinned key is used", async () =>
        {
            var gone = new SealedServer { KeyStatus = 404 };
            var config = Config();
            config.RequireSealed = true;
            var client = Client(new MemoryStore(), gone, config);
            client.Track("a");
            Check(!await client.FlushAsync(true) && gone.Plain == 0 && client.Pending == 1, "held");

            var server = new SealedServer();
            var pinned = Config();
            pinned.PinnedServerKeys = new[] { new SealedServer().PublicKey };
            var held = Client(new MemoryStore(), server, pinned);
            held.Track("a");
            Check(!await held.FlushAsync(true) && server.Opened.Count == 0 && server.Plain == 0, "not pinned");

            pinned.PinnedServerKeys = new[] { server.PublicKey };
            var ok = Client(new MemoryStore(), server, pinned);
            ok.Track("a");
            Check(await ok.FlushAsync(true) && server.Opened.Count > 0 && server.Plain == 0, "pinned");
        });

        await Features();
        await Chats();

        Console.WriteLine(failed == 0 ? "all passed" : failed + " failed");
        return failed == 0 ? 0 : 1;
    }
}
