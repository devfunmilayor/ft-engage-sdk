package io.ftengage

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.util.concurrent.Executor

/** Draws adaptive messages and a slot to PNGs, to be looked at. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w360dp-h780dp-xxhdpi")
class AdaptiveRenderTest {
    private val reports = mutableListOf<Pair<String, Map<String, String>>>()
    private val out = File(System.getProperty("java.io.tmpdir"), "ftengage-adaptive-android").apply { mkdirs() }

    private val blocks = """[
        {"type":"heading","text":"Pay your bill"},
        {"type":"text","text":"Due on Friday. Pay now to keep your line open and earn points on every payment."},
        {"type":"rating","kind":"stars","label":"How was it?"},
        {"type":"code","code":"GOLD25","label":"Use code"},
        {"type":"button","label":"Later","style":"text","row":1,"actions":[{"type":"close"}]},
        {"type":"button","label":"Pay","style":"primary","row":1,"actions":[{"type":"openScreen","route":"/pay"}]}]"""

    private fun message(layout: String, extra: String = "", pages: Int = 1): InAppMessage {
        val design = JSONObject("""{"layout":"$layout","adapt":1$extra}""")
        design.put("pages", JSONArray(List(pages) { JSONObject("""{"blocks":$blocks}""") }))
        return InAppMessage.parse(JSONObject().put("id", "m1").put("trigger", JSONObject().put("event", "app.opened")).put("layout", "modal").put("title", "T").put("body", "B").put("design", design))!!
    }

    private fun activity(theme: Int = android.R.style.Theme_DeviceDefault_DayNight): Activity =
        Robolectric.buildActivity(Activity::class.java).also { it.get().setTheme(theme) }.setup().get()

    private fun View.all(): Sequence<View> = sequenceOf(this) + ((this as? ViewGroup)?.let { g -> (0 until g.childCount).asSequence().flatMap { g.getChildAt(it).all() } } ?: emptySequence())

    private fun settle() = repeat(10) { shadowOf(Looper.getMainLooper()).idle(); Thread.sleep(10) }

    private fun draw(layer: View, name: String) {
        val metrics = RuntimeEnvironment.getApplication().resources.displayMetrics
        val w = metrics.widthPixels
        val h = metrics.heightPixels
        val wrap = layer.layoutParams?.height == ViewGroup.LayoutParams.WRAP_CONTENT
        repeat(2) {
            layer.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, if (wrap) View.MeasureSpec.AT_MOST else View.MeasureSpec.EXACTLY))
            layer.layout(0, 0, layer.measuredWidth, layer.measuredHeight)
        }
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.rgb(235, 238, 244))
        layer.draw(Canvas(bitmap))
        File(out, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    private fun show(m: InAppMessage, name: String, design: EngageDesign? = null): Pair<View, InAppEngine> {
        val engine = InAppEngine(MemoryStorage(), { 1_800_000_000_000L })
        engine.report = { n, p -> reports += n to p }
        val controls = InAppControls(engine, { _, _ -> }, InAppStyle(), FtEngageInApp.DARK, null, null, design)
        val layer = FtEngageInApp.present(activity(), m, controls)!!
        settle()
        draw(layer, name)
        return layer to engine
    }

    private fun texts(v: View) = v.all().filterIsInstance<TextView>().map { it.text.toString() }.toList()

    private val brand = EngageDesign(primary = Color.rgb(11, 122, 90), radius = 12f)

    private fun everyLayout(mode: String) {
        for (layout in listOf("modal", "sheet", "fullscreen", "banner", "carousel")) {
            val (layer, _) = show(message(layout, pages = if (layout == "carousel") 2 else 1), "${layout}_$mode", brand)
            assertNotNull(layer.parent)
            assertTrue("$layout draws its words", texts(layer).containsAll(listOf("Pay your bill", "Pay", "Later", "GOLD25")))
        }
    }

    @Test fun everyLayoutInLight() = everyLayout("light")

    @Config(qualifiers = "+night")
    @Test fun everyLayoutInDark() = everyLayout("dark")

    @Test fun largeTextStacksTheButtons() {
        RuntimeEnvironment.setFontScale(2f)
        val (layer, _) = show(message("modal"), "large_text", brand)
        val pay = layer.all().filterIsInstance<TextView>().first { it.text.toString() == "Pay" }
        assertEquals("one under the other", LinearLayout.VERTICAL, (pay.parent.parent as LinearLayout).orientation)
    }

    @Config(qualifiers = "+ar-rEG-ldrtl")
    @Test fun rightToLeft() {
        RuntimeEnvironment.getApplication().applicationInfo.flags = RuntimeEnvironment.getApplication().applicationInfo.flags or android.content.pm.ApplicationInfo.FLAG_SUPPORTS_RTL
        val (layer, _) = show(message("modal"), "rtl", brand)
        assertEquals(View.LAYOUT_DIRECTION_RTL, layer.layoutDirection)
    }

    @Config(qualifiers = "+land")
    @Test fun shortWindows() {
        show(message("banner"), "landscape_banner", brand)
        show(message("modal"), "landscape_modal", brand)
    }

    @Test fun theLookIsReadFromTheThemeAndWhatWasDeclaredWins() {
        val look = EngageTheme.appLook(activity(android.R.style.Theme_Material_Light), brand, InAppStyle(), FtEngageInApp.DARK)!!
        assertEquals("#0B7A5A", look.light!!["primary"])
        assertEquals("mapped", look.sources["primary"])
        assertEquals("auto", look.sources["surface"])
        assertEquals(null, look.dark)
        assertEquals(12.0, look.card!!, 0.0)
    }

    @Test fun buttonsReportAndClose() {
        val (layer, _) = show(message("modal"), "tap", brand)
        layer.all().filterIsInstance<TextView>().first { it.text.toString() == "Pay" }.performClick()
        assertEquals(listOf("inapp.shown", "inapp.clicked"), reports.map { it.first })
        assertTrue(layer.parent == null)
    }

    @Test fun aSlotFillsFromTheFeedAndCloses() = slotFillsAndCloses(adapt = true)

    @Test fun aSlotDrawsADesignSavedWithoutAdaptAsSaved() = slotFillsAndCloses(adapt = false)

    private fun slotFillsAndCloses(adapt: Boolean) {
        val adaptKey = if (adapt) "\"adapt\":1," else ""
        val feed = JSONObject().put("messages", JSONArray().put(
            JSONObject("""{"id":"s1","trigger":{"event":"app.opened"},"layout":"modal","title":"t","body":"b","slot":"home_top",
                "design":{"layout":"banner",$adaptKey"style":{"background":"#102030"},"pages":[{"blocks":[{"type":"heading","text":"Offer"},{"type":"text","text":"A longer line of words that has to wrap onto a second line in a slot."},{"type":"button","label":"See","actions":[{"type":"openScreen","route":"/offers"}]}]}]}}"""),
        )).toString()
        val tracked = mutableListOf<String>()
        val engage = FtEngage(EngageConfig("pk_test_android", "https://api.example.com/"), MemoryStorage(), object : EngageTransport {
            override fun post(url: String, headers: Map<String, String>, body: String) = 200.also { tracked += body }
            override fun get(url: String, headers: Map<String, String>) = 200 to if ("/v1/in-app" in url) feed else "{}"
        }, { 1_800_000_000_000L }, Executor { it.run() })
        val activity = activity()
        val slot = EngageSlotView(activity, engage, "home_top", design = brand)
        val column = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        column.addView(slot, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        activity.setContentView(column)
        repeat(3) { settle() }
        engage.inApp!!.refresh(force = true)
        settle()
        draw(column, if (adapt) "slot" else "slot_saved")
        assertTrue(texts(slot).contains("Offer"))
        assertTrue(slot.height > 0)
        assertEquals("adaptive only when the design says so", adapt, slot.all().any { it is AdaptiveCard })
        if (!adapt) {
            val card = slot.all().first { it.background != null }
            assertEquals("the saved colour", android.content.res.ColorStateList.valueOf(Color.rgb(16, 32, 48)), (card.background as android.graphics.drawable.GradientDrawable).color)
            assertEquals("flat in your screen", 0f, card.elevation)
        }
        slot.all().filterIsInstance<TextView>().first { it.text.toString() == "See" }.performClick()
        settle()
        assertTrue("going somewhere keeps it", texts(slot).contains("Offer"))
        engage.flush()
        settle()
        assertTrue("the button's label is reported", tracked.any { "inapp.clicked" in it && "\"See\"" in it })
        slot.all().first { it.contentDescription == "Close" }.performClick()
        settle()
        draw(column, if (adapt) "slot_closed" else "slot_saved_closed")
        assertEquals(0, slot.childCount)
        assertEquals(0, slot.height)
    }
}
