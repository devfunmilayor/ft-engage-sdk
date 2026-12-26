package io.ftengage

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File

/** Every shared fixture must resolve to the look it says. */
@RunWith(RobolectricTestRunner::class)
class AdaptTest {
    private fun scheme(j: JSONObject?) = EngageScheme(
        j?.opt("surface") as? String, j?.opt("onSurface") as? String, j?.opt("onSurfaceMuted") as? String,
        j?.opt("outline") as? String, j?.opt("primary") as? String, j?.opt("onPrimary") as? String,
    )

    private fun shape(j: JSONObject?): EngageShape {
        fun n(k: String) = (j?.opt(k) as? Number)?.toDouble()
        return EngageShape(n("card"), n("button"), n("buttonHeight"), j?.opt("font") as? String, j?.opt("headingFont") as? String, n("baseSize"), n("space"))
    }

    private fun env(j: JSONObject): EngageLookEnv {
        val mapped = j.optJSONObject("mapped")
        val auto = j.optJSONObject("auto")
        return EngageLookEnv(
            j.getDouble("width"), j.getDouble("height"), j.optBoolean("dark"), j.optBoolean("highContrast"), j.optBoolean("forcedColors"),
            j.optBoolean("reducedMotion"), j.optBoolean("rtl"), j.optDouble("textScale", 1.0),
            scheme(mapped?.optJSONObject("light")), scheme(mapped?.optJSONObject("dark")), shape(mapped),
            scheme(auto?.optJSONObject("colors")), shape(auto), scheme(j.optJSONObject("system")),
        )
    }

    private fun orNull(v: Any?) = v ?: JSONObject.NULL

    /** The look as the fixtures write it. */
    private fun json(look: EngageLook): JSONObject {
        val c = look.colors
        val f = look.frame
        return JSONObject()
            .put("colors", JSONObject().put("surface", c.surface).put("onSurface", c.onSurface).put("muted", c.muted).put("outline", c.outline).put("primary", c.primary).put("onPrimary", c.onPrimary).put("accentText", c.accentText))
            .put("primaryOutline", look.primaryOutline)
            .put("shape", JSONObject().put("card", look.cardRadius).put("button", look.buttonRadius).put("buttonHeight", look.buttonHeight))
            .put("font", JSONObject().put("family", orNull(look.font)).put("heading", orNull(look.headingFont)).put("baseSize", look.baseSize))
            .put("space", look.space)
            .put("frame", JSONObject().put("window", f.window).put("short", f.short).put("presentation", f.presentation).put("width", f.width).put("place", f.place).put("imageBeside", f.imageBeside).put("maxLines", orNull(f.maxLines)).put("stackButtons", f.stackButtons))
            .put("pages", JSONArray(look.pages.map { p ->
                JSONObject().put("rows", JSONArray(p.rows.map { JSONObject().put("blocks", JSONArray(it.blocks)).put("stacked", it.stacked) })).put("aligns", JSONArray(p.aligns.map(::orNull)))
            }))
            .put("motion", look.motion).put("dir", if (look.rtl) "rtl" else "ltr").put("textScale", look.textScale).put("dark", look.dark)
    }

    /** Numbers compare as numbers, keys in any order. */
    private fun plain(v: Any?): Any? = when (v) {
        is JSONObject -> v.keys().asSequence().associateWith { plain(v.get(it)) }
        is JSONArray -> (0 until v.length()).map { plain(v.get(it)) }
        is Number -> v.toDouble()
        JSONObject.NULL -> null
        else -> v
    }

    @Test fun everyFixtureResolvesAsItSays() {
        val files = File("../../contracts/fixtures/adapt").listFiles { f -> f.extension == "json" }!!
        assertTrue(files.size >= 36)
        for (file in files) {
            val j = JSONObject(file.readText())
            val design = InAppDesign.parse(j.getJSONObject("design"))!!
            val look = resolveLook(design, env(j.getJSONObject("env")))
            if (j.isNull("look")) assertNull(file.name, look) else assertEquals(file.name, plain(j.getJSONObject("look")), plain(json(look!!)))
        }
    }

    @Test fun theNewFieldsAreReadAndHalfADarkPairIsDropped() {
        val design = InAppDesign.parse(
            JSONObject("""{"layout":"modal","adapt":1,"style":{"dark":{"background":"#000000","accent":"#112233","buttonText":"#FFFFFF"}},
                "pages":[{"blocks":[{"type":"text","text":"a","align":"justify","row":2},{"type":"heading","text":"b","align":"justify","row":13},{"type":"nope"},{"type":"divider","align":"end","row":true}]}]}"""),
        )!!
        assertEquals(1, design.adapt)
        assertEquals(DarkColors(accent = "#112233", buttonText = "#FFFFFF"), design.style.dark)
        assertEquals(listOf(listOf(BlockLayout("justify", 2), BlockLayout(), BlockLayout("end"))), design.layouts)
        assertNull(InAppDesign.parse(JSONObject("""{"layout":"modal","adapt":true,"pages":[{"blocks":[{"type":"divider"}]}]}"""))!!.adapt)
    }
}
