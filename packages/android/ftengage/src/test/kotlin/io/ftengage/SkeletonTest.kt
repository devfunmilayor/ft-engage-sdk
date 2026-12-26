package io.ftengage

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class SkeletonTest {
    private fun paint(secret: Int): Pair<IntArray, List<MaskShape>> {
        val bitmap = Bitmap.createBitmap(400, 200, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.WHITE)
        for (x in 40 until 40 + secret) for (y in 40 until 60) bitmap.setPixel(x, y, Color.BLACK)
        val shapes = paintSkeletons(bitmap, listOf(MaskArea(Rect(40, 40, 240, 60), MaskKind.TEXT)), 1f, 1f)
        val pixels = IntArray(400 * 200)
        bitmap.getPixels(pixels, 0, 400, 0, 0, 400, 200)
        return pixels to shapes
    }

    @Test fun thePictureDoesNotDependOnTheHiddenValue() {
        val one = paint(20)
        val two = paint(180)
        assertArrayEquals(one.first, two.first)
        assertEquals(one.second, two.second)
        assertEquals(80, one.second.single().width)
    }

    @Test fun amountsAreFoundAndCountsAreNot() {
        assertEquals(1, amountSpans("Balance ₦250,000.00").size)
        assertEquals(1, amountSpans("Total 4500 NGN").size)
        assertEquals(0, amountSpans("Step 2 of 3 on 2026-12-26 14:30, version 3.14.1").size)
    }
}
