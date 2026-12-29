package com.tooler.tooler

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

class ToolerStepFilterEngineTest {

    @Test
    fun stationaryPhoneProducesZeroSteps() {
        val engine = ToolerStepFilterEngine()
        var committed = 0
        for (i in 0 until 200) {
            val t = i * 20L
            engine.onGyroscopeSample(0.01f, -0.01f, 0.0f, t)
            val eval = engine.onAccelerometerSample(0.0f, 0.0f, 9.81f, t, includesGravity = true)
            committed += eval.committedSteps
        }
        assertEquals(0, committed)
        assertEquals(ToolerStepFilterEngine.WalkState.IDLE, engine.walkState)
    }

    @Test
    fun chaoticWristShakeWithHighGyroIsRejectedAndBlocksCounterBlip() {
        val engine = ToolerStepFilterEngine()
        var committed = 0
        var sawShake = false
        for (i in 0 until 150) {
            val t = i * 20L
            val shake = (sin(i * 1.1) * 7.5).toFloat()
            engine.onGyroscopeSample(5.5f, 4.2f, -3.1f, t)
            val eval = engine.onAccelerometerSample(shake, -shake * 0.8f, 9.81f + shake, t, includesGravity = true)
            committed += eval.committedSteps
            if (eval.isShakeFiltered) sawShake = true
        }
        assertEquals(0, committed)
        assertTrue(sawShake)
        assertEquals(
            ToolerStepFilterEngine.CounterDeltaDecision.HOLD_AS_NOISE,
            engine.shouldCommitCounterDelta(delta = 3, elapsedSinceLastCounterMs = 1200L, inForegroundLiveObservation = true)
        )
        // Background batch flushes from hardware DSP still commit cleanly
        assertEquals(
            ToolerStepFilterEngine.CounterDeltaDecision.COMMIT,
            engine.shouldCommitCounterDelta(delta = 3, elapsedSinceLastCounterMs = 60_000L, inForegroundLiveObservation = false)
        )
    }

    @Test
    fun shortDetectorBurstBelowConfirmationWindowIsDropped() {
        val engine = ToolerStepFilterEngine()
        var committed = 0
        for (i in 0 until 5) {
            val eval = engine.onHardwareStepDetectorEvent(1000L + i * 520L)
            committed += eval.committedSteps
        }
        assertEquals(0, committed)
        assertEquals(ToolerStepFilterEngine.WalkState.CANDIDATE, engine.walkState)
        assertEquals(5, engine.bufferedStepCount)

        // Pause breaks the walk -> buffer clears without emitting fake steps
        val afterPause = engine.onHardwareStepDetectorEvent(10_000L)
        assertEquals(0, afterPause.committedSteps)
        assertEquals(1, afterPause.tentativeBufferedSteps)
    }

    @Test
    fun sustainedRhythmicWalkingDetectorCommitsRetroactivelyAtEightSteps() {
        val engine = ToolerStepFilterEngine()
        var committed = 0
        for (i in 0 until 7) {
            val eval = engine.onHardwareStepDetectorEvent(1000L + i * 540L)
            committed += eval.committedSteps
        }
        assertEquals(0, committed)

        val eighth = engine.onHardwareStepDetectorEvent(1000L + 7 * 540L)
        assertEquals(8, eighth.committedSteps)
        assertEquals(ToolerStepFilterEngine.WalkState.WALKING, eighth.state)

        val ninth = engine.onHardwareStepDetectorEvent(1000L + 8 * 540L)
        assertEquals(1, ninth.committedSteps)
    }

    @Test
    fun periodicRhythmicImuWalkingConfirmsAndCountsRealSteps() {
        val engine = ToolerStepFilterEngine()
        var committed = 0
        // Simulate ~1.85 Hz walking gait (540ms per step) for 10 seconds at 50 Hz
        for (i in 0 until 500) {
            val t = i * 20L
            val sec = t / 1000.0
            val phase = 2.0 * PI * 1.85 * sec
            val linY = (sin(phase) * 2.8).toFloat()
            val linX = (cos(phase * 0.5) * 0.6).toFloat()
            engine.onGyroscopeSample(
                (sin(phase * 0.5) * 0.45).toFloat(),
                (cos(phase * 0.5) * 0.35).toFloat(),
                0.1f,
                t
            )
            val eval = engine.onAccelerometerSample(linX, linY, 0.2f, t, includesGravity = false)
            committed += eval.committedSteps
        }
        assertTrue("Expected rhythmic walking to commit steps, got $committed", committed >= 8)
        assertFalse(engine.isShakeActive)
    }

    @Test
    fun irregularDetectorTimingResetsInsteadOfCountingNoise() {
        val engine = ToolerStepFilterEngine()
        val erraticTimes = listOf(1000L, 1320L, 2650L, 2970L, 4200L, 4520L)
        var committed = 0
        for (t in erraticTimes) {
            committed += engine.onHardwareStepDetectorEvent(t).committedSteps
        }
        assertEquals(0, committed)
    }
}
