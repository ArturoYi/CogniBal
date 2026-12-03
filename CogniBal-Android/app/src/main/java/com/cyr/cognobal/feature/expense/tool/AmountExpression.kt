package com.cyr.cognobal.screen.feature.expense.tool

import com.cyr.cognobal.data.repository.LedgerLimits
import com.cyr.cognobal.screen.feature.bill.tool.minorToInput
import com.cyr.cognobal.screen.feature.bill.tool.parseMajorAmount

private const val MAX_TERMS = 20

/**
 * 金额可以是一个数，也可以是若干个数相加。
 * 末尾的加号表示还要再加一项。每一项仍最多 10 位整数、2 位小数。
 * 正在输入的最后一项可以保留结尾的小数点，已经用加号确认的项会去掉空的小数点。
 */
internal fun sanitizeAmountExpression(raw: String): String {
    if (raw.isEmpty()) return ""
    val normalized = raw.replace('＋', '+')
    val pieces = normalized.split('+')
    if (pieces.size == 1) return sanitizeAmountInput(pieces[0])

    val terms = ArrayList<String>(pieces.size.coerceAtMost(MAX_TERMS))
    val last = pieces.lastIndex
    val trailingOperator = normalized.endsWith('+')
    for (index in pieces.indices) {
        if (terms.size >= MAX_TERMS) break
        val sanitized = sanitizeAmountInput(pieces[index])
        val committed = index != last || trailingOperator
        val term = if (committed) sanitized.removeSuffix(".") else sanitized
        if (term.isNotEmpty()) terms += term
    }
    if (terms.isEmpty()) return ""
    val body = terms.joinToString("+")
    return if (trailingOperator && terms.size < MAX_TERMS) "$body+" else body
}

/**
 * 把表达式收成分。空表达式是 0。
 * 末尾单独的加号忽略。任一项无效，或合计超过单笔上限时返回 null。
 */
internal fun evaluateAmountExpression(raw: String): Long? {
    val sanitized = sanitizeAmountExpression(raw).removeSuffix("+")
    if (sanitized.isEmpty()) return 0L
    var sum = 0L
    for (term in sanitized.split('+')) {
        val minor = parseMajorAmount(term) ?: return null
        if (minor < 0L) return null
        sum = try {
            Math.addExact(sum, minor)
        } catch (_: ArithmeticException) {
            return null
        }
        if (sum > LedgerLimits.MAX_MINOR_AMOUNT) return null
    }
    return sum
}

/**
 * 有加法时算出合计，并写成可继续输入的金额。
 * 没有加法时只做清洗。合计超出上限时返回 null，调用方保留原表达式。
 */
internal fun collapseAmountExpression(raw: String): String? {
    val sanitized = sanitizeAmountExpression(raw)
    if (!sanitized.contains('+')) return sanitized
    return amountExpressionTotal(sanitized)
}

/** 有加法时返回合计文本。没有加法，或合计超出上限时返回 null。0 写成 "0"。 */
internal fun amountExpressionTotal(raw: String): String? {
    val sanitized = sanitizeAmountExpression(raw)
    if (!sanitized.contains('+')) return null
    val sum = evaluateAmountExpression(sanitized) ?: return null
    return if (sum == 0L) "0" else minorToInput(sum)
}

/** 展示用，加号两侧留空格。存储仍是不带空格的表达式。 */
internal fun formatAmountExpression(raw: String): String {
    if (!raw.contains('+')) return raw
    val trailing = raw.endsWith('+')
    val body = raw.removeSuffix("+").split('+').joinToString(separator = " + ")
    return if (trailing) "$body +" else body
}
