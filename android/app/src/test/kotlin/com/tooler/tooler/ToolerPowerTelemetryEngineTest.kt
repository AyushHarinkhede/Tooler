package com.tooler.tooler

import com.tooler.tooler.ToolerPowerTelemetryEngine.HardwareSpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class ToolerPowerTelemetryEngineTest {

    private fun arbitrate(
        sysDesign: Int? = null,
        sysFull: Int? = null,
        powerProfile: Double? = null,
        chargeCounter: Int? = null,
        minPack: Int? = null,
        percentage: Int = 60,
        is2S: Boolean = false,
        dualSysfs: Boolean = false,
        known: HardwareSpec? = null
    ) = ToolerPowerTelemetryEngine.arbitrateDesignCapacity(
        sysfsDesignMahRaw = sysDesign,
        sysfsDesignNode = "battery/charge_full_design",
        sysfsFullMahRaw = sysFull,
        powerProfileMahRaw = powerProfile,
        chargeCounterFullMahRaw = chargeCounter,
        energyCounterFullMahRaw = null,
        minPossiblePackMah = minPack,
        percentage = percentage,
        is2SPackVoltage = is2S,
        hasDualCellSysfs = dualSysfs,
        knownSpec = known
    )

    @Test
    fun singleCellPhoneWithDualCellSysfsNodesIsNotDoubled() {
        val r = arbitrate(sysDesign = 3000, powerProfile = 3000.0, dualSysfs = true)
        assertEquals(3000, r.designMah)
        assertFalse(r.dualCellDetected)
    }

    @Test
    fun singleCellPhoneWithoutReferenceIsNotDoubledBySysfsHints() {
        assertEquals(3400, arbitrate(sysDesign = 3400, dualSysfs = true).designMah)
    }

    @Test
    fun powerProfileWinsWhenKernelDesignAgrees() {
        assertEquals(5000, arbitrate(sysDesign = 4880, powerProfile = 5000.0).designMah)
    }

    @Test
    fun knownProfileUsedWhenFirmwareConfirms() {
        val spec = HardwareSpec(5000, 33, "TurboPower 33W")
        assertEquals(5000, arbitrate(sysDesign = 4900, powerProfile = 5000.0, known = spec).designMah)
    }

    @Test
    fun firmwareConsensusOverridesWrongModelMatch() {
        val wrongVariant = HardwareSpec(6000, 33, "TurboPower 33W")
        assertEquals(5000, arbitrate(sysDesign = 4950, powerProfile = 5000.0, known = wrongVariant).designMah)
    }

    @Test
    fun genuine2SSeriesPackIsSummed() {
        val r = arbitrate(sysDesign = 2500, is2S = true)
        assertEquals(5000, r.designMah)
        assertEquals(true, r.dualCellDetected)
    }

    @Test
    fun halfCellKernelValueDoubledOnlyWhenReferenceIsTwoX() {
        assertEquals(5000, arbitrate(sysDesign = 2500, powerProfile = 5000.0).designMah)
    }

    @Test
    fun inflatedKernelDesignRejectedByMeasuredFullCharge() {
        assertEquals(4000, arbitrate(sysDesign = 8000, powerProfile = 4000.0, sysFull = 3900).designMah)
    }

    @Test
    fun chargeCounterNeverOverridesRatedSource() {
        assertEquals(4500, arbitrate(powerProfile = 4500.0, chargeCounter = 6200).designMah)
    }

    @Test
    fun chargeCounterIgnoredAtLowCharge() {
        assertEquals("Generic Fallback (Hardware Locked)", arbitrate(chargeCounter = 4000, percentage = 20).source)
    }
}
