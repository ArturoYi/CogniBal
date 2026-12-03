package com.cyr.cognobal.screen.feature.bill

import org.junit.Assert.assertEquals
import org.junit.Test

class BillRowSplitTest {
    @Test
    fun shortAmountKeepsHalfTheRowForEachSide() {
        val split = splitBillRowWidths(total = 300, amountTextWidth = 80, gap = 14, minLeading = 56)

        assertEquals(143, split.amountSlot)
        assertEquals(143, split.leadingMax)
    }

    @Test
    fun amountWiderThanHalfBorrowsFromTheLeadingSide() {
        val split = splitBillRowWidths(total = 300, amountTextWidth = 200, gap = 14, minLeading = 56)

        assertEquals(200, split.amountSlot)
        assertEquals(86, split.leadingMax)
    }

    @Test
    fun amountKeepsItsTextWhenItNoLongerFitsBesideTheIcon() {
        val split = splitBillRowWidths(total = 300, amountTextWidth = 250, gap = 14, minLeading = 56)

        assertEquals(250, split.amountSlot)
        assertEquals(36, split.leadingMax)
    }

    @Test
    fun amountWiderThanTheRowCapsAtTheUsableWidth() {
        val split = splitBillRowWidths(total = 300, amountTextWidth = 400, gap = 14, minLeading = 56)

        assertEquals(286, split.amountSlot)
        assertEquals(0, split.leadingMax)
    }

    @Test
    fun narrowRowKeepsTheIconWhenTheAmountStillFits() {
        val split = splitBillRowWidths(total = 120, amountTextWidth = 20, gap = 14, minLeading = 80)

        assertEquals(26, split.amountSlot)
        assertEquals(80, split.leadingMax)
    }

    @Test
    fun narrowRowShrinksTheIconToShowTheFullAmount() {
        val split = splitBillRowWidths(total = 120, amountTextWidth = 40, gap = 14, minLeading = 80)

        assertEquals(40, split.amountSlot)
        assertEquals(66, split.leadingMax)
    }

    @Test
    fun oddWidthGivesTheExtraPixelToTheAmount() {
        val split = splitBillRowWidths(total = 285, amountTextWidth = 10, gap = 0, minLeading = 0)

        assertEquals(143, split.amountSlot)
        assertEquals(142, split.leadingMax)
    }

    @Test
    fun emptyOrTooNarrowRowsHaveNoSlots() {
        assertEquals(BillRowSplit(0, 0), splitBillRowWidths(0, 80, 14, 56))
        assertEquals(BillRowSplit(0, 0), splitBillRowWidths(-4, 80, 14, 56))
        assertEquals(BillRowSplit(0, 0), splitBillRowWidths(10, 4, 14, 4))
    }

    @Test
    fun negativeAmountWidthIsTreatedAsEmpty() {
        val split = splitBillRowWidths(total = 200, amountTextWidth = -10, gap = 0, minLeading = 0)

        assertEquals(100, split.amountSlot)
        assertEquals(100, split.leadingMax)
    }
}
