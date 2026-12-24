using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using FtEngage;

internal sealed class Sent
{
    public string Method;
    public string Path;
    public Dictionary<string, string> Headers;
    public Dictionary<string, object> Body;
}

internal sealed class FakeApi : ITransport
{
    public readonly List<Sent> Calls = new List<Sent>();
    public Func<Sent, EngageResponse> Answer = _ => new EngageResponse(200, "{}");
    public bool Offline;

    public Task<EngageResponse> SendAsync(string method, Uri url, IDictionary<string, string> headers, string body)
    {
        if (Offline) throw new InvalidOperationException("offline");
        var call = new Sent { Method = method, Path = url.AbsolutePath, Headers = new Dictionary<string, string>(headers), Body = Json.ReadObject(body) };
        Calls.Add(call);
        return Task.FromResult(Answer(call));
    }

    public List<Sent> To(string path) => Calls.Where(c => c.Path == path).ToList();

    public List<Dictionary<string, object>> Events() =>
        To("/v1/events").SelectMany(c => (List<object>)c.Body["events"]).Cast<Dictionary<string, object>>().ToList();
}

/// <summary>The server half of sealed calls, written with the .NET primitives so it checks the SDK's own.</summary>
internal sealed class SealedServer : ITransport
{
    private const string Label = "ft-engage-envelope-v1";
    private readonly ECDiffieHellman key = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
    public readonly List<string> Opened = new List<string>();
    public int Stale;
    public int KeyStatus = 200;
    public int Plain;
    public EngageResponse? Unsealed;

    public string PublicKey
    {
        get
        {
            var q = key.ExportParameters(false).Q;
            return Convert.ToBase64String(new byte[] { 4 }.Concat(q.X).Concat(q.Y).ToArray());
        }
    }

    public Task<EngageResponse> SendAsync(string method, Uri url, IDictionary<string, string> headers, string body)
    {
        if (url.AbsolutePath == "/v1/envelope/key") return Task.FromResult(Key());
        if (url.AbsolutePath != "/v1/x")
        {
            Plain++;
            return Task.FromResult(new EngageResponse(200, "{}"));
        }
        if (Stale > 0)
        {
            Stale--;
            return Task.FromResult(new EngageResponse(400, "{\"error\":\"stale_request\"}"));
        }
        return Task.FromResult(Unsealed ?? Open(Json.ReadObject(body)));
    }

    private EngageResponse Key()
    {
        if (KeyStatus != 200) return new EngageResponse(KeyStatus, "");
        var q = key.ExportParameters(false).Q;
        var point = new byte[] { 4 }.Concat(q.X).Concat(q.Y).ToArray();
        return new EngageResponse(200, "{\"kid\":\"k1\",\"publicKey\":\"" + Convert.ToBase64String(point) + "\",\"now\":1800000000000}");
    }

    private EngageResponse Open(Dictionary<string, object> wire)
    {
        var epk = (string)wire["epk"];
        var point = Convert.FromBase64String(epk);
        using var theirs = ECDiffieHellman.Create(new ECParameters
        {
            Curve = ECCurve.NamedCurves.nistP256,
            Q = new ECPoint { X = point[1..33], Y = point[33..65] },
        });
        var secret = key.DeriveKeyFromHash(theirs.PublicKey, HashAlgorithmName.SHA256);
        var shared = SharedX(theirs);
        if (!SHA256.HashData(shared).SequenceEqual(secret)) throw new Exception("agreement");
        var ct = Convert.FromBase64String((string)wire["ct"]);
        var clear = new byte[ct.Length - 16];
        using (var gcm = new AesGcm(Derive(shared, "req"), 16))
            gcm.Decrypt(Convert.FromBase64String((string)wire["iv"]), ct[..^16], ct[^16..], clear, Encoding.UTF8.GetBytes(Label + "|req|k1|" + epk));
        var length = (clear[0] << 24) | (clear[1] << 16) | (clear[2] << 8) | clear[3];
        var call = Json.ReadObject(Encoding.UTF8.GetString(clear, 4, length));
        Opened.Add((string)call["p"]);

        var answer = Encoding.UTF8.GetBytes("{\"s\":200,\"b\":{}}");
        var plain = new byte[256];
        plain[3] = (byte)answer.Length;
        answer.CopyTo(plain, 4);
        var iv = RandomNumberGenerator.GetBytes(12);
        var sealed_ = new byte[plain.Length];
        var tag = new byte[16];
        using (var gcm = new AesGcm(Derive(shared, "res"), 16))
            gcm.Encrypt(iv, plain, sealed_, tag, Encoding.UTF8.GetBytes(Label + "|res|k1|" + epk + "|" + call["n"]));
        return new EngageResponse(200, "{\"v\":1,\"iv\":\"" + Convert.ToBase64String(iv) + "\",\"ct\":\"" + Convert.ToBase64String(sealed_.Concat(tag).ToArray()) + "\"}");
    }

    private byte[] SharedX(ECDiffieHellman theirs)
    {
        var mine = key.ExportParameters(true);
        return P256.Agree(mine.D, new byte[] { 4 }.Concat(theirs.ExportParameters(false).Q.X).Concat(theirs.ExportParameters(false).Q.Y).ToArray());
    }

    private static byte[] Derive(byte[] secret, string direction) =>
        HKDF.DeriveKey(HashAlgorithmName.SHA256, secret, 32, Encoding.UTF8.GetBytes(Label), Encoding.UTF8.GetBytes("k1|" + direction));
}
