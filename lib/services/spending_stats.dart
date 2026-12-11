import 'dart:math' as math;

import '../models/card_transaction.dart';

/// The purchases recorded in one calendar month.
class MonthlySpending {
  const MonthlySpending({
    required this.year,
    required this.month,
    required this.spent,
    required this.purchases,
  });

  final int year;

  /// 1–12.
  final int month;

  /// Sum of the purchase amounts (positive).
  final double spent;

  /// Number of purchase rows.
  final int purchases;

  DateTime get firstDay => DateTime(year, month);
}

/// Spending over a rolling window of months, built from the activity log.
class SpendingStats {
  const SpendingStats({
    required this.months,
    required this.totalSpent,
    required this.averagePerMonth,
    required this.purchases,
  });

  /// Oldest first, ending with the month of "now"; months without purchases
  /// are included with zeros.
  final List<MonthlySpending> months;

  /// Sum over [months].
  final double totalSpent;

  /// [totalSpent] divided by the months since the first recorded activity
  /// (an activation counts — the wallet was in use then), capped to the
  /// window. Zero before any activity.
  final double averagePerMonth;

  /// Newest first, limited to [months].
  final List<CardTransaction> purchases;

  /// The purchases of one month of the window, newest first.
  List<CardTransaction> purchasesIn(MonthlySpending month) => purchases
      .where(
        (t) =>
            DateTime.fromMillisecondsSinceEpoch(t.createdAt).year ==
                month.year &&
            DateTime.fromMillisecondsSinceEpoch(t.createdAt).month ==
                month.month,
      )
      .toList();
}

/// Aggregates the activity log [transactions] into [months] calendar months
/// ending with the month of [now].
///
/// A purchase is a `spend` row: a balance drop an online answer reported.
/// Its date is the date of that answer, not of the shopping trip. Manual
/// corrections, activations and reloads are not purchases and are skipped.
SpendingStats computeSpendingStats(
  Iterable<CardTransaction> transactions, {
  required DateTime now,
  int months = 12,
}) {
  // The window, oldest month first: December 2026 with 12 months runs
  // from January to December 2026.
  final windowStart = DateTime(now.year, now.month - (months - 1), 1);

  final spentByMonth = <(int, int), double>{};
  final countByMonth = <(int, int), int>{};
  final purchases = <CardTransaction>[];
  DateTime? firstActivity;

  for (final tx in transactions) {
    final date = DateTime.fromMillisecondsSinceEpoch(tx.createdAt);
    if (firstActivity == null || date.isBefore(firstActivity)) {
      firstActivity = date;
    }
    final amount = tx.amount;
    if (tx.type != CardTransactionType.spend || amount == null || amount >= 0) {
      continue;
    }
    if (date.isBefore(windowStart)) continue;
    final key = (date.year, date.month);
    spentByMonth[key] = (spentByMonth[key] ?? 0) - amount;
    countByMonth[key] = (countByMonth[key] ?? 0) + 1;
    purchases.add(tx);
  }
  purchases.sort((a, b) => b.createdAt.compareTo(a.createdAt));

  var total = 0.0;
  final monthly = <MonthlySpending>[];
  for (var i = 0; i < months; i++) {
    final month = DateTime(windowStart.year, windowStart.month + i);
    final key = (month.year, month.month);
    final spent = spentByMonth[key] ?? 0;
    total += spent;
    monthly.add(
      MonthlySpending(
        year: month.year,
        month: month.month,
        spent: spent,
        purchases: countByMonth[key] ?? 0,
      ),
    );
  }

  final activeMonths = firstActivity == null
      ? 0
      : (now.year - firstActivity.year) * 12 +
            (now.month - firstActivity.month) +
            1;
  return SpendingStats(
    months: monthly,
    totalSpent: total,
    averagePerMonth: activeMonths <= 0
        ? 0
        : total / math.min(activeMonths, months),
    purchases: purchases,
  );
}
