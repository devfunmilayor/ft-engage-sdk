using System;
using System.Security.Cryptography;

namespace FtEngage
{
    /// <summary>
    /// AES-256-GCM built on the AES block cipher, because Unity's runtime has no AesGcm. The hash does not branch on
    /// secret bits; the AES block is the runtime's own.
    /// </summary>
    internal static class Gcm
    {
        public static byte[] Seal(byte[] key, byte[] iv, byte[] aad, byte[] plain)
        {
            using (var aes = Block(key, out var block))
            using (block)
            {
                var cipher = Counter(block, iv, plain, 0, plain.Length);
                var tag = Tag(block, iv, aad, cipher, cipher.Length);
                var sealed_ = new byte[cipher.Length + 16];
                Array.Copy(cipher, sealed_, cipher.Length);
                Array.Copy(tag, 0, sealed_, cipher.Length, 16);
                return sealed_;
            }
        }

        public static byte[] Open(byte[] key, byte[] iv, byte[] aad, byte[] sealed_)
        {
            if (sealed_.Length < 16) throw new CryptographicException("sealed");
            var length = sealed_.Length - 16;
            using (var aes = Block(key, out var block))
            using (block)
            {
                var tag = Tag(block, iv, aad, sealed_, length);
                var wrong = 0;
                for (var i = 0; i < 16; i++) wrong |= tag[i] ^ sealed_[length + i];
                if (wrong != 0) throw new CryptographicException("tag");
                return Counter(block, iv, sealed_, 0, length);
            }
        }

        private static Aes Block(byte[] key, out ICryptoTransform block)
        {
            var aes = Aes.Create();
            aes.Mode = CipherMode.ECB;
            aes.Padding = PaddingMode.None;
            aes.Key = key;
            block = aes.CreateEncryptor();
            return aes;
        }

        private static byte[] Encrypt(ICryptoTransform block, byte[] input)
        {
            var output = new byte[16];
            block.TransformBlock(input, 0, 16, output, 0);
            return output;
        }

        private static byte[] First(byte[] iv)
        {
            var counter = new byte[16];
            Array.Copy(iv, counter, 12);
            counter[15] = 1;
            return counter;
        }

        private static byte[] Counter(ICryptoTransform block, byte[] iv, byte[] data, int from, int length)
        {
            var counter = First(iv);
            var output = new byte[length];
            for (var at = 0; at < length; at += 16)
            {
                for (var i = 15; i >= 12; i--)
                    if (++counter[i] != 0) break;
                var stream = Encrypt(block, counter);
                for (var i = 0; i < 16 && at + i < length; i++) output[at + i] = (byte)(data[from + at + i] ^ stream[i]);
            }
            return output;
        }

        private static ulong Word(byte[] data, int from)
        {
            ulong word = 0;
            for (var i = 0; i < 8; i++) word = (word << 8) | data[from + i];
            return word;
        }

        private static byte[] Tag(ICryptoTransform block, byte[] iv, byte[] aad, byte[] cipher, int length)
        {
            var h = Encrypt(block, new byte[16]);
            ulong hashHigh = Word(h, 0), hashLow = Word(h, 8), high = 0, low = 0;

            void Multiply()
            {
                ulong zHigh = 0, zLow = 0, vHigh = hashHigh, vLow = hashLow;
                for (var i = 0; i < 128; i++)
                {
                    var bit = i < 64 ? (high >> (63 - i)) & 1 : (low >> (127 - i)) & 1;
                    var take = 0UL - bit;
                    zHigh ^= vHigh & take;
                    zLow ^= vLow & take;
                    var carry = 0UL - (vLow & 1);
                    vLow = (vLow >> 1) | (vHigh << 63);
                    vHigh = (vHigh >> 1) ^ (0xe100000000000000UL & carry);
                }
                high = zHigh;
                low = zLow;
            }

            void Absorb(byte[] data, int size)
            {
                var part = new byte[16];
                for (var at = 0; at < size; at += 16)
                {
                    Array.Clear(part, 0, 16);
                    Array.Copy(data, at, part, 0, Math.Min(16, size - at));
                    high ^= Word(part, 0);
                    low ^= Word(part, 8);
                    Multiply();
                }
            }

            Absorb(aad, aad.Length);
            Absorb(cipher, length);
            high ^= (ulong)aad.Length * 8;
            low ^= (ulong)length * 8;
            Multiply();
            var mask = Encrypt(block, First(iv));
            var tag = new byte[16];
            for (var i = 0; i < 8; i++)
            {
                tag[i] = (byte)(mask[i] ^ (byte)(high >> (56 - 8 * i)));
                tag[8 + i] = (byte)(mask[8 + i] ^ (byte)(low >> (56 - 8 * i)));
            }
            return tag;
        }
    }
}
