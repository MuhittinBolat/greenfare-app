package com.onaysoft.greenfare

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

/** Erişilebilirlik hizmetinin dinlediği uygulamalar ile motorun tanıdığı uygulamalar aynı olmalı. */
class PackageListTest {
    @Test fun sameList() {
        val xml = File("src/main/res/xml/offer_reader.xml").readText()
        val listed = Regex("android:packageNames=\"([^\"]+)\"").find(xml)!!.groupValues[1].split(',').toSet()
        val known = JSONObject(File("../../engine/shared/patterns.json").readText()).getJSONObject("packages").keys().asSequence().toSet()
        assertEquals(known, listed)
    }
}
