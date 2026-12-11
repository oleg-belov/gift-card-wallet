import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lidl_gift_card/db/database.dart';
import 'package:lidl_gift_card/models/card_transaction.dart';
import 'package:lidl_gift_card/models/gift_card.dart';
import 'package:lidl_gift_card/services/parser.dart';
import 'package:lidl_gift_card/state/providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The rule behind the "remaining / initial" amounts: the balance of a
/// card's first query is its fixed initial amount, later answers only move
/// the remaining balance.
void main() {
  GiftCard neverQueried() =>
      GiftCard(id: 1, cardNumber: '211224627680296028', pin: '7195');

  BalanceResult answer(double balance, {double? faceValue}) => BalanceResult(
    raw: 'test',
    balance: balance,
    status: GiftCardStatus.aktiv,
    faceValue: faceValue,
  );

  group('BalanceResult.applyTo', () {
    test('the first query fixes the initial amount to its balance', () {
      final card = answer(100).applyTo(neverQueried(), now: 1000);
      expect(card.balance, 100);
      expect(card.initialBalance, 100);
      expect(card.lastRefreshed, 1000);
    });

    test('later answers only move the remaining balance', () {
      var card = answer(100).applyTo(neverQueried(), now: 1000);
      card = answer(42.5).applyTo(card, now: 2000);
      expect(card.balance, 42.5);
      expect(card.initialBalance, 100);
      card = answer(0).applyTo(card, now: 3000);
      expect(card.balance, 0);
      expect(card.initialBalance, 100);
    });

    test('a first query of 0.00 leaves the amount unknown', () {
      // A card that was already spent when it was first checked.
      final card = answer(0).applyTo(neverQueried(), now: 1000);
      expect(card.balance, 0);
      expect(card.initialBalance, isNull);
    });

    test("Lidl's declared card value fills only an unknown amount", () {
      final spentAtFirstQuery = answer(
        0,
        faceValue: 100,
      ).applyTo(neverQueried(), now: 1000);
      expect(spentAtFirstQuery.initialBalance, 100);

      // An amount the card's own first query fixed is never overwritten,
      // not even by Lidl's value for the lot.
      var known = answer(60).applyTo(neverQueried(), now: 1000);
      known = answer(0, faceValue: 100).applyTo(known, now: 2000);
      expect(known.initialBalance, 60);
    });
  });

  group('manual check result (CardListNotifier.saveOnlineResult)', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    late Directory tmpDir;
    late Database db;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('lidl_gc_manual');
      db = await openCardDatabase(path: '${tmpDir.path}/databases');
    });

    tearDown(() async {
      await db.close();
      await tmpDir.delete(recursive: true);
    });

    test(
      'follows the same rule as the automatic refresh and logs real rows',
      () async {
        final cardDao = CardDao(db);
        final transactionDao = TransactionDao(db);
        final notifier = CardListNotifier(cardDao, transactionDao);
        addTearDown(notifier.dispose);

        final id = await cardDao.insert(
          GiftCard.draft(cardNumber: '211224627680296028', pin: '7195'),
        );
        await notifier.reload();

        // The visible balance page is this card's first query.
        await notifier.saveOnlineResult(
          (await cardDao.getById(id))!,
          answer(100),
        );
        final first = (await cardDao.getById(id))!;
        expect(first.balance, 100);
        expect(first.initialBalance, 100);

        await notifier.saveOnlineResult(first, answer(64.5));
        final later = (await cardDao.getById(id))!;
        expect(later.balance, 64.5);
        expect(later.initialBalance, 100);

        // Newest first: a purchase row for the drop, an activation for the
        // first query — never the "manual correction" an edit would log.
        final rows = await transactionDao.listForCard(id);
        expect(rows.map((r) => r.type), [
          CardTransactionType.spend,
          CardTransactionType.activation,
        ]);
        expect(rows.first.amount, -35.5);
      },
    );
  });
}
