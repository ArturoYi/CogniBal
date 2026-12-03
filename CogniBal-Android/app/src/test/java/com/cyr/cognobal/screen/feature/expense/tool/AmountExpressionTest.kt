package com.cyr.cognobal.screen.feature.expense.tool

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AmountExpressionTest {
    @Test
    fun singleAmountKeepsATrailingDecimalPoint() {
        assertEquals("12.", sanitizeAmountExpression("12."))
        assertEquals("0.", sanitizeAmountExpression("."))
        assertEquals("8", sanitizeAmountExpression("08"))
        assertEquals("1.23", sanitizeAmountExpression("1.239"))
    }

    @Test
    fun plusStartsAnotherTermAndDropsAnEmptyDecimal() {
        assertEquals("12+", sanitizeAmountExpression("12+"))
        assertEquals("12+", sanitizeAmountExpression("12.+"))
        assertEquals("12+0.", sanitizeAmountExpression("12+."))
        assertEquals("12.5+3.", sanitizeAmountExpression("12.5+3."))
        assertEquals("12.5+3+", sanitizeAmountExpression("12.5+3.+"))
        assertEquals("12+8", sanitizeAmountExpression("12++08"))
        assertEquals("12", sanitizeAmountExpression("+12"))
        assertEquals("", sanitizeAmountExpression("+"))
        assertEquals("12+3", sanitizeAmountExpression("12＋3"))
    }

    @Test
    fun sumUsesCentsSoTenthsDoNotDrift() {
        assertEquals(330L, evaluateAmountExpression("1.10+2.20"))
        assertEquals("3.30", collapseAmountExpression("1.10+2.20"))
        assertEquals("0.30", amountExpressionTotal("0.10+0.20"))
        assertEquals("3", collapseAmountExpression("1.50+1.50"))
        assertEquals("12", collapseAmountExpression("12+"))
        assertEquals("25", collapseAmountExpression("12+8+5"))
        assertEquals("20", collapseAmountExpression("12+8"))
        assertEquals("25", collapseAmountExpression("20+5"))
    }

    @Test
    fun plainAmountDoesNotCollapseIntoADifferentNumber() {
        assertEquals("12.", collapseAmountExpression("12."))
        assertEquals("15", collapseAmountExpression("15"))
        assertNull(amountExpressionTotal("15"))
        assertEquals(0L, evaluateAmountExpression(""))
        assertEquals("0", collapseAmountExpression("0+0"))
    }

    @Test
    fun totalAboveTheEntryLimitIsRejected() {
        assertNull(evaluateAmountExpression("9999999999.99+0.01"))
        assertNull(collapseAmountExpression("5000000000+5000000000"))
        assertNull(amountExpressionTotal("5000000000+5000000000"))
        assertEquals(
            "5000000000+5000000000",
            sanitizeAmountExpression("5000000000+5000000000"),
        )
    }

    @Test
    fun extraTermsPastTheCapAreDropped() {
        val terms = List(25) { "1" }.joinToString("+")
        val kept = List(20) { "1" }.joinToString("+")
        assertEquals(kept, sanitizeAmountExpression(terms))
        assertEquals(kept, sanitizeAmountExpression("$terms+"))
    }

    @Test
    fun displayPutsSpacesAroundEachPlus() {
        assertEquals("12 + 8.5 +", formatAmountExpression("12+8.5+"))
        assertEquals("12 + 3", formatAmountExpression("12+3"))
        assertEquals("15", formatAmountExpression("15"))
    }
}
