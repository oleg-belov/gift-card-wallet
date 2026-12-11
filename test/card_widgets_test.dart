import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lidl_gift_card/db/database.dart';
import 'package:lidl_gift_card/l10n/generated/app_localizations.dart';
import 'package:lidl_gift_card/models/card_transaction.dart';
import 'package:lidl_gift_card/models/gift_card.dart';
import 'package:lidl_gift_card/screens/archive_screen.dart';
import 'package:lidl_gift_card/screens/card_detail_screen.dart';
import 'package:lidl_gift_card/screens/profile_tab.dart';
import 'package:lidl_gift_card/screens/statistics_screen.dart';
import 'package:lidl_gift_card/screens/wallet_tab.dart';
import 'package:lidl_gift_card/state/providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void _noop() {}

/// Widget tests over the real (ffi) database for the screens touched by the
/// initial-amount fix, the card actions, the statistics and Lidl Plus.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tmpDir;
  late Database db;

  // Rebuilt in setUp (it captures the database) and reused on every pump of
  // a test: a ProviderScope must not have its overrides swapped under a
  // container.
  late List<Override> overrides;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('lidl_gc_widgets');
    db = await openCardDatabase(path: '${tmpDir.path}/databases');
    overrides = [
      databaseProvider.overrideWithValue(db),
      cryptoConfiguredProvider.overrideWithValue(false),
    ];
  });

  tearDown(() async {
    await db.close();
    await tmpDir.delete(recursive: true);
  });

  final synced = DateTime(2026, 12, 1).millisecondsSinceEpoch;

  /// An active, synced card unless [balance] says otherwise.
  GiftCard card(
    String lastDigits, {
    double balance = 50,
    double? initialBalance,
  }) => GiftCard.draft(cardNumber: '2112246276802960$lastDigits', pin: '7195')
      .copyWith(
        balance: balance,
        initialBalance: initialBalance,
        lastRefreshed: synced,
        expiryDate: '2031-10-31',
        status: GiftCardStatus.aktiv,
      );

  /// Inserts [cards]; [activity] maps an index into that list to the rows
  /// logged for it. Returns the inserted ids.
  Future<List<int>> seed(
    List<GiftCard> cards, {
    Map<int, List<CardTransaction>> activity = const {},
  }) async {
    final cardDao = CardDao(db);
    final transactionDao = TransactionDao(db);
    final ids = <int>[];
    for (final card in cards) {
      final id = await cardDao.insert(card);
      ids.add(id);
      for (final row in activity[ids.length - 1] ?? const <CardTransaction>[]) {
        await transactionDao.insert(row.copyWith(cardId: id));
      }
    }
    return ids;
  }

  /// Runs [seed] in the real async zone (widget-test bodies run in a fake
  /// zone where sqflite_ffi never completes) and returns the inserted ids.
  Future<List<int>> seedCards(
    WidgetTester tester,
    List<GiftCard> cards, {
    Map<int, List<CardTransaction>> activity = const {},
  }) async {
    final ids = <int>[];
    await tester.runAsync(() async {
      ids.addAll(await seed(cards, activity: activity));
    });
    return ids;
  }

  /// Pumps [home] over the real database. The card list round-trip must run
  /// in the real async zone — sqflite_ffi never completes under
  /// pumpAndSettle (same caveat as lock_gate_test.dart).
  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    bool reload = true,
  }) async {
    // A tall surface: these screens are ListViews, which only build the
    // rows that fit on (or just below) the screen.
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    if (reload) {
      await tester.runAsync(
        () => container.read(cardListProvider.notifier).reload(),
      );
    }
    await tester.pumpAndSettle();
    return container;
  }

  group('spent cards in the archive', () {
    testWidgets('show the balance alone until the initial amount is known', (
      tester,
    ) async {
      final ids = await seedCards(tester, [
        card('01', balance: 0),
        card('02', balance: 0, initialBalance: 100),
        card('03', balance: 0),
      ]);
      // A row as an early version left it: 0.00 stored as the initial amount.
      await tester.runAsync(
        () => db.update(
          'cards',
          {'initialBalance': 0.0},
          where: 'id = ?',
          whereArgs: [ids[2]],
        ),
      );

      await pump(tester, const ArchiveScreen());

      expect(find.text('0.00 CHF'), findsNWidgets(2));
      expect(find.text('0.00 / 100.00 CHF'), findsOneWidget);
      // Never again "0.00 / 0.00" or a dash placeholder.
      expect(find.text('0.00 / 0.00 CHF'), findsNothing);
      expect(find.text('0.00 / — CHF'), findsNothing);
      // The unknown amounts can be looked up online.
      expect(find.text('Look up online'), findsOneWidget);
    });

    testWidgets('restore with an unknown amount opens the edit sheet', (
      tester,
    ) async {
      await seedCards(tester, [card('01', balance: 0)]);
      await pump(tester, const ArchiveScreen());

      await tester.ensureVisible(find.text('Restore to wallet'));
      await tester.tap(find.text('Restore to wallet'));
      await tester.pumpAndSettle();

      // Instead of restoring 0.00 (which archives the card again) or just
      // navigating to the details, the amount is entered right here.
      expect(
        find.text('Initial amount (CHF, empty = unknown)'),
        findsOneWidget,
      );
      expect(find.byType(CardDetailScreen), findsNothing);
    });
  });

  group('wallet card actions', () {
    testWidgets('"Show Barcode" opens the barcode, not the detail page', (
      tester,
    ) async {
      await seedCards(tester, [card('01')]);
      await pump(tester, const WalletTab(onScanRequested: _noop));

      await tester.ensureVisible(find.text('Show Barcode'));
      await tester.tap(find.text('Show Barcode'));
      await tester.pumpAndSettle();

      // The sheet: title, the code and the way out to Lidl Plus.
      expect(find.text('Checkout barcode'), findsOneWidget);
      expect(find.text('Open Lidl Plus'), findsOneWidget);
      expect(find.byType(CardDetailScreen), findsNothing);
    });

    testWidgets('the edit chip opens the edit sheet, not the detail page', (
      tester,
    ) async {
      await seedCards(tester, [card('01')]);
      await pump(tester, const WalletTab(onScanRequested: _noop));

      await tester.ensureVisible(find.text('Edit manually'));
      await tester.tap(find.text('Edit manually'));
      await tester.pumpAndSettle();

      expect(
        find.text('Initial amount (CHF, empty = unknown)'),
        findsOneWidget,
      );
      expect(find.byType(CardDetailScreen), findsNothing);
    });

    testWidgets('the validity chip opens the edit sheet too', (tester) async {
      await seedCards(tester, [card('01')]);
      await pump(tester, const WalletTab(onScanRequested: _noop));

      await tester.ensureVisible(find.text('Valid until 31.10.2031'));
      await tester.tap(find.text('Valid until 31.10.2031'));
      await tester.pumpAndSettle();

      expect(
        find.text('Initial amount (CHF, empty = unknown)'),
        findsOneWidget,
      );
      expect(find.byType(CardDetailScreen), findsNothing);
    });

    testWidgets('tapping the card itself still opens its details', (
      tester,
    ) async {
      final ids = await seedCards(tester, [card('01')]);
      final container = await pump(
        tester,
        const WalletTab(onScanRequested: _noop),
      );
      // The detail page reads the card's activity; finish that read first.
      await tester.runAsync(
        () => container.read(cardTransactionsProvider(ids.single).future),
      );

      await tester.ensureVisible(find.text('Card ending in •••• 6001'));
      await tester.tap(find.text('Card ending in •••• 6001'));
      await tester.pumpAndSettle();

      expect(find.byType(CardDetailScreen), findsOneWidget);
    });

    testWidgets('the remaining-value bar needs every initial amount', (
      tester,
    ) async {
      await seedCards(tester, [card('01', initialBalance: 100)]);
      await pump(tester, const WalletTab(onScanRequested: _noop));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // One card without a known amount: the ratio would be misleading.
      await tester.pumpWidget(const SizedBox.shrink());
      await seedCards(tester, [card('02', initialBalance: 100), card('03')]);
      await pump(tester, const WalletTab(onScanRequested: _noop));
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });
  });

  group('card details', () {
    testWidgets('"of" shows only a known initial amount', (tester) async {
      final ids = await seedCards(tester, [
        card('01', balance: 0, initialBalance: 100),
        card('02', balance: 0),
      ]);
      final container = await pump(tester, const SizedBox.shrink());
      await tester.runAsync(
        () => container.read(cardTransactionsProvider(ids[1]).future),
      );

      await pump(tester, CardDetailScreen(cardId: ids[1]), reload: false);
      expect(find.textContaining('of '), findsNothing);
      expect(find.text('Add initial amount'), findsOneWidget);

      // The link leads straight to the edit sheet.
      await tester.tap(find.text('Add initial amount'));
      await tester.pumpAndSettle();
      expect(
        find.text('Initial amount (CHF, empty = unknown)'),
        findsOneWidget,
      );
    });

    testWidgets('a known initial amount is shown under the balance', (
      tester,
    ) async {
      final ids = await seedCards(tester, [
        card('01', balance: 0, initialBalance: 100),
      ]);
      final container = await pump(tester, const SizedBox.shrink());
      await tester.runAsync(
        () => container.read(cardTransactionsProvider(ids.single).future),
      );

      await pump(tester, CardDetailScreen(cardId: ids.single), reload: false);
      expect(find.text('of 100.00 CHF'), findsOneWidget);
      expect(find.text('Add initial amount'), findsNothing);
    });
  });

  group('statistics', () {
    testWidgets('show the twelve-month spending and the purchases', (
      tester,
    ) async {
      final purchase = CardTransaction(
        cardId: 0,
        type: CardTransactionType.spend,
        amount: -35.5,
        // Relative to the real clock so the purchase stays in the window.
        createdAt: DateTime.now()
            .subtract(const Duration(days: 3))
            .millisecondsSinceEpoch,
      );
      await seedCards(
        tester,
        [card('01')],
        activity: {
          0: [purchase],
        },
      );

      final container = await pump(tester, const SizedBox.shrink());
      // The figures come from the activity log: finish that read first.
      await tester.runAsync(() => container.read(spendingStatsProvider.future));
      await pump(tester, const StatisticsScreen(), reload: false);

      expect(find.text('35.50 CHF'), findsWidgets);
      expect(find.text('Spending per month'), findsOneWidget);
      expect(find.text('1 purchase'), findsOneWidget);
      expect(find.text('Recent purchases'), findsOneWidget);
      expect(find.textContaining('lower balance'), findsOneWidget);
    });
  });

  group('Lidl Plus shortcut', () {
    const channel = MethodChannel('ch.olegbelov.lidl_gift_card/apps');

    List<MethodCall> mockChannel({
      required bool launches,
      required bool store,
    }) {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'launchApp' ? launches : store;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return calls;
    }

    // The tab sits in the home screen's Scaffold, which hosts the snack bar.
    Widget profile() => const Scaffold(body: ProfileTab(visible: false));

    testWidgets('starts the Lidl Plus app from the Profile tab', (
      tester,
    ) async {
      final calls = mockChannel(launches: true, store: true);
      await pump(tester, profile());

      await tester.ensureVisible(find.text('Open Lidl Plus'));
      await tester.tap(find.text('Open Lidl Plus'));
      await tester.pumpAndSettle();

      expect(calls.single.method, 'launchApp');
      expect(calls.single.arguments, {'package': 'com.lidl.eci.lidlplus'});
    });

    testWidgets('falls back to the store listing when the app is missing', (
      tester,
    ) async {
      final calls = mockChannel(launches: false, store: true);
      await pump(tester, profile());

      await tester.ensureVisible(find.text('Open Lidl Plus'));
      await tester.tap(find.text('Open Lidl Plus'));
      await tester.pumpAndSettle();

      expect(calls.map((c) => c.method), ['launchApp', 'openStore']);
      expect(calls.last.arguments, {'package': 'com.lidl.eci.lidlplus'});
    });

    testWidgets('says so when neither the app nor a store is there', (
      tester,
    ) async {
      mockChannel(launches: false, store: false);
      await pump(tester, profile());

      await tester.ensureVisible(find.text('Open Lidl Plus'));
      await tester.tap(find.text('Open Lidl Plus'));
      await tester.pumpAndSettle();

      expect(find.text('Lidl Plus is not installed.'), findsOneWidget);
    });
  });
}
