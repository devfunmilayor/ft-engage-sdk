using System;
using System.Security.Cryptography;

namespace FtEngage
{
    /// <summary>
    /// ECDH on NIST P-256. Unity's runtime does not provide it, so it is written out here. Nothing that depends on a
    /// private key branches or indexes memory: numbers have a fixed width, the multiplication does the same steps for
    /// every key and the point addition has no special cases (Renes, Costello and Batina 2015, algorithm 4, a = -3).
    /// </summary>
    internal static class P256
    {
        private const int Limbs = 8;

        // Eight 32-bit limbs, lowest first.
        private static readonly uint[] P = { 0xffffffff, 0xffffffff, 0xffffffff, 0x00000000, 0x00000000, 0x00000000, 0x00000001, 0xffffffff };

        // Field values are kept in Montgomery form, x * 2^256 mod p. Doubling 1 gives the constants for it.
        private static readonly uint[] One = Doubled(Small(1), 256);
        private static readonly uint[] R2 = Doubled(One, 256);
        private static readonly uint[] B = FromHex("5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b");
        private static readonly uint[] Gx = FromHex("6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296");
        private static readonly uint[] Gy = FromHex("4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5");

        private sealed class Point
        {
            public Point(uint[] x, uint[] y, uint[] z) { X = x; Y = y; Z = z; }
            public readonly uint[] X, Y, Z;
        }

        private static uint[] Small(uint value)
        {
            var n = new uint[Limbs];
            n[0] = value;
            return n;
        }

        private static uint[] Doubled(uint[] a, int times)
        {
            for (var i = 0; i < times; i++) a = Add(a, a);
            return a;
        }

        private static uint[] FromBytes(byte[] data, int from)
        {
            var n = new uint[Limbs];
            for (var i = 0; i < 32; i++) n[i / 4] |= (uint)data[from + 31 - i] << (8 * (i % 4));
            return n;
        }

        private static uint[] FromHex(string hex)
        {
            var bytes = new byte[32];
            for (var i = 0; i < 32; i++) bytes[i] = Convert.ToByte(hex.Substring(2 * i, 2), 16);
            return Mul(FromBytes(bytes, 0), R2);
        }

        /// <summary>Writes a field value, out of Montgomery form, as 32 big-endian bytes.</summary>
        private static void Put(uint[] value, byte[] to, int from)
        {
            var n = Mul(value, Small(1));
            for (var i = 0; i < 32; i++) to[from + 31 - i] = (byte)(n[i / 4] >> (8 * (i % 4)));
        }

        /// <summary>a - b into result, returning 1 when it borrowed.</summary>
        private static uint Subtract(uint[] a, uint[] b, uint[] result)
        {
            ulong borrow = 0;
            for (var i = 0; i < Limbs; i++)
            {
                var d = (ulong)a[i] - b[i] - borrow;
                result[i] = (uint)d;
                borrow = d >> 63;
            }
            return (uint)borrow;
        }

        /// <summary>Takes p away once from a number below 2p whose ninth limb is top.</summary>
        private static uint[] Reduce(uint[] a, uint top)
        {
            var less = new uint[Limbs];
            var borrow = Subtract(a, P, less);
            var keep = 0u - (borrow & (top ^ 1));
            for (var i = 0; i < Limbs; i++) less[i] = (a[i] & keep) | (less[i] & ~keep);
            return less;
        }

        private static uint[] Add(uint[] a, uint[] b)
        {
            var sum = new uint[Limbs];
            ulong carry = 0;
            for (var i = 0; i < Limbs; i++)
            {
                carry += (ulong)a[i] + b[i];
                sum[i] = (uint)carry;
                carry >>= 32;
            }
            return Reduce(sum, (uint)carry);
        }

        private static uint[] Sub(uint[] a, uint[] b)
        {
            var result = new uint[Limbs];
            var mask = 0u - Subtract(a, b, result);
            ulong carry = 0;
            for (var i = 0; i < Limbs; i++)
            {
                carry += (ulong)result[i] + (P[i] & mask);
                result[i] = (uint)carry;
                carry >>= 32;
            }
            return result;
        }

        /// <summary>Montgomery multiplication. The factor that cancels the low limb is that limb itself, as p = -1 mod 2^32.</summary>
        private static uint[] Mul(uint[] a, uint[] b)
        {
            var t = new uint[Limbs + 2];
            for (var i = 0; i < Limbs; i++)
            {
                ulong carry = 0;
                for (var j = 0; j < Limbs; j++)
                {
                    carry += t[j] + (ulong)a[j] * b[i];
                    t[j] = (uint)carry;
                    carry >>= 32;
                }
                carry += t[Limbs];
                t[Limbs] = (uint)carry;
                t[Limbs + 1] = (uint)(carry >> 32);

                var m = t[0];
                carry = (t[0] + (ulong)m * P[0]) >> 32;
                for (var j = 1; j < Limbs; j++)
                {
                    carry += t[j] + (ulong)m * P[j];
                    t[j - 1] = (uint)carry;
                    carry >>= 32;
                }
                carry += t[Limbs];
                t[Limbs - 1] = (uint)carry;
                t[Limbs] = t[Limbs + 1] + (uint)(carry >> 32);
            }
            var low = new uint[Limbs];
            Array.Copy(t, low, Limbs);
            return Reduce(low, t[Limbs]);
        }

        /// <summary>1/a as a^(p-2). The exponent is public, so branching on it gives nothing away.</summary>
        private static uint[] Invert(uint[] a)
        {
            var exponent = (uint[])P.Clone();
            exponent[0] -= 2;
            var result = One;
            for (var i = 255; i >= 0; i--)
            {
                result = Mul(result, result);
                if (((exponent[i / 32] >> (i % 32)) & 1) == 1) result = Mul(result, a);
            }
            return result;
        }

        /// <summary>The sum of any two points, equal, opposite and at infinity included.</summary>
        private static Point Sum(Point p, Point q)
        {
            var t0 = Mul(p.X, q.X);
            var t1 = Mul(p.Y, q.Y);
            var t2 = Mul(p.Z, q.Z);
            var t3 = Mul(Add(p.X, p.Y), Add(q.X, q.Y));
            t3 = Sub(t3, Add(t0, t1));
            var t4 = Mul(Add(p.Y, p.Z), Add(q.Y, q.Z));
            t4 = Sub(t4, Add(t1, t2));
            var y3 = Sub(Mul(Add(p.X, p.Z), Add(q.X, q.Z)), Add(t0, t2));
            var x3 = Sub(y3, Mul(B, t2));
            x3 = Add(x3, Add(x3, x3));
            var z3 = Sub(t1, x3);
            x3 = Add(t1, x3);
            y3 = Mul(B, y3);
            t2 = Add(t2, Add(t2, t2));
            y3 = Sub(Sub(y3, t2), t0);
            y3 = Add(y3, Add(y3, y3));
            t0 = Sub(Add(t0, Add(t0, t0)), t2);
            return new Point(
                Sub(Mul(t3, x3), Mul(t4, y3)),
                Add(Mul(x3, z3), Mul(t0, y3)),
                Add(Mul(t4, z3), Mul(t3, t0)));
        }

        private static void Select(uint[] to, uint[] from, uint mask)
        {
            for (var i = 0; i < Limbs; i++) to[i] ^= (to[i] ^ from[i]) & mask;
        }

        private static void Multiply(byte[] k, uint[] px, uint[] py, out uint[] x, out uint[] y)
        {
            if (k.Length != 32) throw new CryptographicException("private_key");
            var point = new Point(px, py, One);
            var result = new Point(Small(0), (uint[])One.Clone(), Small(0));
            for (var i = 0; i < 256; i++)
            {
                result = Sum(result, result);
                var added = Sum(result, point);
                var mask = 0u - (uint)((k[i / 8] >> (7 - i % 8)) & 1);
                Select(result.X, added.X, mask);
                Select(result.Y, added.Y, mask);
                Select(result.Z, added.Z, mask);
            }
            // Only a key that is a multiple of the group order ends at infinity.
            uint bits = 0;
            foreach (var limb in result.Z) bits |= limb;
            if (bits == 0) throw new CryptographicException("private_key");
            var inverse = Invert(result.Z);
            x = Mul(result.X, inverse);
            y = Mul(result.Y, inverse);
        }

        public static byte[] PublicKey(byte[] privateKey)
        {
            Multiply(privateKey, Gx, Gy, out var x, out var y);
            var encoded = new byte[65];
            encoded[0] = 4;
            Put(x, encoded, 1);
            Put(y, encoded, 33);
            return encoded;
        }

        /// <summary>A coordinate in Montgomery form, refused unless it is below p.</summary>
        private static uint[] Coordinate(byte[] data, int from)
        {
            var n = FromBytes(data, from);
            if (Subtract(n, P, new uint[Limbs]) == 0) throw new CryptographicException("public_key");
            return Mul(n, R2);
        }

        public static byte[] Agree(byte[] privateKey, byte[] theirs)
        {
            if (theirs.Length != 65 || theirs[0] != 4) throw new CryptographicException("public_key");
            var px = Coordinate(theirs, 1);
            var py = Coordinate(theirs, 33);
            var right = Add(Sub(Mul(Mul(px, px), px), Add(px, Add(px, px))), B);
            var left = Mul(py, py);
            for (var i = 0; i < Limbs; i++)
                if (left[i] != right[i]) throw new CryptographicException("public_key");
            Multiply(privateKey, px, py, out var x, out _);
            var secret = new byte[32];
            Put(x, secret, 0);
            return secret;
        }
    }
}
