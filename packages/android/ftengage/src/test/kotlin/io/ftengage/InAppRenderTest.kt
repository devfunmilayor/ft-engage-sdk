package io.ftengage

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w360dp-h780dp-xxhdpi")
class InAppRenderTest {
    private var now = 1_800_000_000_000L
    private val reports = mutableListOf<Pair<String, Map<String, String>>>()
    private val tracked = mutableListOf<Pair<String, Map<String, Any?>>>()
    private val out = File(System.getProperty("java.io.tmpdir"), "ftengage-inapp-android").apply { mkdirs() }

    @Before fun seedPictures() {
        val picture = Bitmap.createBitmap(160, 90, Bitmap.Config.ARGB_8888).apply {
            val c = Canvas(this)
            for (i in 0 until 90) c.drawLine(0f, i.toFloat(), 160f, i.toFloat(), android.graphics.Paint().apply { color = Color.rgb(30 + i, 120, 200 - i) })
        }
        for (u in listOf("https://cdn.example.com/a.png", "https://cdn.example.com/hero.png")) InAppImages.seed(u, picture)
    }

    @After fun clean() = InAppImages.clearMemory()

    private fun fixture(name: String) = JSONObject(File("../../contracts/fixtures/valid/inappdesign_$name.json").readText())

    private fun message(design: JSONObject, id: String = "m1"): InAppMessage = InAppMessage.parse(
        JSONObject().put("id", id).put("trigger", JSONObject().put("event", "app.opened")).put("layout", "modal").put("title", "Plain title").put("body", "Plain body")
            .put("delaySeconds", 0).put("maxShows", 1).put("minHoursBetween", 0).put("design", design),
    )!!

    private fun controls(onAction: ((EngageAction) -> Boolean)? = null, onCustom: ((Map<String, Any?>) -> Unit)? = null, style: InAppStyle = InAppStyle()): InAppControls {
        val engine = InAppEngine(MemoryStorage(), { now })
        engine.report = { n, p -> reports += n to p }
        return InAppControls(engine, { n, p -> tracked += n to p }, style, FtEngageInApp.DARK, onAction, onCustom)
    }

    private fun activity(): Activity = Robolectric.buildActivity(Activity::class.java).setup().get()

    private fun View.all(): Sequence<View> = sequenceOf(this) + ((this as? ViewGroup)?.let { g -> (0 until g.childCount).asSequence().flatMap { g.getChildAt(it).all() } } ?: emptySequence())

    private fun settle() = repeat(25) { shadowOf(Looper.getMainLooper()).idle(); Thread.sleep(15) }

    private fun draw(layer: View, name: String): Bitmap {
        val w = RuntimeEnvironment.getApplication().resources.displayMetrics.widthPixels
        val h = RuntimeEnvironment.getApplication().resources.displayMetrics.heightPixels
        val full = (layer.layoutParams as? android.widget.FrameLayout.LayoutParams)?.height != ViewGroup.LayoutParams.WRAP_CONTENT
        layer.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), if (full) View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY) else View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.AT_MOST))
        layer.layout(0, 0, layer.measuredWidth, layer.measuredHeight)
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.rgb(235, 238, 244))
        layer.draw(Canvas(bitmap))
        File(out, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return bitmap
    }

    private fun distinctColours(b: Bitmap): Int {
        val seen = HashSet<Int>()
        for (y in 0 until b.height step 12) for (x in 0 until b.width step 12) seen += b.getPixel(x, y)
        return seen.size
    }

    private fun show(design: JSONObject, name: String, c: InAppControls = controls(), a: Activity = activity()): Triple<Activity, View, InAppControls> {
        val layer = FtEngageInApp.present(a, message(design), c)!!
        settle()
        val bitmap = draw(layer, name)
        assertTrue("$name is drawn, not blank (${distinctColours(bitmap)} colours)", distinctColours(bitmap) >= 4)
        assertNotNull("$name is on screen", layer.parent)
        return Triple(a, layer, c)
    }

    @Test fun everyLayoutIsDrawn() {
        for (n in listOf("modal", "carousel", "image_hotspots", "banner")) show(fixture(n), n)
        show(fixture("modal").put("layout", "sheet"), "sheet")
        show(fixture("modal").put("layout", "fullscreen"), "fullscreen")
        show(fixture("custom"), "custom_without_a_handler_is_the_plain_card")
    }

    @Test fun aStylePicksColoursRadiusAndOverlay() {
        val styled = fixture("modal").put("style", JSONObject().put("background", "#112233").put("text", "#FFEEDD").put("accent", "#FF3366").put("overlay", 0.8).put("radius", 4))
        val (_, layer, _) = show(styled, "styled")
        val texts = layer.all().filterIsInstance<TextView>().filter { it.text == "Meet Gold" }.toList()
        assertEquals(1, texts.size)
        assertEquals(Color.parseColor("#FFEEDD"), texts[0].currentTextColor)
    }

    @Test fun aSizedPartLeavesTheOthersAsTheyWere() {
        for (adapt in listOf(false, true)) {
            fun design(box: JSONObject?) = JSONObject().put("version", 2).put("layout", "modal").put("pages", org.json.JSONArray().put(JSONObject().put("blocks", org.json.JSONArray()
                .put(JSONObject().put("type", "heading").put("text", "Sized parts"))
                .put(JSONObject().put("type", "button").put("label", "Buy now").put("actions", org.json.JSONArray().put(JSONObject().put("type", "close"))).also { if (box != null) it.put("box", JSONObject().put("phone", box)) })
                .put(JSONObject().put("type", "button").put("label", "Later").put("actions", org.json.JSONArray().put(JSONObject().put("type", "close")))))))
                .also { if (adapt) it.put("adapt", 1) }
            fun sizes(d: JSONObject, name: String): List<Pair<Int, Int>> {
                val (_, layer, _) = show(d, name)
                val texts = layer.all().filterIsInstance<TextView>().toList()
                return listOf("Buy now", "Later").map { label -> texts.first { it.text.toString() == label }.let { it.width to it.height } }
            }
            val plain = sizes(design(null), "element_plain_$adapt")
            val sized = sizes(design(JSONObject().put("width", 150).put("height", 90)), "element_sized_$adapt")
            assertEquals("the chosen button", 450 to 270, sized[0])
            assertEquals("the other button", plain[1], sized[1])
        }
    }

    @Test fun theCloseButtonDismissesOnceAndSpeaksForTalkBack() {
        val (_, layer, c) = show(fixture("modal"), "close")
        val close = layer.all().filterIsInstance<TextView>().first { it.contentDescription == "Close" }
        close.performClick()
        close.performClick()
        assertNull(layer.parent)
        assertEquals(listOf("inapp.shown", "inapp.dismissed"), reports.map { it.first })
        assertEquals(emptyList<Pair<String, Map<String, Any?>>>(), tracked)
        assertTrue(c.engine.messages.isEmpty())
    }

    @Test fun aButtonWithActionsReportsOneTapRunsThemInOrderAndLeaves() {
        val seen = mutableListOf<EngageAction>()
        val (_, layer, _) = show(fixture("modal"), "buttons", controls(onAction = { seen += it; it is EngageAction.OpenScreen }))
        layer.all().filterIsInstance<TextView>().first { it.text == "Get it" }.performClick()
        assertEquals(listOf(EngageAction.Track("gold.tapped"), EngageAction.OpenScreen("/cards/:id", mapOf("id" to "gold"))), seen)
        assertEquals(listOf("inapp.shown", "inapp.clicked"), reports.map { it.first })
        assertEquals("the SDK tracked the event the app did not handle", listOf("gold.tapped"), tracked.map { it.first })
        assertEquals("m1", tracked[0].second["message"])
        assertNull(layer.parent)
    }

    @Test fun notNowOnlyClosesAndCountsAsDismissed() {
        val (_, layer, _) = show(fixture("modal"), "notnow")
        layer.all().filterIsInstance<TextView>().first { it.text == "Not now" }.performClick()
        assertEquals(listOf("inapp.shown", "inapp.dismissed"), reports.map { it.first })
    }

    @Test fun aCarouselHasPagesDotsAndPageActions() {
        val (_, layer, _) = show(fixture("carousel"), "carousel_pages")
        val pager = layer.all().filterIsInstance<Pager>().single()
        assertEquals(0, pager.index)
        layer.all().filterIsInstance<TextView>().first { it.text == "Next" }.performClick()
        assertEquals("the Next button on page two goes to the third page", 2, pager.index)
        assertEquals("a page action is a tap but does not close", listOf("inapp.shown", "inapp.clicked"), reports.map { it.first })
        assertNotNull(layer.parent)
        pager.go(0)
        assertEquals(0, pager.index)
        layer.all().filterIsInstance<TextView>().first { it.text == "Copy" }.performClick()
    }

    @Test fun ratingsSendTheirEventWithTheValueOnce() {
        val (_, layer, _) = show(fixture("carousel"), "rating")
        val faces = layer.all().filterIsInstance<TextView>().filter { it.contentDescription?.startsWith("Rate ") == true }.toList()
        assertEquals(5, faces.size)
        faces[3].performClick()
        faces[0].performClick()
        assertEquals(listOf("nps.rated"), tracked.map { it.first })
        assertEquals(mapOf("message" to "m1", "value" to 4), tracked[0].second)
    }

    @Test fun pictureAreasAreTappableAndLabelled() {
        val seen = mutableListOf<EngageAction>()
        val (_, layer, _) = show(fixture("image_hotspots"), "hotspots", controls(onAction = { seen += it; true }))
        val spots = layer.all().filterIsInstance<TextView>().filter { it.contentDescription == "Shop now" || it.contentDescription == "Open" }.toList()
        assertEquals(2, spots.size)
        spots.first { it.contentDescription == "Shop now" }.performClick()
        assertEquals(listOf<EngageAction>(EngageAction.OpenUrl("https://example.com/shop")), seen)
    }

    @Test fun aCustomMessageGoesToTheAppWithItsPayloadAndIsCountedThroughTheHelpers() {
        var got: Map<String, Any?>? = null
        val a = activity()
        val c = controls(onCustom = { got = it })
        val layer = FtEngageInApp.present(a, message(fixture("custom"), "survey"), c)
        assertNull("the app draws it", layer)
        val payload = got!!
        assertEquals("survey", payload["messageId"])
        assertEquals("survey", payload["kind"])
        FtEngageInApp.customClicked("survey")
        FtEngageInApp.customClicked("survey")
        assertEquals(listOf("inapp.shown", "inapp.clicked"), reports.map { it.first })
    }

    @Test fun aBannerAtTheBottomSitsAtTheBottom() {
        val a = activity()
        val layer = FtEngageInApp.present(a, message(fixture("banner")), controls())!!
        assertEquals(android.view.Gravity.BOTTOM, (layer.layoutParams as android.widget.FrameLayout.LayoutParams).gravity)
        val top = FtEngageInApp.present(a, message(fixture("banner").put("position", "top"), "m2"), controls())!!
        assertEquals(android.view.Gravity.TOP, (top.layoutParams as android.widget.FrameLayout.LayoutParams).gravity)
        assertNull("only one message is on screen", layer.parent)
    }

    @Test fun aPictureThatCannotBeLoadedIsLeftOutAndTheMessageStillShows() {
        InAppImages.clearMemory()
        val a = activity()
        val layer = FtEngageInApp.present(a, message(fixture("modal").also { it.getJSONArray("pages").getJSONObject(0).getJSONArray("blocks").getJSONObject(0).put("url", "https://127.0.0.1:9/none.png") }), controls())!!
        repeat(80) { settle(); if (layer.all().filterIsInstance<AspectImage>().all { it.visibility == View.GONE }) return@repeat }
        assertTrue(layer.all().filterIsInstance<AspectImage>().all { it.visibility == View.GONE })
        assertTrue(layer.all().filterIsInstance<TextView>().any { it.text == "Meet Gold" })
    }

    @Test fun aPlainCardFromAnOlderServerStillDrawsAndItsLinkReachesTheHandler() {
        val seen = mutableListOf<EngageAction>()
        val m = InAppMessage.parse(JSONObject("""{"id":"old","trigger":{"event":"app.opened"},"layout":"modal","title":"Finish your profile","body":"Add a photo.","buttonLabel":"Add photo","actionUrl":"myapp://profile/photo","delaySeconds":0,"maxShows":1,"minHoursBetween":0}"""))!!
        val layer = FtEngageInApp.present(activity(), m, controls(onAction = { seen += it; true }))!!
        draw(layer, "plain_card")
        layer.all().filterIsInstance<TextView>().first { it.text == "Add photo" }.performClick()
        assertEquals(listOf<EngageAction>(EngageAction.DeepLink("myapp://profile/photo")), seen)
        assertEquals(listOf("inapp.shown", "inapp.clicked"), reports.map { it.first })
    }
}

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w360dp-h780dp-night-xxhdpi")
class InAppDarkRenderTest {
    @Test fun atNightTheCardUsesTheDarkSurface() {
        val engine = InAppEngine(MemoryStorage(), { 1_800_000_000_000L })
        val c = InAppControls(engine, { _, _ -> }, InAppStyle(), FtEngageInApp.DARK, null, null)
        val m = InAppMessage.parse(JSONObject("""{"id":"d","trigger":{"event":"e"},"layout":"modal","title":"Night","body":"Dark card","delaySeconds":0,"maxShows":1,"minHoursBetween":0}"""))!!
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val layer = FtEngageInApp.present(activity, m, c)!!
        repeat(25) { shadowOf(Looper.getMainLooper()).idle(); Thread.sleep(15) }
        val w = RuntimeEnvironment.getApplication().resources.displayMetrics.widthPixels
        val h = RuntimeEnvironment.getApplication().resources.displayMetrics.heightPixels
        layer.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
        layer.layout(0, 0, w, h)
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        layer.draw(Canvas(bitmap))
        val card = (layer as ViewGroup).getChildAt(0)
        val pixel = bitmap.getPixel(card.left + card.width / 2, card.top + 6)
        assertEquals("pixel ${Integer.toHexString(pixel)}", Color.rgb(24, 26, 31), pixel)
        File(System.getProperty("java.io.tmpdir"), "ftengage-inapp-android").mkdirs()
        File(System.getProperty("java.io.tmpdir"), "ftengage-inapp-android/dark.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
}
