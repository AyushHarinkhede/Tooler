package com.tooler.tooler

import org.junit.Assert.assertEquals
import org.junit.Test

class ToolerFloatingCalcMathTest {

    @Test
    fun percentageMatchesGoogleCalculatorSemantics() {
        assertEquals("950", ToolerFloatingCalcService.evaluateBasicExpression("1900-50%"))
        assertEquals("950", ToolerFloatingCalcService.evaluateBasicExpression("1,900-50%"))
        assertEquals("2850", ToolerFloatingCalcService.evaluateBasicExpression("1900+50%"))
        assertEquals("1180", ToolerFloatingCalcService.evaluateBasicExpression("1000+18%"))
        assertEquals("820", ToolerFloatingCalcService.evaluateBasicExpression("1000-18%"))
        assertEquals("1620", ToolerFloatingCalcService.evaluateBasicExpression("2000-10%-10%"))
        assertEquals("660", ToolerFloatingCalcService.evaluateBasicExpression("500+10%+20%"))
        assertEquals("0.5", ToolerFloatingCalcService.evaluateBasicExpression("50%"))
        assertEquals("100", ToolerFloatingCalcService.evaluateBasicExpression("200×50%"))
        assertEquals("400", ToolerFloatingCalcService.evaluateBasicExpression("200÷50%"))
        assertEquals("101", ToolerFloatingCalcService.evaluateBasicExpression("100+2×50%"))
        assertEquals("100.2", ToolerFloatingCalcService.evaluateBasicExpression("100+10%×2"))
        assertEquals("0.75", ToolerFloatingCalcService.evaluateBasicExpression("50%+50%"))
        assertEquals("10.5", ToolerFloatingCalcService.evaluateBasicExpression("50%+10"))
        assertEquals("99.5", ToolerFloatingCalcService.evaluateBasicExpression("100-50%%"))
    }

    @Test
    fun arithmeticPrecisionAndErrors() {
        assertEquals("0.3", ToolerFloatingCalcService.evaluateBasicExpression("0.1+0.2"))
        assertEquals("0.00002", ToolerFloatingCalcService.evaluateBasicExpression("1e-5+1e-5"))
        assertEquals("950", ToolerFloatingCalcService.evaluateBasicExpression("1900−50%"))
        assertEquals("0", ToolerFloatingCalcService.evaluateBasicExpression("0×-5"))
        assertEquals("Cannot divide by 0", ToolerFloatingCalcService.evaluateBasicExpression("5÷0"))
        assertEquals(null, ToolerFloatingCalcService.evaluateBasicExpression("1900-"))
    }
}
