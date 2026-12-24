using System;
using System.Globalization;
using System.Numerics;
using System.Security.Cryptography;

namespace FtEngage
{
    /// <summary>
    /// ECDH on NIST P-256. Unity's runtime does not provide it, so it is written out here. It is not constant time,
    /// which is accepted because every private key is used for one request only.
    /// </summary>
    internal static class P256
    {
        private static readonly BigInteger P = Hex("ffffffff00000001000000000000000000000000ffffffffffffffffffffffff");
        private static readonly BigInteger N = Hex("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551");
        private static readonly BigInteger B = Hex("5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b");
        private static readonly BigInteger Gx = Hex("6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296");
        private static readonly BigInteger Gy = Hex("4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5");

        private static BigInteger Hex(string hex) => BigInteger.Parse("0" + hex, NumberStyles.HexNumber, CultureInfo.InvariantCulture);

        private readonly struct Point
        {
            public Point(BigInteger x, BigInteger y, BigInteger z) { X = x; Y = y; Z = z; }
            public readonly BigInteger X, Y, Z;
        }

        private static BigInteger Mod(BigInteger v)
        {
            var r = v % P;
            return r.Sign < 0 ? r + P : r;
        }

        private static Point Double(Point a)
        {
            if (a.Z.IsZero || a.Y.IsZero) return default;
            var delta = Mod(a.Z * a.Z);
            var gamma = Mod(a.Y * a.Y);
            var beta = Mod(a.X * gamma);
            var alpha = Mod(3 * (a.X - delta) * (a.X + delta));
            var x = Mod(alpha * alpha - 8 * beta);
            var z = Mod((a.Y + a.Z) * (a.Y + a.Z) - gamma - delta);
            var y = Mod(alpha * (4 * beta - x) - 8 * gamma * gamma);
            return new Point(x, y, z);
        }

        private static Point Add(Point a, Point b)
        {
            if (a.Z.IsZero) return b;
            if (b.Z.IsZero) return a;
            var z1 = Mod(a.Z * a.Z);
            var z2 = Mod(b.Z * b.Z);
            var u1 = Mod(a.X * z2);
            var u2 = Mod(b.X * z1);
            var s1 = Mod(a.Y * z2 * b.Z);
            var s2 = Mod(b.Y * z1 * a.Z);
            if (u1 == u2) return s1 == s2 ? Double(a) : default;
            var h = Mod(u2 - u1);
            var r = Mod(s2 - s1);
            var hh = Mod(h * h);
            var hhh = Mod(h * hh);
            var v = Mod(u1 * hh);
            var x = Mod(r * r - hhh - 2 * v);
            var y = Mod(r * (v - x) - s1 * hhh);
            return new Point(x, y, Mod(a.Z * b.Z * h));
        }

        private static void Multiply(BigInteger k, BigInteger px, BigInteger py, out BigInteger x, out BigInteger y)
        {
            var result = default(Point);
            var point = new Point(px, py, BigInteger.One);
            for (var i = 255; i >= 0; i--)
            {
                result = Double(result);
                if (!((k >> i) & BigInteger.One).IsZero) result = Add(result, point);
            }
            if (result.Z.IsZero) throw new CryptographicException("point_at_infinity");
            var inverse = BigInteger.ModPow(result.Z, P - 2, P);
            var square = Mod(inverse * inverse);
            x = Mod(result.X * square);
            y = Mod(result.Y * square * inverse);
        }

        private static BigInteger Number(byte[] data, int from, int length)
        {
            var little = new byte[length + 1];
            for (var i = 0; i < length; i++) little[i] = data[from + length - 1 - i];
            return new BigInteger(little);
        }

        private static void Put(BigInteger value, byte[] to, int from)
        {
            var little = value.ToByteArray();
            for (var i = 0; i < 32 && i < little.Length; i++) to[from + 31 - i] = little[i];
        }

        private static BigInteger Scalar(byte[] privateKey)
        {
            var d = Number(privateKey, 0, privateKey.Length) % N;
            if (d.IsZero) throw new CryptographicException("private_key");
            return d;
        }

        public static byte[] PublicKey(byte[] privateKey)
        {
            Multiply(Scalar(privateKey), Gx, Gy, out var x, out var y);
            var encoded = new byte[65];
            encoded[0] = 4;
            Put(x, encoded, 1);
            Put(y, encoded, 33);
            return encoded;
        }

        public static byte[] Agree(byte[] privateKey, byte[] theirs)
        {
            if (theirs.Length != 65 || theirs[0] != 4) throw new CryptographicException("public_key");
            var px = Number(theirs, 1, 32);
            var py = Number(theirs, 33, 32);
            if (px >= P || py >= P || Mod(py * py) != Mod(px * px * px - 3 * px + B)) throw new CryptographicException("public_key");
            Multiply(Scalar(privateKey), px, py, out var x, out _);
            var secret = new byte[32];
            Put(x, secret, 0);
            return secret;
        }
    }
}
