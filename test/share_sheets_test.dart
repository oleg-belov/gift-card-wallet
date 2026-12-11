import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lidl_gift_card/db/database.dart';
import 'package:lidl_gift_card/l10n/generated/app_localizations.dart';
import 'package:lidl_gift_card/models/card_transaction.dart';
import 'package:lidl_gift_card/models/gift_card.dart';
import 'package:lidl_gift_card/services/crypto_service.dart';
import 'package:lidl_gift_card/services/share_code.dart';
import 'package:lidl_gift_card/state/providers.dart';
import 'package:lidl_gift_card/widgets/barcode_view.dart';
import 'package:lidl_gift_card/widgets/share_code_sheet.dart';
import 'package:lidl_gift_card/widgets/share_import_sheet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Minimal screen the tests open the sheets from, so they run without the
/// app shell (tabs, hidden WebView, camera).
class _Host extends StatelessWidget {
  const _Host({required this.onOpen});

  final void Function(BuildContext context) onOpen;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => onOpen(context),
          child: const Text('Open'),
        ),
      ),
    );
  }
}

/// A synced voucher as the wallet stores it.
GiftCard voucher(int index, {String nickname = 'Lidl 100'}) {
  final number = '2112246276802${index.toString().padLeft(5, '0')}';
  return GiftCard(
    id: index + 1,
    cardNumber: number,
    pin: '1234',
    nickname: nickname,
    balance: 100,
    initialBalance: 100,
    status: GiftCardStatus.aktiv,
    expiryDate: '2031-10-31',
    lastRefreshed: 1762732800000,
    barcodeFormat: 'code128',
    barcodeValue: '010406753421013490$number',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tmpDir;
  late Database db;
  late CardCrypto crypto;
  late CardDao dao;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('lidl_gc_share_test');
    db = await openCardDatabase(path: '${tmpDir.path}/databases');
    crypto = CardCrypto(defaultIterations: 1000);
    await enableEncryption(db, crypto, '1357');
    dao = CardDao(db, crypto: crypto);
  });

  tearDown(() async {
    await db.close();
    await tmpDir.delete(recursive: true);
  });

  /// Pumps the host screen on an unlocked wallet. Real-async DB and crypto
  /// work has to run inside [tester.runAsync]: the test body runs in a
  /// FakeAsync zone where the database futures would never complete.
  Future<ProviderContainer> pumpUnlocked(
    WidgetTester tester,
    void Function(BuildContext context) onOpen,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          cryptoConfiguredProvider.overrideWithValue(true),
          cryptoProvider.overrideWithValue(crypto),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: _Host(onOpen: onOpen),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(_Host)),
    );
    await tester.runAsync(
      () => container.read(lockStateProvider.notifier).unlock('1357'),
    );
    await tester.pumpAndSettle();
    return container;
  }

  /// Waits until the sheet has returned, i.e. its database work is done.
  Future<void> settleSheet(
    WidgetTester tester,
    bool Function() returned,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!returned() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  String shownCode(WidgetTester tester) =>
      tester.widget<BarcodeView>(find.byType(BarcodeView)).data;

  group('ShareImportSheet', () {
    testWidgets('marks the cards already in the wallet and adds only the '
        'new ones', (tester) async {
      await tester.runAsync(
        () => dao.insert(
          GiftCard.draft(
            cardNumber: '211224627680296028',
            pin: '1234',
            nickname: 'Mine',
          ),
        ),
      );
      // What the other phone's code holds: the card that is already here,
      // a synced voucher and a card that was never synced.
      final scanned = decodeShareCode(
        encodeShareCode([
          voucher(96029, nickname: 'Theirs'),
          GiftCard.draft(
            cardNumber: '9840281900485721',
            pin: '0000',
            nickname: 'New card',
          ),
          GiftCard.draft(cardNumber: '211224627680296028', pin: '1234'),
        ]),
      )!;
      ShareImportResult? result;
      var returned = false;
      await pumpUnlocked(
        tester,
        (context) => showShareImportSheet(context, scanned).then((r) {
          result = r;
          returned = true;
        }),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Only the two cards that are new are offered.
      expect(find.text('Add 2 cards?'), findsOneWidget);
      expect(find.text('Add 2 cards'), findsOneWidget);
      // The scanned copy has no nickname, so it is listed by its digits.
      expect(find.text('Card ending in •••• 6028'), findsOneWidget);
      expect(find.text('Already in your wallet'), findsOneWidget);
      expect(find.text('Theirs'), findsOneWidget);
      expect(find.text('100.00 CHF'), findsOneWidget);
      expect(find.text('New card'), findsOneWidget);
      // Both the new card and the scanned copy of the wallet card were
      // never synced on the sending phone.
      expect(find.text('Balance not fetched yet'), findsNWidgets(2));

      await tester.runAsync(() async {
        await tester.tap(find.text('Add 2 cards'));
        await settleSheet(tester, () => returned);
      });
      await tester.pumpAndSettle();

      expect(find.byType(ShareImportSheet), findsNothing);
      expect(result, (added: 2, skipped: 1));
      await tester.runAsync(() async {
        final cards = await dao.getAll();
        expect(cards.map((c) => c.cardNumber).toSet(), {
          '211224627680296028',
          '211224627680296029',
          '9840281900485721',
        });
        // The wallet's own card was left alone, the voucher came over
        // whole, the never-synced card has no balance to show.
        final own = cards.firstWhere((c) => c.nickname == 'Mine');
        expect(own.pin, '1234');
        final theirs = cards.firstWhere((c) => c.nickname == 'Theirs');
        expect(theirs.barcodeFormat, 'code128');
        expect(theirs.barcodeValue, '010406753421013490211224627680296029');
        expect(theirs.balance, 100);
        expect(theirs.lastRefreshed, 1762732800000);
        final fresh = cards.firstWhere((c) => c.nickname == 'New card');
        expect(fresh.balance, 0);
        expect(fresh.lastRefreshed, isNull);

        // The activity log starts with the balance the sender knew.
        final log = await TransactionDao(
          db,
          crypto: crypto,
        ).listForCard(theirs.id!);
        expect(log.single.type, CardTransactionType.activation);
        expect(log.single.amount, 100);
        expect(log.single.createdAt, 1762732800000);
        expect(
          await TransactionDao(db, crypto: crypto).listForCard(fresh.id!),
          isEmpty,
        );
      });
    });

    testWidgets('offers nothing to add when the wallet has every card', (
      tester,
    ) async {
      await tester.runAsync(
        () => dao.insert(
          GiftCard.draft(cardNumber: '211224627680296028', pin: '1234'),
        ),
      );
      final scanned = decodeShareCode(
        encodeShareCode([
          GiftCard.draft(cardNumber: '211224627680296028', pin: '1234'),
        ]),
      )!;
      ShareImportResult? result;
      await pumpUnlocked(
        tester,
        (context) =>
            showShareImportSheet(context, scanned).then((r) => result = r),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        find.text('These cards are already in your wallet.'),
        findsOneWidget,
      );
      expect(find.text('Add card'), findsNothing);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareImportSheet), findsNothing);
      expect(result, isNull);
    });

    testWidgets('closes itself when the app locks, without touching the '
        'screen underneath', (tester) async {
      final scanned = decodeShareCode(
        encodeShareCode([voucher(1, nickname: 'Theirs')]),
      )!;
      final container = await pumpUnlocked(
        tester,
        (context) => showShareImportSheet(context, scanned),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareImportSheet), findsOneWidget);

      container.read(lockStateProvider.notifier).lock();
      // The first frame after the lock must not show the cards any more.
      await tester.pump();
      expect(find.text('Theirs'), findsNothing);
      await tester.pumpAndSettle();

      expect(find.byType(ShareImportSheet), findsNothing);
      // A second pop would have closed the host screen as well.
      expect(find.text('Open'), findsOneWidget);
      expect(container.read(cardListProvider).value ?? [], isEmpty);
    });
  });

  group('ShareCodeSheet', () {
    testWidgets('shows one code for the card and says where to scan it', (
      tester,
    ) async {
      final card = voucher(96028, nickname: 'Birthday');
      await pumpUnlocked(
        tester,
        (context) => showShareCodeSheet(context, [card]),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Share this card'), findsOneWidget);
      expect(find.text('Birthday'), findsOneWidget);
      expect(
        find.textContaining('scan this code in the Scan tab'),
        findsOneWidget,
      );
      expect(
        find.textContaining('contains the card numbers and PINs'),
        findsOneWidget,
      );
      expect(shownCode(tester), encodeShareCode([card]));
      // One code needs no paging.
      expect(find.textContaining('Code 1 of 1'), findsNothing);
      expect(find.byType(BarcodeView), findsOneWidget);
    });

    testWidgets('shows a wallet that does not fit one code page by page', (
      tester,
    ) async {
      final wallet = List.generate(8, voucher);
      final pages = paginateShareCode(wallet);
      expect(pages, hasLength(2));
      await pumpUnlocked(
        tester,
        (context) => showShareCodeSheet(context, wallet),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Share 8 cards'), findsOneWidget);
      expect(find.text('Code 1 of 2'), findsOneWidget);
      expect(shownCode(tester), encodeShareCode(pages.first));

      await tester.tap(find.text('Next code'));
      await tester.pumpAndSettle();
      expect(find.text('Code 2 of 2'), findsOneWidget);
      expect(shownCode(tester), encodeShareCode(pages.last));

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareCodeSheet), findsNothing);
    });

    testWidgets('closes itself when the app locks, without touching the '
        'screen underneath', (tester) async {
      final card = voucher(96028, nickname: 'Secret');
      final container = await pumpUnlocked(
        tester,
        (context) => showShareCodeSheet(context, [card]),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareCodeSheet), findsOneWidget);

      container.read(lockStateProvider.notifier).lock();
      // The first frame after the lock must not show the code any more.
      await tester.pump();
      expect(find.byType(BarcodeView), findsNothing);
      expect(find.text('Secret'), findsNothing);
      await tester.pumpAndSettle();

      expect(find.byType(ShareCodeSheet), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('explains an empty wallet or a card that cannot be shared '
        'instead of showing a sheet', (tester) async {
      await pumpUnlocked(
        tester,
        (context) => showShareCodeSheet(context, const []),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareCodeSheet), findsNothing);
      expect(find.text('There are no cards to share yet.'), findsOneWidget);
      // Let the snackbar's dismiss timer run out.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      final broken = GiftCard(
        id: null,
        cardNumber: '211224627680296028',
        pin: '12',
      );
      await pumpUnlocked(
        tester,
        (context) => showShareCodeSheet(context, [broken]),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareCodeSheet), findsNothing);
      expect(
        find.text('A card has incomplete data and cannot be shared.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  });
}
