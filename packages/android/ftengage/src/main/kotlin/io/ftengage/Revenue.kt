package io.ftengage

/**
 * Money an event earned, kept apart from the event's properties so the platform can total it without ever
 * reading free text.
 *
 * [amountMinor] is the smallest unit of the currency (kobo for NGN, cents for USD), so `Revenue(250000, "NGN")`
 * is ₦2,500. [currency] is the three letter ISO code in capitals.
 *
 * Throws [IllegalArgumentException] for an amount outside 0 to 1,000,000,000,000 or a currency that is not
 * three capital letters.
 */
data class Revenue(val amountMinor: Long, val currency: String) {
    init {
        require(amountMinor in 0..1_000_000_000_000L) { "Revenue is a whole number of the currency's smallest unit, from 0 to 1,000,000,000,000" }
        require(currency.length == 3 && currency.all { it in 'A'..'Z' }) { "A currency is a three letter ISO code in capitals, such as NGN" }
    }
}
