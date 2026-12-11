import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/generated/app_localizations.dart';
import '../models/card_transaction.dart';
import '../models/gift_card.dart';
import '../services/spending_stats.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/stat_tile.dart';

/// Spending over the last twelve months: totals, a monthly bar chart, the
/// purchases of the selected month and the most recent ones.
class StatisticsScreen extends ConsumerWidget {
  const StatisticsScreen({super.key});

  /// Card label used across the wallet: the nickname, else the last digits.
  static String cardLabel(GiftCard card) {
    final number = card.cardNumber;
    return card.nickname ??
        (number.length <= 4
            ? number
            : '•••• ${number.substring(number.length - 4)}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final statsAsync = ref.watch(spendingStatsProvider);
    final cards = ref.watch(cardListProvider).value ?? const <GiftCard>[];
    final currency = cards.isEmpty ? 'CHF' : cards.first.currency;
    final labels = {for (final card in cards) card.id!: cardLabel(card)};

    String money(double amount) => '${amount.toStringAsFixed(2)} $currency';

    return Scaffold(
      appBar: AppBar(title: Text(l10n.spendingTitle)),
      body: statsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(l10n.errNoResult, style: theme.textTheme.bodyMedium),
        ),
        data: (stats) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: l10n.statTotalSpent,
                    value: money(stats.totalSpent),
                    highlight: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    label: l10n.statMonthlyAverage,
                    value: money(stats.averagePerMonth),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _MonthlyChart(
              stats: stats,
              labels: labels,
              currency: currency,
              money: money,
            ),
            const SizedBox(height: 12),
            _PurchasesCard(
              title: l10n.recentPurchases,
              purchases: stats.purchases.take(10).toList(),
              labels: labels,
              currency: currency,
              emptyText: l10n.statsEmptyBody,
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                l10n.statsFootnote,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Twelve bars, oldest to newest; tapping a bar selects its month and
/// lists its purchases underneath.
class _MonthlyChart extends StatefulWidget {
  const _MonthlyChart({
    required this.stats,
    required this.labels,
    required this.currency,
    required this.money,
  });

  final SpendingStats stats;
  final Map<int, String> labels;
  final String currency;
  final String Function(double) money;

  @override
  State<_MonthlyChart> createState() => _MonthlyChartState();
}

class _MonthlyChartState extends State<_MonthlyChart> {
  late int _selected = _latestWithPurchases();

  int _latestWithPurchases() {
    final months = widget.stats.months;
    for (var i = months.length - 1; i >= 0; i--) {
      if (months[i].purchases > 0) return i;
    }
    return months.length - 1;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final months = widget.stats.months;
    final locale = Localizations.localeOf(context).toString();
    final maxSpent = months
        .map((m) => m.spent)
        .fold<double>(0, (max, spent) => spent > max ? spent : max);
    final month = months[_selected];
    final purchases = widget.stats.purchasesIn(month);
    final monthTitle = DateFormat.MMMM(locale).format(month.firstDay);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.bar_chart_rounded,
                size: 18,
                color: AppColors.blue,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.spendingPerMonth,
                  style: theme.textTheme.headlineSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(monthTitle, style: theme.textTheme.titleLarge),
              ),
              Text(
                widget.money(month.spent),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: AppColors.blue,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l10n.chartMaxLabel(widget.money(maxSpent)),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 150,
            child: Row(
              children: [
                for (var i = 0; i < months.length; i++)
                  Expanded(
                    child: _Bar(
                      fraction: maxSpent > 0 ? months[i].spent / maxSpent : 0,
                      label: DateFormat.MMM(locale).format(months[i].firstDay),
                      selected: i == _selected,
                      onTap: () => setState(() => _selected = i),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.purchasesCount(month.purchases),
            style: theme.textTheme.labelMedium,
          ),
          const SizedBox(height: 4),
          if (purchases.isEmpty)
            Text(
              l10n.noPurchasesMonth(monthTitle),
              style: theme.textTheme.bodySmall,
            )
          else
            for (final purchase in purchases)
              _PurchaseRow(
                transaction: purchase,
                cardLabel: widget.labels[purchase.cardId] ?? '••••',
                currency: widget.currency,
              ),
        ],
      ),
    );
  }
}

/// One month of the chart: a bar proportional to the month's spending over
/// its short month name.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.fraction,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final double fraction;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                // A month without purchases keeps a visible stub.
                heightFactor: fraction.clamp(0.02, 1.0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: selected ? AppColors.blue : AppColors.chipBlueDeep,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10,
              color: selected ? AppColors.slate : AppColors.slateMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// A titled list of purchases; [emptyText] when there are none.
class _PurchasesCard extends StatelessWidget {
  const _PurchasesCard({
    required this.title,
    required this.purchases,
    required this.labels,
    required this.currency,
    required this.emptyText,
  });

  final String title;
  final List<CardTransaction> purchases;
  final Map<int, String> labels;
  final String currency;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 6),
          if (purchases.isEmpty)
            Text(emptyText, style: theme.textTheme.bodySmall)
          else
            for (final purchase in purchases)
              _PurchaseRow(
                transaction: purchase,
                cardLabel: labels[purchase.cardId] ?? '••••',
                currency: currency,
              ),
        ],
      ),
    );
  }
}

/// One purchase: when the balance check saw it, the card, and the amount.
class _PurchaseRow extends StatelessWidget {
  const _PurchaseRow({
    required this.transaction,
    required this.cardLabel,
    required this.currency,
  });

  final CardTransaction transaction;
  final String cardLabel;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = DateFormat(
      'dd.MM.yyyy • HH:mm',
    ).format(DateTime.fromMillisecondsSinceEpoch(transaction.createdAt));
    final amount = transaction.amount ?? 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.red.withValues(alpha: 0.12),
            ),
            child: const Icon(
              Icons.shopping_cart_outlined,
              size: 17,
              color: AppColors.red,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cardLabel,
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(date, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          Text(
            '${amount.toStringAsFixed(2)} $currency',
            style: theme.textTheme.labelLarge?.copyWith(color: AppColors.red),
          ),
        ],
      ),
    );
  }
}
