package com.cyr.cognobal.data.repository

import com.cyr.cognobal.data.database.entity.Category
import com.cyr.cognobal.data.database.model.CategoryType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DefaultCategoriesTest {
    @Test
    fun familySitsBeforeOtherOnBothSides() {
        assertEquals("长辈", nameAfter(DefaultCategories.expense, "孩子"))
        assertEquals("长辈", nameAfter(DefaultCategories.income, "孩子"))
        assertTrue(nameIndex(DefaultCategories.expense, "长辈") < nameIndex(DefaultCategories.expense, "其他"))
        assertTrue(nameIndex(DefaultCategories.income, "长辈") < nameIndex(DefaultCategories.income, "其他"))
        assertEquals("其他", DefaultCategories.expense.last().name)
        assertEquals("其他", DefaultCategories.income.last().name)
        val expenseChild = DefaultCategories.expense.first { it.name == "孩子" }
        val incomeChild = DefaultCategories.income.first { it.name == "孩子" }
        assertEquals(expenseChild.icon, incomeChild.icon)
        assertEquals(expenseChild.color, incomeChild.color)
        assertEquals("child_care", expenseChild.icon)
        assertEquals("elderly", DefaultCategories.expense.first { it.name == "长辈" }.icon)
    }

    @Test
    fun dealingsSitBeforeOtherAndPairAcrossTypes() {
        assertEquals(
            listOf("送礼", "还贷", "日用", "服饰", "旅行", "运动", "数码", "美容"),
            namesBetween(DefaultCategories.expense, "长辈", "其他"),
        )
        assertEquals(
            listOf("借款", "还款", "礼金", "退款", "租金", "投资"),
            namesBetween(DefaultCategories.income, "长辈", "其他"),
        )
        val expenseGift = DefaultCategories.expense.first { it.name == "送礼" }
        val incomeGift = DefaultCategories.income.first { it.name == "礼金" }
        assertEquals("card_giftcard", expenseGift.icon)
        assertEquals(expenseGift.icon, incomeGift.icon)
        assertEquals(expenseGift.color, incomeGift.color)
        val repayOut = DefaultCategories.expense.first { it.name == "还贷" }
        val repayIn = DefaultCategories.income.first { it.name == "还款" }
        assertEquals("receipt_long", repayOut.icon)
        assertEquals(repayOut.color, repayIn.color)
        assertEquals(
            DefaultCategories.expense.first { it.name == "借款" }.icon,
            DefaultCategories.income.first { it.name == "借款" }.icon,
        )
        assertEquals(
            DefaultCategories.expense.size,
            DefaultCategories.expense.map { it.name }.distinct().size,
        )
        assertEquals(
            DefaultCategories.income.size,
            DefaultCategories.income.map { it.name }.distinct().size,
        )
    }

    @Test
    fun emptyLedgerIsSeededByTheCaller() {
        assertTrue(DefaultCategories.missingFrom(emptyList()).isEmpty())
    }

    @Test
    fun ledgerThatAlreadySawThePreviousWaveOnlyGainsFamily() {
        val existing = (DefaultCategories.expense + DefaultCategories.income)
            .filter { it.name != "孩子" && it.name != "长辈" }
        assertEquals(
            listOf(
                CategoryType.Expense to "孩子",
                CategoryType.Expense to "长辈",
                CategoryType.Income to "孩子",
                CategoryType.Income to "长辈",
            ),
            DefaultCategories.missingFrom(existing).map { it.type to it.name },
        )
    }

    @Test
    fun ledgerThatAlreadyHasFamilyOnlyGainsDealings() {
        val existing = (DefaultCategories.expense + DefaultCategories.income)
            .filterNot(DefaultCategories::isDealing)
        assertEquals(
            DefaultCategories.dealings.map { it.type to it.name },
            DefaultCategories.missingFrom(existing).map { it.type to it.name },
        )
    }

    @Test
    fun deletingOneDealingDoesNotBringTheOthersBack() {
        val existing = (DefaultCategories.expense + DefaultCategories.income)
            .filterNot { it.type == CategoryType.Expense && it.name == "美容" }
        assertTrue(DefaultCategories.missingFrom(existing).isEmpty())
    }

    @Test
    fun deletingOneFamilyCategoryDoesNotBringTheOthersBack() {
        val existing = (DefaultCategories.expense + DefaultCategories.income)
            .filterNot { it.type == CategoryType.Expense && it.name == "长辈" }
        assertTrue(DefaultCategories.missingFrom(existing).isEmpty())
    }

    @Test
    fun ancientLedgerFillsEveryMissingDefaultOnce() {
        val existing = listOf(
            named(CategoryType.Expense, "餐饮"),
            named(CategoryType.Income, "工资"),
            named(CategoryType.Income, "理财"),
        )
        val missing = DefaultCategories.missingFrom(existing)
        assertTrue(missing.any { it.type == CategoryType.Expense && it.name == "社交" })
        assertTrue(missing.any { it.type == CategoryType.Expense && it.name == "孩子" })
        assertTrue(missing.any { it.type == CategoryType.Expense && it.name == "送礼" })
        assertTrue(missing.any { it.type == CategoryType.Income && it.name == "副业" })
        assertTrue(missing.any { it.type == CategoryType.Income && it.name == "借款" })
        assertTrue(missing.none { it.name == "餐饮" || it.name == "工资" })
        assertEquals(missing.size, missing.distinctBy { it.type to it.name }.size)
    }

    private fun nameIndex(categories: List<Category>, name: String): Int {
        return categories.indexOfFirst { it.name == name }
    }

    private fun nameAfter(categories: List<Category>, name: String): String {
        return categories[nameIndex(categories, name) + 1].name
    }

    private fun namesBetween(categories: List<Category>, after: String, before: String): List<String> {
        val names = categories.map { it.name }
        return names.subList(names.indexOf(after) + 1, names.indexOf(before))
    }

    private fun named(type: CategoryType, name: String): Category {
        return Category(
            name = name,
            icon = "more_horiz",
            color = "#FF868E96",
            type = type,
            sort = 0,
            isEnable = true,
        )
    }
}
