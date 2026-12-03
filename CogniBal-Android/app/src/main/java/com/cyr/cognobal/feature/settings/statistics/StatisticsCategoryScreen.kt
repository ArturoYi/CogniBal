package com.cyr.cognobal.screen.feature.settings.statistics

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.cyr.cognobal.R
import com.cyr.cognobal.screen.feature.bill.PressFade
import com.cyr.cognobal.screen.feature.bill.billTimeText
import com.cyr.cognobal.screen.feature.expense.model.categoryIcon
import com.cyr.cognobal.screen.feature.settings.SettingsSubpage
import com.cyr.cognobal.screen.feature.settings.component.InsightCard
import com.cyr.cognobal.screen.feature.settings.component.moneyText
import com.cyr.cognobal.screen.feature.settings.statistics.state.CategoryShareUi
import com.cyr.cognobal.screen.feature.settings.statistics.state.StatisticsBillUi
import com.cyr.cognobal.screen.feature.settings.statistics.state.StatisticsKind
import com.cyr.cognobal.ui.background.PageBackgroundHost
import com.cyr.cognobal.ui.preview.FormFactorPreviews
import com.cyr.cognobal.ui.theme.AppThemeStyle
import com.cyr.cognobal.ui.theme.CogniBalTheme
import com.cyr.cognobal.ui.theme.appColors
import java.time.LocalDateTime
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first

/**
 * 分类账单列表。原先是盖在统计页上的弹层，点进账单详情后弹层还留在上一页里，
 * 侧滑返回时弹层自己的返回手势会把导航手势取消掉。改成独立页面后，详情的上一页不再带弹层。
 */
@Composable
internal fun StatisticsCategoryRoute(
    kindName: String,
    categoryId: Long,
    onBack: () -> Unit,
    onOpenBill: (Long) -> Unit,
    modifier: Modifier = Modifier,
    viewModel: StatisticsViewModel = viewModel(factory = StatisticsViewModel.Factory),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val kind = kindName.toStatisticsKindOrNull()
    val share = if (kind == null) {
        null
    } else {
        uiState.sections
            .firstOrNull { section -> section.kind == kind }
            ?.categories
            ?.firstOrNull { item -> item.id == categoryId }
    }
    val bills = if (share == null || kind == null) {
        emptyList()
    } else {
        uiState.bills.filter { bill -> bill.categoryId == share.id && bill.kind == kind }
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(uiState.loading, share) {
        if (uiState.loading || share != null) return@LaunchedEffect
        snapshotFlow { lifecycle.currentState }
            .filter { state -> state.isAtLeast(Lifecycle.State.RESUMED) }
            .first()
        onBack()
    }
    val fallbackTitle = stringResource(
        if (kind == StatisticsKind.Income) {
            R.string.statistics_section_income
        } else {
            R.string.statistics_section_expense
        },
    )
    StatisticsCategoryScreen(
        title = share?.resolvedName() ?: fallbackTitle,
        share = share,
        bills = bills,
        currencySymbol = uiState.currencySymbol,
        onBack = onBack,
        onOpenBill = onOpenBill,
        modifier = modifier,
    )
}

@Composable
private fun StatisticsCategoryScreen(
    title: String,
    share: CategoryShareUi?,
    bills: List<StatisticsBillUi>,
    currencySymbol: String,
    onBack: () -> Unit,
    onOpenBill: (Long) -> Unit,
    modifier: Modifier = Modifier,
) {
    SettingsSubpage(
        title = title,
        onBack = onBack,
        modifier = modifier,
    ) {
        if (share != null) {
            InsightCard(
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
                itemSpacing = 0.dp,
            ) {
                CategorySummary(
                    share = share,
                    count = bills.size,
                    currencySymbol = currencySymbol,
                )
                if (bills.isEmpty()) {
                    Text(
                        text = stringResource(R.string.insight_empty),
                        color = MaterialTheme.appColors.textTertiary,
                        fontSize = 14.sp,
                        modifier = Modifier.padding(vertical = 12.dp),
                    )
                } else {
                    bills.forEach { item ->
                        key(item.id) {
                            BillLine(
                                bill = item,
                                currencySymbol = currencySymbol,
                                onClick = { onOpenBill(item.id) },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CategorySummary(
    share: CategoryShareUi,
    count: Int,
    currencySymbol: String,
) {
    val colors = MaterialTheme.appColors
    val meta = listOf(
        moneyText(currencySymbol, share.amount),
        percentText(share.ratio),
        pluralStringResource(R.plurals.entry_count, count, count),
    ).joinToString(separator = " · ")
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StatisticsCategoryMark(
            iconKey = share.iconKey,
            colorKey = share.colorKey,
        )
        Text(
            text = meta,
            color = colors.textSecondary,
            fontSize = 13.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(start = 12.dp),
        )
    }
}

@Composable
private fun BillLine(
    bill: StatisticsBillUi,
    currencySymbol: String,
    onClick: () -> Unit,
) {
    val colors = MaterialTheme.appColors
    val amountColor = if (bill.kind == StatisticsKind.Income) colors.income else colors.textPrimary
    PressFade(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = billTimeText(bill.time),
                    color = colors.textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = billSubtitle(bill),
                    color = colors.textTertiary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
            Text(
                text = moneyText(currencySymbol, bill.amount),
                color = amountColor,
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                style = TextStyle(fontFeatureSettings = "tnum"),
                modifier = Modifier.padding(start = 12.dp),
            )
            Icon(
                imageVector = Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                contentDescription = null,
                tint = colors.textTertiary,
                modifier = Modifier
                    .padding(start = 2.dp)
                    .size(18.dp),
            )
        }
    }
}

@Composable
private fun billSubtitle(bill: StatisticsBillUi): String {
    val account = bill.accountName ?: stringResource(R.string.bill_entry_error_missing_account)
    val remark = bill.remark
    return if (remark.isNullOrBlank()) account else "$account · $remark"
}

@Composable
internal fun StatisticsCategoryMark(
    iconKey: String,
    colorKey: String = "",
    modifier: Modifier = Modifier,
    tile: Dp = 36.dp,
    icon: Dp = 18.dp,
) {
    val tone = com.cyr.cognobal.ui.theme.softBadgeTone(colorKey)
    Box(
        modifier = modifier
            .size(tile)
            .background(
                tone.container,
                RoundedCornerShape(13.dp),
            ),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = categoryIcon(iconKey),
            contentDescription = null,
            tint = tone.content,
            modifier = Modifier.size(icon),
        )
    }
}

@FormFactorPreviews
@Composable
private fun StatisticsCategoryPreview() {
    CogniBalTheme(themeStyle = AppThemeStyle.WarmCream, darkTheme = false) {
        PageBackgroundHost {
            StatisticsCategoryScreen(
                title = "餐饮",
                share = CategoryShareUi(1, "餐饮", false, "restaurant", "#FFF03E3E", 12_800L, 0.3f),
                bills = listOf(
                    StatisticsBillUi(
                        id = 1,
                        categoryId = 1,
                        kind = StatisticsKind.Expense,
                        amount = 3_200L,
                        time = LocalDateTime.of(2026, 10, 21, 12, 30),
                        remark = "Lunch",
                        accountName = "Cash",
                    ),
                    StatisticsBillUi(
                        id = 2,
                        categoryId = 1,
                        kind = StatisticsKind.Expense,
                        amount = 9_600L,
                        time = LocalDateTime.of(2026, 10, 3, 19, 5),
                        remark = null,
                        accountName = "Card",
                    ),
                ),
                currencySymbol = "¥",
                onBack = {},
                onOpenBill = {},
            )
        }
    }
}
