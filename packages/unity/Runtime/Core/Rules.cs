using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace FtEngage
{
    /// <summary>Money an event earned, kept apart from its properties. AmountMinor is kobo, cents and so on.</summary>
    public readonly struct Revenue
    {
        public Revenue(long amountMinor, string currency)
        {
            AmountMinor = amountMinor;
            Currency = currency;
        }

        public long AmountMinor { get; }
        public string Currency { get; }
    }

    internal static class Rules
    {
        private const string Money = "amount|amounts|fee|fees|rate|rates|price|prices|balance|balances|revenue|volume|usd|total|cost|salary";

        private static readonly Regex EventName = new Regex(@"^[a-z][a-z0-9_.]{0,63}\z");
        private static readonly Regex Key = new Regex(@"^[a-z][a-z0-9_]{0,39}\z");
        private static readonly Regex Secret = new Regex("(^|_)(" + Money + "|pin|pins|password|passwords|passcode|passcodes|pwd|secret|secrets|token|tokens|otp|cvv|cvc|csc|card|cards|ssn|bvn|nin|iban|account|accounts|routing|security|credential|credentials|mnemonic|seed|passport)($|_)");
        private static readonly Regex TraitSecret = new Regex("(^|_)(" + Money + "|password|passcode|pin|token|secret|card|cvv|ssn|bvn|nin|account_number)($|_)");
        private static readonly Regex UserId = new Regex(@"^[A-Za-z0-9_.:@+-]{1,128}\z");
        private static readonly Regex Email = new Regex(@"^[^@\s]{1,64}@[^@\s]{1,255}\z");
        private static readonly Regex Phone = new Regex(@"^\+[1-9][0-9]{6,14}\z");
        private static readonly Regex Hash = new Regex(@"^[a-f0-9]{64}\z");
        private static readonly Regex Currency = new Regex(@"^[A-Z]{3}\z");
        private static readonly Regex Purpose = new Regex(@"^[a-z][a-z0-9_]{1,39}\z");

        private static void Require(bool ok, string why)
        {
            if (!ok) throw new ArgumentException(why);
        }

        public static void Name(string name) => Require(name != null && EventName.IsMatch(name), "An event name is lowercase letters, digits, dots and underscores.");

        public static void Screen(string screen) => Require(screen == null || (screen.Length >= 1 && screen.Length <= 128), "A screen name is 1 to 128 characters.");

        public static void Earned(Revenue revenue)
        {
            Require(revenue.AmountMinor >= 0 && revenue.AmountMinor <= 1000000000000L, "Revenue is a whole number of the smallest unit, from 0 to 1,000,000,000,000.");
            Require(revenue.Currency != null && Currency.IsMatch(revenue.Currency), "A currency is three capital letters, such as NGN.");
        }

        public static void Props(IDictionary<string, object> props)
        {
            Require(props.Count <= 40, "An event can have at most 40 properties.");
            foreach (var entry in props)
            {
                Require(Key.IsMatch(entry.Key), "Property key '" + entry.Key + "' must be lowercase snake_case.");
                Require(!Secret.IsMatch(entry.Key), "Property key '" + entry.Key + "' looks like money or a secret. FT.Engage does not accept those.");
                Scalar(entry.Key, entry.Value, 256);
                Require(!(entry.Value is string s && LooksLikeCard(s)), "Property '" + entry.Key + "' looks like a card number.");
            }
        }

        public static void Identity(string userId, string email, string phone, IDictionary<string, object> traits, string userHash, long? expiresAt)
        {
            Require(userId != null && UserId.IsMatch(userId), "userId is 1 to 128 letters, digits and _ . : @ + -");
            Require(email == null || (email.Length <= 320 && Email.IsMatch(email)), "email is not a valid address.");
            Require(phone == null || Phone.IsMatch(phone), "phone is in international format, such as +2348012345678.");
            Require(userHash == null || Hash.IsMatch(userHash), "userHash is 64 lowercase hex characters made by your server.");
            Require(expiresAt == null || (userHash != null && expiresAt >= 1 && expiresAt <= 4102444800L), "userHashExpiresAt goes with a userHash.");
            if (traits == null) return;
            Require(traits.Count <= 30, "At most 30 traits can be set in one call.");
            foreach (var entry in traits)
            {
                Require(Key.IsMatch(entry.Key), "Trait name '" + entry.Key + "' must be lowercase snake_case.");
                Require(!TraitSecret.IsMatch(entry.Key), "Trait name '" + entry.Key + "' looks like a secret or a money value.");
                Scalar(entry.Key, entry.Value, 200);
            }
        }

        public static void Purposes(IDictionary<string, bool> purposes)
        {
            Require(purposes != null && purposes.Count >= 1 && purposes.Count <= 20 && purposes.Keys.All(k => Purpose.IsMatch(k)), "Give 1 to 20 purposes in lowercase snake_case.");
        }

        private static void Scalar(string name, object value, int longest)
        {
            var finite = !(value is double d && (double.IsNaN(d) || double.IsInfinity(d))) && !(value is float f && (float.IsNaN(f) || float.IsInfinity(f)));
            var scalar = value == null || value is bool || value is string || value is int || value is long || value is float || value is double;
            Require(scalar && finite, "'" + name + "' must be a string, finite number, boolean or null.");
            Require(!(value is string s && s.Length > longest), "'" + name + "' is longer than " + longest + " characters.");
        }

        private static bool LooksLikeCard(string value)
        {
            var digits = Regex.Replace(value, @"[\s-]", "");
            if (!Regex.IsMatch(digits, @"^[0-9]{13,19}\z")) return false;
            var sum = 0;
            for (var i = 0; i < digits.Length; i++)
            {
                var n = digits[digits.Length - 1 - i] - '0';
                if (i % 2 == 1) n = n > 4 ? n * 2 - 9 : n * 2;
                sum += n;
            }
            return sum % 10 == 0;
        }
    }
}
