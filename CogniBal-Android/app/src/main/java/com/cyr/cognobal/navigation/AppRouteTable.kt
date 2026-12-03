package com.cyr.cognobal.navigation

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi
import androidx.compose.material3.adaptive.navigation3.ListDetailSceneStrategy
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.dropUnlessResumed
import androidx.navigation3.runtime.EntryProviderScope
import androidx.navigation3.runtime.NavKey
import com.cyr.cognobal.screen.feature.bill.BillRoute
import com.cyr.cognobal.screen.feature.bill.account.AccountDetailPlaceholder
import com.cyr.cognobal.screen.feature.bill.account.AccountEditorRoute
import com.cyr.cognobal.screen.feature.bill.detail.BillDetailRoute
import com.cyr.cognobal.screen.feature.bill.history.BillHistoryRoute
import com.cyr.cognobal.screen.feature.expense.AddExpenseRoute
import com.cyr.cognobal.screen.feature.legal.LegalDocumentRoute
import com.cyr.cognobal.screen.feature.settings.SettingsDetailPlaceholder
import com.cyr.cognobal.screen.feature.settings.SettingsListRoute
import com.cyr.cognobal.screen.feature.settings.appearance.AppearanceSettingsRoute
import com.cyr.cognobal.screen.feature.settings.assets.AssetsRoute
import com.cyr.cognobal.screen.feature.settings.backup.BackupSettingsRoute
import com.cyr.cognobal.screen.feature.settings.budget.BudgetRoute
import com.cyr.cognobal.screen.feature.settings.more.MoreSettingsRoute
import com.cyr.cognobal.screen.feature.settings.overview.OverviewRoute
import com.cyr.cognobal.screen.feature.settings.reports.ReportsRoute
import com.cyr.cognobal.screen.feature.settings.security.SecuritySettingsRoute
import com.cyr.cognobal.screen.feature.settings.statistics.StatisticsCategoryRoute
import com.cyr.cognobal.screen.feature.settings.statistics.StatisticsRoute

@OptIn(ExperimentalMaterial3AdaptiveApi::class)
internal fun EntryProviderScope<NavKey>.appRoutes(navigator: AppNavigator) {
    entry<Bill>(
        metadata = ListDetailSceneStrategy.listPane(
            detailPlaceholder = { AccountDetailPlaceholder() },
        ) + homeTabMetadata(),
    ) {
        BillRoute(
            onCreateAccount = { navigator.navigate(AccountEditor()) },
            onEditAccount = { accountId -> navigator.navigate(AccountEditor(accountId)) },
            onViewAll = { accountId -> navigator.navigate(BillHistory(accountId)) },
            onOpenBill = { billId -> navigator.navigate(BillDetail(billId)) },
            onOpenBudget = { navigator.navigate(Budget) },
            onOpenCalendar = { navigator.navigate(Overview) },
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<BillHistory> { key ->
        BillHistoryRoute(
            accountId = key.accountId,
            onBack = dropUnlessResumed(block = navigator::back),
            onOpenBill = whenResumed { billId -> navigator.navigate(BillDetail(billId)) },
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<AccountEditor>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) { key ->
        AccountEditorRoute(
            accountId = key.accountId,
            onBack = dropUnlessResumed(block = navigator::back),
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<AddExpense> { key ->
        AddExpenseRoute(
            typeCode = key.typeCode,
            billId = key.billId.takeIf { it > 0L },
            onBack = dropUnlessResumed(block = navigator::back),
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<BillDetail> { key ->
        BillDetailRoute(
            billId = key.billId,
            onBack = dropUnlessResumed(block = navigator::back),
            onEdit = { typeCode -> navigator.navigate(AddExpense(typeCode, key.billId)) },
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<Statistics>(
        metadata = homeTabMetadata(),
    ) {
        StatisticsRoute(
            showBack = navigator.statisticsStack.size > 1,
            onBack = dropUnlessResumed(block = navigator::back),
            onOpenCategory = { kind, id ->
                navigator.navigate(StatisticsCategory(kind.name, id))
            },
            onOpenReports = { navigator.navigate(Reports) },
            onOpenCalendar = { navigator.navigate(Overview) },
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<StatisticsCategory> { key ->
        StatisticsCategoryRoute(
            kindName = key.kindName,
            categoryId = key.categoryId,
            onBack = dropUnlessResumed(block = navigator::back),
            onOpenBill = whenResumed { billId -> navigator.navigate(BillDetail(billId)) },
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<Assets>(
        metadata = ListDetailSceneStrategy.listPane(
            detailPlaceholder = { AccountDetailPlaceholder() },
        ) + homeTabMetadata(),
    ) {
        AssetsRoute(
            showBack = navigator.assetsStack.size > 1,
            onBack = dropUnlessResumed(block = navigator::back),
            onOpenAccount = { accountId -> navigator.navigate(AccountEditor(accountId)) },
            onCreateAccount = { navigator.navigate(AccountEditor()) },
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<SettingsList>(
        metadata = ListDetailSceneStrategy.listPane(
            detailPlaceholder = { SettingsDetailPlaceholder() },
        ) + homeTabMetadata(),
    ) {
        SettingsListRoute(
            onNavigate = navigator::navigate,
        )
    }
    entry<AppearanceSettings>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) {
        AppearanceSettingsRoute(
            onBack = dropUnlessResumed(block = navigator::back),
        )
    }
    entry<BackupSettings>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) {
        BackupSettingsRoute(
            onBack = dropUnlessResumed(block = navigator::back),
        )
    }
    entry<SecuritySettings>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) {
        SecuritySettingsRoute(
            onBack = dropUnlessResumed(block = navigator::back),
            onOpenDocument = { kind -> navigator.navigate(LegalPage(kind)) },
        )
    }
    entry<LegalPage> { key ->
        LegalDocumentRoute(
            kind = key.kind,
            onBack = dropUnlessResumed(block = navigator::back),
            modifier = Modifier.fillMaxSize(),
        )
    }
    entry<MoreSettings>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) {
        MoreSettingsRoute(
            onBack = dropUnlessResumed(block = navigator::back),
        )
    }
    entry<Overview>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) {
        OverviewRoute(
            onBack = dropUnlessResumed(block = navigator::back),
            onOpenBill = whenResumed { billId -> navigator.navigate(BillDetail(billId)) },
        )
    }
    entry<Reports>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) {
        ReportsRoute(
            onBack = dropUnlessResumed(block = navigator::back),
        )
    }
    entry<Budget>(
        metadata = ListDetailSceneStrategy.detailPane(),
    ) {
        BudgetRoute(
            onBack = dropUnlessResumed(block = navigator::back),
        )
    }
}

/**
 * 页面还在滑的时候，上一页最多处于 STARTED。这时点到账单行就丢掉，避免侧滑松手又把同一笔账单推回来。
 */
@Composable
private fun <T> whenResumed(block: (T) -> Unit): (T) -> Unit {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val current by rememberUpdatedState(block)
    return { value ->
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) {
            current(value)
        }
    }
}
