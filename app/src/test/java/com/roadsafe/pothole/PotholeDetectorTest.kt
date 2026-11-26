package com.roadsafe.pothole

import org.junit.Assert.assertEquals
import org.junit.Test

class PotholeDetectorTest {

    @Test
    fun decodeAndNms_filtersThreshold_suppressesOverlap_andUnmapsLetterbox320() {
        val anchors = PotholeDetector.DEFAULT_NUM_ANCHORS // 2100
        val out = FloatArray(PotholeDetector.NUM_CHANNELS * anchors)

        // Anchor 0: valid pothole at center (160, 160), size 60x60, score 0.90
        out[0 * anchors + 0] = 160f
        out[1 * anchors + 0] = 160f
        out[2 * anchors + 0] = 60f
        out[3 * anchors + 0] = 60f
        out[4 * anchors + 0] = 0.90f

        // Anchor 1: overlapping box (high IoU with anchor 0), lower score 0.70 -> suppressed
        out[0 * anchors + 1] = 162f
        out[1 * anchors + 1] = 162f
        out[2 * anchors + 1] = 60f
        out[3 * anchors + 1] = 60f
        out[4 * anchors + 1] = 0.70f

        // Anchor 2: below confidence threshold (0.30) -> filtered out
        out[0 * anchors + 2] = 80f
        out[1 * anchors + 2] = 80f
        out[2 * anchors + 2] = 30f
        out[3 * anchors + 2] = 30f
        out[4 * anchors + 2] = 0.30f

        // Simulate 240x320 portrait frame letterboxed into 320x320 -> padX=40, padY=0
        val results = PotholeDetector.decodeAndNms(
            output = out,
            numAnchors = anchors,
            padX = 40f,
            padY = 0f,
            scaledW = 240f,
            scaledH = 320f
        )

        assertEquals(1, results.size)
        val det = results[0]
        assertEquals(0.90f, det.score, 1e-4f)
        // x1 = (130 - 40) / 240 = 90/240, x2 = (190 - 40) / 240 = 150/240
        assertEquals(90f / 240f, det.x1, 1e-4f)
        assertEquals(130f / 320f, det.y1, 1e-4f)
        assertEquals(150f / 240f, det.x2, 1e-4f)
        assertEquals(190f / 320f, det.y2, 1e-4f)
    }
}
