import 'package:flutter_test/flutter_test.dart';
import 'package:lidl_gift_card/models/card_transaction.dart';
import 'package:lidl_gift_card/services/spending_stats.dart';

void main() {
  final now = DateTime(2026, 12, 11, 12);

  CardTransaction tx(
    CardTransactionType type,
    double? amount,
    DateTime at, {
    int cardId = 1,
  }) => CardTransaction(
    cardId: cardId,
    type: type,
    amount: amount,
    balanceAfter: null,
    createdAt: at.millisecondsSinceEpoch,
  );

  group('computeSpendingStats', () {
    test('groups purchases per month and zero-fills the 12-month window', () {
      final stats = computeSpendingStats([
        tx(CardTransactionType.spend, -10, DateTime(2026, 11, 20)),
        tx(CardTransactionType.spend, -5.5, DateTime(2026, 12, 1)),
        // The first month of the window (December 2026 minus eleven months).
        tx(CardTransactionType.spend, -20, DateTime(2026, 1, 2)),
        // Older than the window: not part of the statistics.
        tx(CardTransactionType.spend, -99, DateTime(2025, 12, 30)),
      ], now: now);

      expect(stats.months, hasLength(12));
      expect((stats.months.first.year, stats.months.first.month), (2026, 1));
      expect(stats.months.first.spent, 20);
      expect(stats.months.first.purchases, 1);
      // A month without purchases is present as zero.
      final june = stats.months[5];
      expect((june.year, june.month), (2026, 6));
      expect(june.spent, 0);
      expect(june.purchases, 0);
      expect(stats.months[10].spent, 10);
      expect((stats.months.last.year, stats.months.last.month), (2026, 12));
      expect(stats.months.last.spent, 5.5);

      expect(stats.totalSpent, closeTo(35.5, 1e-9));
      expect(stats.purchases, hasLength(3));
    });

    test('only balance drops reported by online answers are purchases', () {
      final stats = computeSpendingStats([
        tx(CardTransactionType.activation, 100, DateTime(2026, 10, 2)),
        tx(CardTransactionType.reload, 50, DateTime(2026, 10, 3)),
        tx(CardTransactionType.edit, -30, DateTime(2026, 11, 3)),
        tx(CardTransactionType.spend, null, DateTime(2026, 11, 4)),
        tx(CardTransactionType.spend, 12, DateTime(2026, 11, 5)),
      ], now: now);

      expect(stats.totalSpent, 0);
      expect(stats.purchases, isEmpty);
      // The activation still marks when the wallet came into use.
      expect(stats.averagePerMonth, 0);
    });

    test('the monthly average spans the months since the first activity', () {
      final stats = computeSpendingStats([
        tx(CardTransactionType.activation, 100, DateTime(2026, 10, 9)),
        tx(CardTransactionType.spend, -30, DateTime(2026, 11, 20)),
        tx(CardTransactionType.spend, -15, DateTime(2026, 12, 1)),
      ], now: now);

      // October, November, December: three months, 45 CHF in total.
      expect(stats.averagePerMonth, closeTo(15, 1e-9));
    });

    test(
      'the average is capped to the window and zero before any activity',
      () {
        // In use for years, but only twelve months are counted.
        final longHistory = computeSpendingStats([
          tx(CardTransactionType.activation, 100, DateTime(2020, 1, 1)),
          tx(CardTransactionType.spend, -12, DateTime(2026, 12, 1)),
        ], now: now);
        expect(longHistory.averagePerMonth, 1);

        expect(computeSpendingStats([], now: now).averagePerMonth, 0);
      },
    );

    test('purchasesIn lists one month newest first', () {
      final late = tx(CardTransactionType.spend, -1, DateTime(2026, 11, 25));
      final early = tx(CardTransactionType.spend, -2, DateTime(2026, 11, 5));
      final stats = computeSpendingStats([
        early,
        late,
        tx(CardTransactionType.spend, -3, DateTime(2026, 12, 1)),
      ], now: now);

      final november = stats.purchasesIn(stats.months[10]);
      expect(november, [late, early]);
      expect(stats.purchasesIn(stats.months[4]), isEmpty);
    });
  });
}
