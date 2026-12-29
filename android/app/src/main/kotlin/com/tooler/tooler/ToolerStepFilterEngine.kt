package com.tooler.tooler

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Pure-Kotlin Multi-Sensor IMU Step Validation & Anti-Shake Fusion Engine.
 *
 * Implements standard research-backed pedestrian dead-reckoning (PDR) filtering:
 * 1. Orientation-independent linear acceleration magnitude (gravity removal via
 *    high-pass/EMA or native TYPE_LINEAR_ACCELERATION).
 * 2. Low-pass (~3.2 Hz) & sliding-mean DC removal targeting the human gait band (0.5–3.0 Hz).
 * 3. Stationary variance floor + high-frequency/erratic shake ceiling cross-checked
 *    with gyroscope angular velocity magnitude (ω = sqrt(gx² + gy² + gz²)).
 * 4. Normalized Autocorrelation Function (ACF) periodicity check across human walking lags
 *    (0.28s–1.45s => 41–214 spm) on uniformly resampled 25 Hz windows.
 * 5. Adaptive peak/valley detection with 280ms refractory period and cadence CV gating.
 * 6. State machine (IDLE -> CANDIDATE -> WALKING) with an 8-step confirmation buffer so
 *    shaking, tilting, typing, or picking up the phone never emits fake steps.
 */
class ToolerStepFilterEngine(
    private val confirmationSteps: Int = DEFAULT_CONFIRMATION_STEPS,
    private val minStepIntervalMs: Long = DEFAULT_MIN_STEP_INTERVAL_MS,
    private val maxStepIntervalMs: Long = DEFAULT_MAX_STEP_INTERVAL_MS,
    private val walkPauseResetMs: Long = DEFAULT_WALK_PAUSE_RESET_MS,
    private val shakeCooldownMs: Long = DEFAULT_SHAKE_COOLDOWN_MS,
    private val maxCadenceCv: Double = DEFAULT_MAX_CADENCE_CV,
    private val minAutocorrelation: Double = DEFAULT_MIN_AUTOCORRELATION,
    private val minPeakAmplitude: Double = DEFAULT_MIN_PEAK_AMPLITUDE,
    private val maxPeakAmplitude: Double = DEFAULT_MAX_PEAK_AMPLITUDE
) {
    companion object {
        const val DEFAULT_CONFIRMATION_STEPS = 8
        const val DEFAULT_MIN_STEP_INTERVAL_MS = 280L
        const val DEFAULT_MAX_STEP_INTERVAL_MS = 1600L
        const val DEFAULT_WALK_PAUSE_RESET_MS = 2200L
        const val DEFAULT_SHAKE_COOLDOWN_MS = 1500L
        const val DEFAULT_MAX_CADENCE_CV = 0.38
        const val DEFAULT_MIN_AUTOCORRELATION = 0.40
        const val DEFAULT_MIN_PEAK_AMPLITUDE = 0.80
        const val DEFAULT_MAX_PEAK_AMPLITUDE = 14.5

        private const val WINDOW_MS = 2200L
        private const val RESAMPLE_HZ = 25
        private const val RESAMPLE_STEP_MS = 1000.0 / RESAMPLE_HZ // 40ms
        private const val RESAMPLE_COUNT = 55 // 2.2s @ 25Hz
        private const val MIN_WINDOW_SPAN_MS = 950L
        private const val STATIONARY_VARIANCE_FLOOR = 0.12
        private const val SHAKE_VARIANCE_CEILING = 32.0
        private const val SHAKE_GYRO_MEAN_RAD_S = 3.6
        private const val SHAKE_GYRO_PEAK_RAD_S = 6.5
        private const val MAX_GAIT_ZERO_CROSSING_HZ = 6.5
        private const val ACF_EVAL_INTERVAL_MS = 120L
        private const val GRAVITY_TAU_MS = 420.0
        private const val LOW_PASS_TAU_MS = 50.0 // ~3.18 Hz cutoff
    }

    enum class WalkState {
        IDLE,
        CANDIDATE,
        WALKING
    }

    data class Sample(
        val timestampMs: Long,
        val value: Double
    )

    data class StepEvaluation(
        val committedSteps: Int,
        val state: WalkState,
        val isShakeFiltered: Boolean,
        val periodicityScore: Double,
        val cadenceSpm: Double,
        val tentativeBufferedSteps: Int
    )

    // Gravity removal state (used when raw TYPE_ACCELEROMETER is fed)
    private var hasGravityEstimate = false
    private var gravX = 0.0
    private var gravY = 0.0
    private var gravZ = 0.0

    // Low-pass filtered linear accel state
    private var lastAccelMs = -1L
    private var filteredLinearMag = 0.0
    private var lastAcfEvalMs = -1L
    private var cachedPeriodicity = 0.0

    // Rolling sensor windows
    private val accelWindow = ArrayDeque<Sample>()
    private val gyroWindow = ArrayDeque<Sample>()
    private val stepTimestamps = ArrayDeque<Long>()

    // Detector step-sensor confirmation queue (for hardware TYPE_STEP_DETECTOR)
    private val detectorTimestamps = ArrayDeque<Long>()
    private var isDetectorConfirmed = false
    private var detectorBuffered = 0

    // Peak/valley tracking
    private var inPeakPhase = false
    private var candidatePeakValue = 0.0
    private var candidatePeakMs = -1L
    private var lastAcceptedPeakMs = -1L
    private var localValleyValue = 0.0

    // Output state
    @Volatile
    var walkState: WalkState = WalkState.IDLE
        private set

    @Volatile
    var isShakeActive: Boolean = false
        private set

    @Volatile
    var lastShakeDetectedMs: Long = -1L
        private set

    @Volatile
    var lastPeriodicityScore: Double = 0.0
        private set

    @Volatile
    var lastCadenceSpm: Double = 0.0
        private set

    @Volatile
    var bufferedStepCount: Int = 0
        private set

    @Volatile
    var totalRejectedShakeEvents: Int = 0
        private set

    @Volatile
    var hasRecentGyroData: Boolean = false
        private set

    private var lastGyroMs = -1L

    fun reset() {
        hasGravityEstimate = false
        gravX = 0.0
        gravY = 0.0
        gravZ = 0.0
        lastAccelMs = -1L
        filteredLinearMag = 0.0
        lastAcfEvalMs = -1L
        cachedPeriodicity = 0.0
        accelWindow.clear()
        gyroWindow.clear()
        stepTimestamps.clear()
        detectorTimestamps.clear()
        isDetectorConfirmed = false
        detectorBuffered = 0
        inPeakPhase = false
        candidatePeakValue = 0.0
        candidatePeakMs = -1L
        lastAcceptedPeakMs = -1L
        localValleyValue = 0.0
        walkState = WalkState.IDLE
        isShakeActive = false
        lastShakeDetectedMs = -1L
        lastPeriodicityScore = 0.0
        lastCadenceSpm = 0.0
        bufferedStepCount = 0
        hasRecentGyroData = false
        lastGyroMs = -1L
    }

    /**
     * Feeds a gyroscope sample (rad/s) to cross-check rotational patterns and reject
     * erratic in-place wrist shaking, twisting, or flat-surface phone vibration.
     */
    fun onGyroscopeSample(gx: Float, gy: Float, gz: Float, timestampMs: Long) {
        val omega = sqrt((gx * gx + gy * gy + gz * gz).toDouble())
        if (!omega.isFinite()) return

        lastGyroMs = timestampMs
        hasRecentGyroData = true
        gyroWindow.addLast(Sample(timestampMs, omega))
        pruneWindow(gyroWindow, timestampMs)

        if (omega > SHAKE_GYRO_PEAK_RAD_S) {
            markShake(timestampMs)
        }
    }

    /**
     * Feeds a linear acceleration sample (m/s^2, gravity already removed) or raw
     * accelerometer sample (`includesGravity = true`).
     */
    fun onAccelerometerSample(
        ax: Float,
        ay: Float,
        az: Float,
        timestampMs: Long,
        includesGravity: Boolean
    ): StepEvaluation {
        val dx = ax.toDouble()
        val dy = ay.toDouble()
        val dz = az.toDouble()
        if (!dx.isFinite() || !dy.isFinite() || !dz.isFinite()) {
            return snapshot(0)
        }

        val dtMs = if (lastAccelMs > 0L && timestampMs > lastAccelMs) {
            (timestampMs - lastAccelMs).toDouble().coerceIn(5.0, 200.0)
        } else {
            20.0
        }
        lastAccelMs = timestampMs

        val linX: Double
        val linY: Double
        val linZ: Double
        if (includesGravity) {
            if (!hasGravityEstimate) {
                gravX = dx
                gravY = dy
                gravZ = dz
                hasGravityEstimate = true
            } else {
                val alphaG = GRAVITY_TAU_MS / (GRAVITY_TAU_MS + dtMs)
                gravX = alphaG * gravX + (1.0 - alphaG) * dx
                gravY = alphaG * gravY + (1.0 - alphaG) * dy
                gravZ = alphaG * gravZ + (1.0 - alphaG) * dz
            }
            linX = dx - gravX
            linY = dy - gravY
            linZ = dz - gravZ
        } else {
            linX = dx
            linY = dy
            linZ = dz
        }

        // Compute signed magnitude along dominant axis projection via magnitude + DC centering
        val rawMag = sqrt(linX * linX + linY * linY + linZ * linZ)
        val alphaLp = LOW_PASS_TAU_MS / (LOW_PASS_TAU_MS + dtMs)
        filteredLinearMag = alphaLp * filteredLinearMag + (1.0 - alphaLp) * rawMag

        accelWindow.addLast(Sample(timestampMs, filteredLinearMag))
        pruneWindow(accelWindow, timestampMs)

        // Expire stale gyro samples
        if (lastGyroMs > 0L && (timestampMs - lastGyroMs) > 2500L) {
            hasRecentGyroData = false
            gyroWindow.clear()
        }

        // Decay shake cooldown
        if (isShakeActive && lastShakeDetectedMs > 0L &&
            (timestampMs - lastShakeDetectedMs) > shakeCooldownMs
        ) {
            isShakeActive = false
        }

        // Pause timeout resets uncommitted candidate buffer and exits walking state
        if (lastAcceptedPeakMs > 0L && (timestampMs - lastAcceptedPeakMs) > walkPauseResetMs) {
            clearStepBuffer()
        }

        // Analyze sliding window variance, zero crossings, gyro energy & shake ceiling
        val stats = computeWindowStats()
        if (stats.spanMs < MIN_WINDOW_SPAN_MS || accelWindow.size < 12) {
            return snapshot(0)
        }

        // 1. Stationary lock
        if (stats.variance < STATIONARY_VARIANCE_FLOOR) {
            if (lastAcceptedPeakMs <= 0L || (timestampMs - lastAcceptedPeakMs) > maxStepIntervalMs) {
                clearStepBuffer()
            }
            return snapshot(0)
        }

        // 2. Chaotic shake / erratic jitter rejection
        val gyroMean = if (hasRecentGyroData && gyroWindow.isNotEmpty()) {
            gyroWindow.sumOf { it.value } / gyroWindow.size
        } else {
            -1.0
        }
        val isChaoticAccel = stats.variance > SHAKE_VARIANCE_CEILING
        val isChaoticGyro = gyroMean > SHAKE_GYRO_MEAN_RAD_S
        val isHighFreqJitter = stats.zeroCrossingHz > MAX_GAIT_ZERO_CROSSING_HZ
        // Phone vibrating flat on a table/car mount: accel oscillates without any rotational sway
        val isFlatVibration = hasRecentGyroData && gyroWindow.size >= 8 &&
            gyroMean < 0.035 && stats.variance in 0.12..1.6 && stats.zeroCrossingHz > 3.2

        if (isChaoticAccel || isChaoticGyro || isHighFreqJitter || isFlatVibration) {
            markShake(timestampMs)
            return snapshot(0)
        }

        if (isShakeActive) {
            return snapshot(0)
        }

        // 3. Periodic autocorrelation evaluation (throttled for low CPU)
        if (lastAcfEvalMs < 0L || (timestampMs - lastAcfEvalMs) >= ACF_EVAL_INTERVAL_MS) {
            lastAcfEvalMs = timestampMs
            cachedPeriodicity = computeMaxAutocorrelation(stats.mean)
            lastPeriodicityScore = cachedPeriodicity
        }

        // 4. Adaptive peak/valley detection on DC-centered filtered magnitude
        val centered = filteredLinearMag - stats.mean
        val stdDev = sqrt(stats.variance)
        val dynamicThreshold = max(minPeakAmplitude * 0.42, min(stdDev * 0.72, maxPeakAmplitude * 0.5))
        var committed = 0

        if (centered > dynamicThreshold) {
            if (!inPeakPhase) {
                inPeakPhase = true
                candidatePeakValue = centered
                candidatePeakMs = timestampMs
            } else if (centered > candidatePeakValue) {
                candidatePeakValue = centered
                candidatePeakMs = timestampMs
            }
        } else if (inPeakPhase && centered < (dynamicThreshold * 0.25)) {
            inPeakPhase = false
            val peakSwing = candidatePeakValue - localValleyValue
            val validAmplitude = peakSwing >= minPeakAmplitude && candidatePeakValue <= maxPeakAmplitude
            val dtStep = if (lastAcceptedPeakMs > 0L) candidatePeakMs - lastAcceptedPeakMs else Long.MAX_VALUE

            if (validAmplitude && dtStep >= minStepIntervalMs) {
                if (lastAcceptedPeakMs > 0L && dtStep > maxStepIntervalMs) {
                    clearStepBuffer()
                }
                lastAcceptedPeakMs = candidatePeakMs
                stepTimestamps.addLast(candidatePeakMs)
                while (stepTimestamps.size > 12) {
                    stepTimestamps.removeFirst()
                }
                updateCadenceMetrics()

                val cadenceOk = stepTimestamps.size < 4 || computeCadenceCv() <= maxCadenceCv
                val periodicOk = cachedPeriodicity >= minAutocorrelation

                if (walkState == WalkState.WALKING) {
                    if (cadenceOk && periodicOk) {
                        committed = 1
                    } else if (!cadenceOk) {
                        clearStepBuffer()
                    }
                } else {
                    walkState = WalkState.CANDIDATE
                    bufferedStepCount = stepTimestamps.size
                    if (stepTimestamps.size >= confirmationSteps && cadenceOk && periodicOk) {
                        walkState = WalkState.WALKING
                        committed = stepTimestamps.size
                        bufferedStepCount = 0
                    }
                }
            }
            localValleyValue = centered
        } else if (centered < localValleyValue) {
            localValleyValue = centered
        }

        // Gentle relaxation of valley tracker so threshold adapts cleanly
        localValleyValue *= 0.96

        return snapshot(committed)
    }

    /**
     * Evaluates a hardware TYPE_STEP_DETECTOR tick with the same confirmation buffer
     * and anti-shake gate. Never commits until [confirmationSteps] rhythmic steps occur.
     */
    fun onHardwareStepDetectorEvent(timestampMs: Long): StepEvaluation {
        if (isShakeActive && lastShakeDetectedMs > 0L &&
            (timestampMs - lastShakeDetectedMs) <= shakeCooldownMs
        ) {
            detectorTimestamps.clear()
            isDetectorConfirmed = false
            detectorBuffered = 0
            return snapshot(0)
        }

        if (detectorTimestamps.isNotEmpty()) {
            val delta = timestampMs - detectorTimestamps.last()
            if (delta < minStepIntervalMs) {
                return snapshot(0)
            }
            if (delta > maxStepIntervalMs) {
                detectorTimestamps.clear()
                isDetectorConfirmed = false
                detectorBuffered = 0
            }
        }

        detectorTimestamps.addLast(timestampMs)
        while (detectorTimestamps.size > 16) {
            detectorTimestamps.removeFirst()
        }

        val cadenceOk = detectorTimestamps.size < 4 || computeIntervalCv(detectorTimestamps) <= maxCadenceCv
        if (!cadenceOk) {
            detectorTimestamps.clear()
            isDetectorConfirmed = false
            detectorBuffered = 0
            return snapshot(0)
        }

        var committed = 0
        if (!isDetectorConfirmed) {
            detectorBuffered = detectorTimestamps.size
            bufferedStepCount = detectorBuffered
            walkState = WalkState.CANDIDATE
            if (detectorTimestamps.size >= confirmationSteps) {
                isDetectorConfirmed = true
                walkState = WalkState.WALKING
                committed = detectorTimestamps.size
                detectorBuffered = 0
                bufferedStepCount = 0
            }
        } else {
            walkState = WalkState.WALKING
            committed = 1
        }
        return snapshot(committed)
    }

    /**
     * Decides whether a hardware TYPE_STEP_COUNTER delta should be committed immediately,
     * held in a pending buffer (to reject tiny in-place shake bumps while live in foreground),
     * or rejected as shake noise.
     */
    fun shouldCommitCounterDelta(
        delta: Int,
        elapsedSinceLastCounterMs: Long,
        inForegroundLiveObservation: Boolean
    ): CounterDeltaDecision {
        if (delta <= 0) return CounterDeltaDecision.IGNORE
        // Background batch flushes (screen off / Doze / JobScheduler) come from the DSP hub
        if (!inForegroundLiveObservation || elapsedSinceLastCounterMs >= 15_000L) {
            return CounterDeltaDecision.COMMIT
        }
        // Large or confirmed walking deltas are genuine locomotion
        if (delta >= confirmationSteps || walkState == WalkState.WALKING || isDetectorConfirmed) {
            return CounterDeltaDecision.COMMIT
        }
        // Tiny foreground bump during active shake detection -> hold and drop if no walk follows
        if (isShakeActive && delta < confirmationSteps) {
            return CounterDeltaDecision.HOLD_AS_NOISE
        }
        return CounterDeltaDecision.COMMIT
    }

    enum class CounterDeltaDecision {
        IGNORE,
        COMMIT,
        HOLD_AS_NOISE
    }

    fun isShakeLikelyNow(nowMs: Long): Boolean {
        return isShakeActive && lastShakeDetectedMs > 0L &&
            (nowMs - lastShakeDetectedMs) <= shakeCooldownMs
    }

    fun clearDetectorBuffer() {
        detectorTimestamps.clear()
        isDetectorConfirmed = false
        detectorBuffered = 0
        if (walkState != WalkState.WALKING && stepTimestamps.isEmpty()) {
            bufferedStepCount = 0
            walkState = WalkState.IDLE
        }
    }

    private fun clearStepBuffer() {
        stepTimestamps.clear()
        bufferedStepCount = detectorBuffered
        if (!isDetectorConfirmed && detectorBuffered == 0) {
            walkState = WalkState.IDLE
        } else if (!isDetectorConfirmed) {
            walkState = WalkState.CANDIDATE
        }
        inPeakPhase = false
        candidatePeakValue = 0.0
        localValleyValue = 0.0
        lastCadenceSpm = 0.0
    }

    private fun markShake(timestampMs: Long) {
        isShakeActive = true
        lastShakeDetectedMs = timestampMs
        totalRejectedShakeEvents++
        clearStepBuffer()
        detectorTimestamps.clear()
        isDetectorConfirmed = false
        detectorBuffered = 0
        bufferedStepCount = 0
        walkState = WalkState.IDLE
    }

    private fun pruneWindow(window: ArrayDeque<Sample>, nowMs: Long) {
        val cutoff = nowMs - WINDOW_MS
        while (window.isNotEmpty() && window.first().timestampMs < cutoff) {
            window.removeFirst()
        }
    }

    private data class WindowStats(
        val mean: Double,
        val variance: Double,
        val zeroCrossingHz: Double,
        val spanMs: Long
    )

    private fun computeWindowStats(): WindowStats {
        val n = accelWindow.size
        if (n < 2) return WindowStats(0.0, 0.0, 0.0, 0L)
        val spanMs = (accelWindow.last().timestampMs - accelWindow.first().timestampMs).coerceAtLeast(1L)
        var sum = 0.0
        for (s in accelWindow) sum += s.value
        val mean = sum / n

        var varSum = 0.0
        var crossings = 0
        var prev = accelWindow.first().value - mean
        for (s in accelWindow) {
            val d = s.value - mean
            varSum += d * d
            if ((prev < 0.0 && d >= 0.0) || (prev >= 0.0 && d < 0.0)) {
                crossings++
            }
            prev = d
        }
        val zcrHz = (crossings / 2.0) / (spanMs / 1000.0)
        return WindowStats(mean, varSum / n, zcrHz, spanMs)
    }

    /**
     * Resamples the irregular sensor window to uniform 25 Hz and computes the peak
     * normalized autocorrelation across human walking/running lags (280ms–1450ms).
     */
    private fun computeMaxAutocorrelation(mean: Double): Double {
        if (accelWindow.size < 12) return 0.0
        val startMs = accelWindow.first().timestampMs.toDouble()
        val endMs = accelWindow.last().timestampMs.toDouble()
        val totalSpan = endMs - startMs
        if (totalSpan < MIN_WINDOW_SPAN_MS) return 0.0

        val count = min(RESAMPLE_COUNT, (totalSpan / RESAMPLE_STEP_MS).toInt() + 1)
        if (count < 20) return 0.0

        val uniform = DoubleArray(count)
        var srcIdx = 0
        val srcSize = accelWindow.size
        for (i in 0 until count) {
            val t = startMs + i * RESAMPLE_STEP_MS
            while (srcIdx + 1 < srcSize && accelWindow[srcIdx + 1].timestampMs < t) {
                srcIdx++
            }
            if (srcIdx + 1 >= srcSize) {
                uniform[i] = accelWindow[srcSize - 1].value - mean
            } else {
                val a = accelWindow[srcIdx]
                val b = accelWindow[srcIdx + 1]
                val segDt = (b.timestampMs - a.timestampMs).coerceAtLeast(1L).toDouble()
                val frac = ((t - a.timestampMs) / segDt).coerceIn(0.0, 1.0)
                uniform[i] = (a.value + (b.value - a.value) * frac) - mean
            }
        }

        var r0 = 0.0
        for (v in uniform) r0 += v * v
        if (r0 <= 1e-6) return 0.0

        val minLag = 7 // 280ms @ 25Hz
        val maxLag = min(36, count - 6) // 1440ms @ 25Hz
        if (maxLag <= minLag) return 0.0

        var maxNorm = 0.0
        for (lag in minLag..maxLag) {
            var sum = 0.0
            val upper = count - lag
            var denomA = 0.0
            var denomB = 0.0
            for (i in 0 until upper) {
                val v1 = uniform[i]
                val v2 = uniform[i + lag]
                sum += v1 * v2
                denomA += v1 * v1
                denomB += v2 * v2
            }
            val denom = sqrt(denomA * denomB)
            if (denom > 1e-6) {
                val norm = sum / denom
                if (norm > maxNorm) maxNorm = norm
            }
        }
        return maxNorm.coerceIn(0.0, 1.0)
    }

    private fun updateCadenceMetrics() {
        if (stepTimestamps.size < 2) {
            lastCadenceSpm = 0.0
            return
        }
        val window = stepTimestamps.takeLast(6)
        val dtTotal = (window.last() - window.first()).coerceAtLeast(1L)
        val spm = ((window.size - 1) * 60_000.0) / dtTotal
        lastCadenceSpm = spm.coerceIn(35.0, 220.0)
    }

    private fun computeCadenceCv(): Double = computeIntervalCv(stepTimestamps)

    private fun computeIntervalCv(timestamps: ArrayDeque<Long>): Double {
        if (timestamps.size < 3) return 0.0
        val recent = timestamps.takeLast(6)
        val intervals = DoubleArray(recent.size - 1)
        for (i in 1 until recent.size) {
            intervals[i - 1] = (recent[i] - recent[i - 1]).toDouble()
        }
        val mean = intervals.average()
        if (mean <= 0.0) return 1.0
        var sumSq = 0.0
        for (v in intervals) {
            val diff = v - mean
            sumSq += diff * diff
        }
        val std = sqrt(sumSq / intervals.size)
        return std / mean
    }

    private fun snapshot(committed: Int): StepEvaluation {
        return StepEvaluation(
            committedSteps = committed,
            state = walkState,
            isShakeFiltered = isShakeActive,
            periodicityScore = lastPeriodicityScore,
            cadenceSpm = lastCadenceSpm,
            tentativeBufferedSteps = bufferedStepCount
        )
    }
}
