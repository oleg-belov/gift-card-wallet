import 'dart:convert';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lidl_gift_card/models/gift_card.dart';
import 'package:lidl_gift_card/services/share_code.dart';

/// A synced voucher as the wallet stores it: GS1 barcode, balance 100.
GiftCard voucher(int index, {String? nickname = 'Lidl 100'}) {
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

/// The card of the example in the share_code.dart library comment.
GiftCard sample() => voucher(96028);

const sampleNumber = '211224627680296028';

/// A card array with every field, as a share code lists it.
const sampleEntry =
    '["$sampleNumber","1234","04067534210134","2031-10-31",10000,10000,0,'
    '1762732800,"Lidl 100"]';

String code(String entries) => '$kShareCodePrefix[$entries]';

/// GiftCard has no ==, so the fields a code carries are compared one by one.
void expectSameCard(GiftCard actual, GiftCard expected) {
  expect(actual.id, isNull, reason: 'an imported card is not saved yet');
  expect(actual.cardNumber, expected.cardNumber);
  expect(actual.pin, expected.pin);
  expect(actual.nickname, expected.nickname);
  expect(actual.balance, closeTo(expected.balance, 1e-9));
  expect(actual.initialBalance, expected.initialBalance);
  expect(actual.status, expected.status);
  expect(actual.expiryDate, expected.expiryDate);
  expect(actual.lastRefreshed, expected.lastRefreshed);
  expect(actual.currency, 'CHF');
  expect(actual.barcodeFormat, expected.barcodeFormat);
  expect(actual.barcodeValue, expected.barcodeValue);
}

/// Module count of the QR code the app's encoder makes for [text]. The
/// public drawing API yields one bar per run of modules, one code row after
/// the other, so the number of distinct rows is the size of the code.
int qrModules(String text) {
  final rows = Barcode.qrCode()
      .makeBytes(
        Uint8List.fromList(utf8.encode(text)),
        width: 1000,
        height: 1000,
      )
      .whereType<BarcodeBar>()
      .map((bar) => bar.top)
      .toSet();
  return rows.length;
}

int bytesOf(String text) => utf8.encode(text).length;

void main() {
  group('encodeShareCode', () {
    test('writes the documented text for a sample card', () {
      expect(encodeShareCode([sample()]), '$kShareCodePrefix[$sampleEntry]');
    });

    test('leaves out the empty trailing fields of a never-synced card', () {
      final card = GiftCard.draft(
        cardNumber: sampleNumber,
        pin: '1234',
        barcodeValue: '010406753421013490$sampleNumber',
      );
      // Fields 4, 5, 7 and 8 stay empty; the unknown status (index 3) ends
      // the array.
      expect(
        encodeShareCode([card]),
        '$kShareCodePrefix[['
        '"$sampleNumber","1234","04067534210134",null,null,null,3]]',
      );
    });

    test('throws for an empty wallet', () {
      expect(() => encodeShareCode(const []), throwsArgumentError);
    });

    test('throws for a card the receiving phone would refuse', () {
      final badPin = sample().copyWith(pin: '123');
      final badNumber = sample().copyWith(cardNumber: '2112246276802');
      final badDate = sample().copyWith(expiryDate: '31.10.2031');
      final impossibleDate = sample().copyWith(expiryDate: '2031-02-30');

      for (final card in [badPin, badNumber, badDate, impossibleDate]) {
        expect(() => encodeShareCode([card]), throwsArgumentError);
      }
    });

    test('never puts card data in an error message', () {
      final card = sample().copyWith(pin: '12');
      try {
        encodeShareCode([card]);
        fail('expected an ArgumentError');
      } on ArgumentError catch (e) {
        expect(e.message, isNot(contains(card.cardNumber)));
        expect(e.message, isNot(contains(card.pin)));
      }
    });
  });

  group('decodeShareCode', () {
    test('round-trips a voucher with its GS1 barcode', () {
      final decoded = decodeShareCode(encodeShareCode([sample()]))!;
      expect(decoded, hasLength(1));
      expectSameCard(decoded.single, sample());
    });

    test('round-trips a card that was never synced', () {
      final card = GiftCard.draft(
        cardNumber: '9840281900485721',
        pin: '0000',
        nickname: 'Birthday',
      );
      final decoded = decodeShareCode(encodeShareCode([card]))!;
      expectSameCard(decoded.single, card);
    });

    test('round-trips a barcode payload that is not a GS1 voucher code', () {
      final card = GiftCard.draft(
        cardNumber: '9840281900485721',
        pin: '0000',
        barcodeValue: '0123456789012398402819004857210',
      );
      final decoded = decodeShareCode(encodeShareCode([card]))!;
      // A card with a barcode payload is stored and shown as Code 128.
      expectSameCard(decoded.single, card.copyWith(barcodeFormat: 'code128'));
    });

    test('carries a spent, expired card without inventing a balance', () {
      final card = sample().copyWith(
        balance: 0,
        status: GiftCardStatus.abgelaufen,
        expiryDate: '2020-01-31',
      );
      final decoded = decodeShareCode(encodeShareCode([card]))!;
      expectSameCard(decoded.single, card);
      // The initial amount stays known even though the balance is 0.
      expect(decoded.single.initialBalance, 100);
    });

    test('keeps quotes, line breaks and emoji in a nickname', () {
      const nickname = 'Birth\nday "Lidl" 🎁';
      final decoded = decodeShareCode(
        encodeShareCode([sample().copyWith(nickname: nickname)]),
      )!;
      expect(decoded.single.nickname, nickname);
    });

    test('cuts a nickname to 40 characters', () {
      final decoded = decodeShareCode(
        encodeShareCode([sample().copyWith(nickname: 'a' * 45)]),
      )!;
      expect(decoded.single.nickname, 'a' * 40);

      final emoji = decodeShareCode(
        encodeShareCode([sample().copyWith(nickname: '🎁' * 45)]),
      )!;
      expect(emoji.single.nickname, '🎁' * 40);
    });

    test('ignores fields a newer version appends', () {
      // The sample card with one more field after the nickname.
      final newerEntry = sampleEntry.replaceFirst(']', ',{"faceValue":10000}]');
      final decoded = decodeShareCode(code(newerEntry))!;
      expectSameCard(decoded.single, sample());
    });

    test('reads several cards in order', () {
      final decoded = decodeShareCode(
        encodeShareCode([voucher(1), voucher(2), voucher(3)]),
      )!;
      expect(decoded.map((c) => c.cardNumber), [
        voucher(1).cardNumber,
        voucher(2).cardNumber,
        voucher(3).cardNumber,
      ]);
    });

    test('rejects values that are not share codes', () {
      for (final raw in [
        '',
        'hello',
        // A card barcode is not a share code.
        sampleNumber,
        '010406753421013490$sampleNumber',
        // A newer format version.
        'LGCW2[$sampleEntry]',
        'LGCW2[]',
        kShareCodePrefix,
        '$kShareCodePrefix[]',
        '$kShareCodePrefix[[]]',
        '$kShareCodePrefix[[],',
        '$kShareCodePrefix{"c":[]}',
        '$kShareCodePrefix"abc"',
        '$kShareCodePrefix["x"]',
        '$kShareCodePrefix[{"0":"x"}]',
        // 21 cards is one too many.
        code(List.filled(kShareCodeMaxCards + 1, sampleEntry).join(',')),
      ]) {
        expect(decodeShareCode(raw), isNull, reason: raw);
      }
    });

    test('rejects a code with one malformed card', () {
      // The sample entry with one field replaced; every variant must make
      // the whole code invalid.
      final badEntries = [
        // Missing fields.
        '["$sampleNumber","1234"]',
        '["$sampleNumber","1234",null,null,null,null]',
        // Card number: too short, too long, not digits, not a string.
        '["1234","1234",null,null,null,null,3]',
        '["${sampleNumber}23456789","1234",null,null,null,null,3]',
        '["21122462768029602a","1234",null,null,null,null,3]',
        '[211224627680296028,"1234",null,null,null,null,3]',
        // PIN: 3 digits, 5 digits, not digits, not a string.
        '["$sampleNumber","123",null,null,null,null,3]',
        '["$sampleNumber","12345",null,null,null,null,3]',
        '["$sampleNumber","12a4",null,null,null,null,3]',
        '["$sampleNumber",1234,null,null,null,null,3]',
        '["$sampleNumber",null,null,null,null,null,3]',
        // Barcode payload: empty, not a string.
        '["$sampleNumber","1234","",null,null,null,3]',
        '["$sampleNumber","1234",4067534210134,null,null,null,3]',
        // Expiry date: wrong shape, impossible date, not a string.
        '["$sampleNumber","1234",null,"31.10.2031",null,null,3]',
        '["$sampleNumber","1234",null,"2031-13-45",null,null,3]',
        '["$sampleNumber","1234",null,"2031-02-30",null,null,3]',
        '["$sampleNumber","1234",null,"20311031",null,null,3]',
        '["$sampleNumber","1234",null,20311031,null,null,3]',
        // Balance and initial amount: negative, fractional, too large,
        // not a number.
        '["$sampleNumber","1234",null,null,-1,null,3]',
        '["$sampleNumber","1234",null,null,100.0,null,3]',
        '["$sampleNumber","1234",null,null,1000000001,null,3]',
        '["$sampleNumber","1234",null,null,"10000",null,3]',
        '["$sampleNumber","1234",null,null,null,-5,3]',
        // Status: out of range, negative, not a number.
        '["$sampleNumber","1234",null,null,null,null,4]',
        '["$sampleNumber","1234",null,null,null,null,-1]',
        '["$sampleNumber","1234",null,null,null,null,"0"]',
        '["$sampleNumber","1234",null,null,null,null,null]',
        // Last sync: negative, milliseconds, beyond the limit, not a number.
        '["$sampleNumber","1234",null,null,null,null,3,-1]',
        '["$sampleNumber","1234",null,null,null,null,3,1762732800000]',
        '["$sampleNumber","1234",null,null,null,null,3,7258118401]',
        '["$sampleNumber","1234",null,null,null,null,3,"1762732800"]',
        // Nickname: not a string.
        '["$sampleNumber","1234",null,null,null,null,3,null,1234]',
      ];
      for (final entry in badEntries) {
        expect(decodeShareCode(code(entry)), isNull, reason: entry);
      }
    });

    test('accepts the edge values of every numeric field', () {
      final decoded = decodeShareCode(
        code('["$sampleNumber","1234",null,null,0,1000000000,3,0,null]'),
      )!;
      expect(decoded.single.balance, 0);
      expect(decoded.single.initialBalance, 10000000);
      expect(decoded.single.lastRefreshed, 0);
    });
  });

  group('isUnsupportedShareCode', () {
    test('is true only for a share code this app cannot read', () {
      expect(isUnsupportedShareCode('LGCW2[$sampleEntry]'), isTrue);
      expect(isUnsupportedShareCode('LGCW1[$sampleEntry'), isTrue);
      expect(isUnsupportedShareCode('hello'), isFalse);
      expect(isUnsupportedShareCode(sampleNumber), isFalse);
      expect(isUnsupportedShareCode(code(sampleEntry)), isFalse);
    });
  });

  group('paginateShareCode', () {
    test('returns no pages for an empty wallet', () {
      expect(paginateShareCode(const []), isEmpty);
    });

    test('puts one card alone on a page', () {
      expect(paginateShareCode([voucher(1)]), hasLength(1));
    });

    test('puts six synced vouchers on one page', () {
      final pages = paginateShareCode(List.generate(20, voucher));
      expect(pages.map((page) => page.length), [6, 6, 6, 2]);
    });

    test('keeps every card exactly once, in order', () {
      final wallet = List.generate(20, voucher);
      final pages = paginateShareCode(wallet);
      final flat = [for (final page in pages) ...page];
      expect(flat.map((c) => c.cardNumber), wallet.map((c) => c.cardNumber));
    });

    test('fits every page into one code', () {
      for (final page in paginateShareCode(List.generate(20, voucher))) {
        final text = encodeShareCode(page);
        expect(bytesOf(text), lessThanOrEqualTo(kShareCodeMaxBytes));
      }
    });

    test('fits cards with maximum-length nicknames', () {
      final pages = paginateShareCode(
        List.generate(8, (i) => voucher(i, nickname: '🎁' * 60)),
      );
      final flat = [for (final page in pages) ...page];
      expect(flat, hasLength(8));
      for (final page in pages) {
        expect(
          bytesOf(encodeShareCode(page)),
          lessThanOrEqualTo(kShareCodeMaxBytes),
        );
      }
    });

    test('counts bytes rather than characters', () {
      // Six "ü" are six characters but twelve bytes: six vouchers with a
      // six-character name fill a page, the same with "ü" do not fit.
      int pagesFor(String nickname) => paginateShareCode(
        List.generate(6, (i) => voucher(i, nickname: nickname)),
      ).length;
      expect(pagesFor('a' * 6), 1);
      expect(pagesFor('ü' * 6), 2);
    });
  });

  group('code size', () {
    test('586 bytes make an 81x81 code, 587 an 85x85 one', () {
      String ofLength(int length) => 'A' * length;
      expect(qrModules(ofLength(kShareCodeMaxBytes)), 81);
      expect(qrModules(ofLength(kShareCodeMaxBytes + 1)), 85);
    });

    test('a full page of six vouchers is an 81x81 code', () {
      final first = paginateShareCode(List.generate(20, voucher)).first;
      expect(first, hasLength(6));
      expect(qrModules(encodeShareCode(first)), 81);
    });

    test('one card more than a page holds is refused', () {
      expect(
        () => encodeShareCode(List.generate(7, voucher)),
        throwsArgumentError,
      );
    });
  });
}
