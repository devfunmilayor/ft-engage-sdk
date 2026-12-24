using System;
using System.Collections.Generic;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace FtEngage
{
    /// <summary>One sealed request, as described under Sealed calls in docs/PROTOCOL.md.</summary>
    internal sealed class SealedCall
    {
        private const string Label = "ft-engage-envelope-v1";

        private readonly byte[] secret;
        private readonly string kid;
        private readonly string epk;
        private readonly string nonce;

        public string Request { get; private set; }

        private SealedCall(byte[] secret, string kid, string epk, string nonce)
        {
            this.secret = secret;
            this.kid = kid;
            this.epk = epk;
            this.nonce = nonce;
        }

        public static byte[] Random(int length)
        {
            var bytes = new byte[length];
            using (var random = RandomNumberGenerator.Create()) random.GetBytes(bytes);
            return bytes;
        }

        public static SealedCall Make(string kid, byte[] serverKey, string method, string path, IDictionary<string, string> headers, string body, long now,
            byte[] privateKey = null, byte[] iv = null, string nonce = null)
        {
            var mine = privateKey ?? Random(32);
            var epk = Convert.ToBase64String(P256.PublicKey(mine));
            var used = nonce ?? Convert.ToBase64String(Random(12));
            var call = new SealedCall(P256.Agree(mine, serverKey), kid, epk, used);

            var plain = new StringBuilder("{\"m\":").Append(Json.Write(method)).Append(",\"p\":").Append(Json.Write(path));
            if (headers.Count > 0) plain.Append(",\"h\":").Append(Json.Write(headers));
            if (!string.IsNullOrEmpty(body)) plain.Append(",\"b\":").Append(body);
            plain.Append(",\"t\":").Append(now.ToString(CultureInfo.InvariantCulture)).Append(",\"n\":").Append(Json.Write(used)).Append('}');

            var usedIv = iv ?? Random(12);
            var sealed_ = Gcm.Seal(call.Key("req"), usedIv, Encoding.UTF8.GetBytes(Label + "|req|" + kid + "|" + epk), Pad(Encoding.UTF8.GetBytes(plain.ToString())));
            call.Request = "{\"v\":1,\"kid\":" + Json.Write(kid) + ",\"epk\":" + Json.Write(epk) + ",\"iv\":" + Json.Write(Convert.ToBase64String(usedIv)) + ",\"ct\":" + Json.Write(Convert.ToBase64String(sealed_)) + "}";
            return call;
        }

        public string Open(string iv, string ct)
        {
            var clear = Gcm.Open(Key("res"), Convert.FromBase64String(iv), Encoding.UTF8.GetBytes(Label + "|res|" + kid + "|" + epk + "|" + nonce), Convert.FromBase64String(ct));
            var length = (clear[0] << 24) | (clear[1] << 16) | (clear[2] << 8) | clear[3];
            return Encoding.UTF8.GetString(clear, 4, length);
        }

        private byte[] Key(string direction)
        {
            byte[] extracted;
            using (var extract = new HMACSHA256(Encoding.UTF8.GetBytes(Label))) extracted = extract.ComputeHash(secret);
            var info = Encoding.UTF8.GetBytes(kid + "|" + direction);
            var input = new byte[info.Length + 1];
            Array.Copy(info, input, info.Length);
            input[info.Length] = 1;
            using (var expand = new HMACSHA256(extracted)) return expand.ComputeHash(input);
        }

        private static byte[] Pad(byte[] data)
        {
            var size = 256;
            while (size < data.Length + 4) size *= 2;
            var padded = new byte[size];
            for (var i = 0; i < 4; i++) padded[i] = (byte)(data.Length >> (24 - 8 * i));
            Array.Copy(data, 0, padded, 4, data.Length);
            return padded;
        }
    }
}
