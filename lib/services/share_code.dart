/// Wallet share codes: the text a scanner reads from the QR code this app
/// shows on one phone so another phone running this app can take the cards
/// over (see `showShareCodeSheet` and the Scan tab).
///
/// Format 1 is [kShareCodePrefix] followed by a JSON array holding one
/// array per card, in this field order:
///
/// ```
/// 0  card number      15-22 digits
/// 1  PIN              4 digits
/// 2  barcode payload  null, the 14-digit GTIN of the voucher's GS1 code,
///                     or the raw barcode text
/// 3  expiry date      YYYY-MM-DD or null
/// 4  balance          centimes, or null when the card was never synced
/// 5  initial amount   centimes, or null when unknown
/// 6  status           index in GiftCardStatus.values
/// 7  last sync        epoch seconds, or null when the card was never synced
/// 8  nickname         or null
/// ```
///
/// Empty trailing fields are left out and unknown trailing fields are
/// ignored, so a later version can append fields under the same prefix.
///
/// A code carries the card number and PIN in plain form. It is meant to be
/// on one screen and scanned right away — never stored, logged or sent.
library;

import 'dart:convert';

import '../models/gift_card.dart';

/// Starts every share code this app writes and reads.
const String kShareCodePrefix = 'LGCW1';

/// Start shared by every format version. A code that begins with it but not
/// with [kShareCodePrefix] comes from a newer app version.
const String kShareCodeFamily = 'LGCW';

/// Largest payload (UTF-8 bytes, prefix included) put into one code: what a
/// version 16 QR code (81x81 modules) holds at the error-correction level
/// barcode_widget uses by default. Codes that small stay easy to read from
/// a phone screen; test/share_code_test.dart pins the mapping.
const int kShareCodeMaxBytes = 586;

/// Most cards one code may list. A code within [kShareCodeMaxBytes] holds
/// far fewer, so this only bounds a hand-made payload.
const int kShareCodeMaxCards = 20;

/// Nicknames are cut to this many characters so a single card always fits.
const int kShareCodeMaxNicknameLength = 40;

final RegExp _cardNumberRe = RegExp(r'^\d{15,22}$');
final RegExp _pinRe = RegExp(r'^\d{4}$');
final RegExp _gtinRe = RegExp(r'^\d{14}$');
final RegExp _dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Last sync time a code may carry (2200-01-01 UTC).
const int _maxSyncSeconds = 7258118400;

/// Largest amount a code may carry (10 000 000.00 CHF in centimes).
const int _maxCentimes = 1000000000;

/// Encodes [cards] into one share code. Throws an [ArgumentError] when a
/// card cannot be shared or the cards do not fit a single code — split a
/// wallet with [paginateShareCode] first.
String encodeShareCode(Iterable<GiftCard> cards) {
  final entries = <String>[];
  for (final card in cards) {
    entries.add(jsonEncode(_encodeCard(card)));
  }
  if (entries.isEmpty) {
    throw ArgumentError('A share code needs at least one card.');
  }
  final code = '$kShareCodePrefix[${entries.join(',')}]';
  final length = utf8.encode(code).length;
  if (length > kShareCodeMaxBytes) {
    throw ArgumentError(
      'The share code is $length bytes; one code holds at most '
      '$kShareCodeMaxBytes.',
    );
  }
  return code;
}

/// Groups [cards] so that each group fits one share code, keeping the
/// order. The groups are the codes the sender shows one after another.
List<List<GiftCard>> paginateShareCode(List<GiftCard> cards) {
  final entries = [
    for (final card in cards) (card: card, text: jsonEncode(_encodeCard(card))),
  ];
  // `LGCW1[]` without any card.
  const emptyBytes = 7;
  final pages = <List<GiftCard>>[];
  var page = <GiftCard>[];
  var pageBytes = emptyBytes;
  for (final entry in entries) {
    final entryBytes = utf8.encode(entry.text).length;
    if (page.isNotEmpty && pageBytes + 1 + entryBytes > kShareCodeMaxBytes) {
      pages.add(page);
      page = <GiftCard>[];
      pageBytes = emptyBytes;
    }
    // One comma separates a card from the one before it.
    pageBytes += (page.isEmpty ? 0 : 1) + entryBytes;
    page.add(entry.card);
  }
  if (page.isNotEmpty) pages.add(page);
  return pages;
}

/// Reads a share code into cards that are not saved yet, or null when
/// [raw] is not a code this app understands: another format, damaged, or
/// holding something that cannot be a gift card.
List<GiftCard>? decodeShareCode(String raw) {
  if (!raw.startsWith(kShareCodePrefix)) return null;
  Object? entries;
  try {
    entries = jsonDecode(raw.substring(kShareCodePrefix.length));
  } on FormatException {
    return null;
  }
  if (entries is! List ||
      entries.isEmpty ||
      entries.length > kShareCodeMaxCards) {
    return null;
  }
  final cards = <GiftCard>[];
  for (final entry in entries) {
    if (entry is! List) return null;
    final card = _decodeCard(entry);
    if (card == null) return null;
    cards.add(card);
  }
  return cards;
}

/// True for a scanned value that looks like a wallet share code but is not
/// one this app can read — typically one written by a newer app version.
bool isUnsupportedShareCode(String raw) =>
    raw.startsWith(kShareCodeFamily) && decodeShareCode(raw) == null;

/// The card as a field array (see the library comment), without trailing
/// empty fields. Throws an [ArgumentError] when the card holds something
/// the receiving phone would refuse — the message never contains card data.
List<Object?> _encodeCard(GiftCard card) {
  if (!_cardNumberRe.hasMatch(card.cardNumber)) {
    throw ArgumentError('The card number has to be 15-22 digits.');
  }
  if (!_pinRe.hasMatch(card.pin)) {
    throw ArgumentError('The PIN has to be 4 digits.');
  }
  final expiry = card.expiryDate;
  if (expiry != null && !_isDate(expiry)) {
    throw ArgumentError('The expiry date has to be YYYY-MM-DD.');
  }
  final synced = card.lastRefreshed != null;
  final fields = <Object?>[
    card.cardNumber,
    card.pin,
    _encodeBarcode(card),
    card.expiryDate,
    // A card that was never synced has no balance worth carrying.
    synced ? _toCentimes(card.balance) : null,
    card.initialBalance == null ? null : _toCentimes(card.initialBalance!),
    GiftCardStatus.values.indexOf(card.status),
    synced ? card.lastRefreshed! ~/ 1000 : null,
    _clipNickname(card.nickname),
  ];
  while (fields.last == null) {
    fields.removeLast();
  }
  return fields;
}

/// The barcode payload in its shortest form. Vouchers carry the GS1 element
/// string `01<GTIN>90<card number>`, so only the GTIN travels; a payload
/// equal to the card number carries nothing extra.
String? _encodeBarcode(GiftCard card) {
  final value = card.barcodeValue;
  if (value == null || value == card.cardNumber) return null;
  if (value.length == 18 + card.cardNumber.length &&
      value.startsWith('01') &&
      value.endsWith('90${card.cardNumber}')) {
    final gtin = value.substring(2, 16);
    if (_gtinRe.hasMatch(gtin)) return gtin;
  }
  return value;
}

/// The nickname as stored, cut to [kShareCodeMaxNicknameLength] characters.
String? _clipNickname(String? nickname) {
  if (nickname == null || nickname.isEmpty) return null;
  return String.fromCharCodes(nickname.runes.take(kShareCodeMaxNicknameLength));
}

/// One card array, or null when a field is missing or malformed. Fields
/// after the nickname belong to a newer format and are ignored.
GiftCard? _decodeCard(List<Object?> entry) {
  if (entry.length < 7) return null;
  final number = entry[0];
  final pin = entry[1];
  final barcode = entry[2];
  final expiry = entry[3];
  final balance = entry[4];
  final initial = entry[5];
  final status = entry[6];
  final synced = entry.length > 7 ? entry[7] : null;
  final nickname = entry.length > 8 ? entry[8] : null;

  if (number is! String || !_cardNumberRe.hasMatch(number)) return null;
  if (pin is! String || !_pinRe.hasMatch(pin)) return null;
  String? barcodeValue;
  if (barcode != null) {
    if (barcode is! String || barcode.isEmpty) return null;
    // A lone 14-digit value is the voucher's GTIN: put the GS1 string back
    // together around the card number.
    barcodeValue = _gtinRe.hasMatch(barcode)
        ? '01${barcode}90$number'
        : barcode;
  }
  if (expiry != null && (expiry is! String || !_isDate(expiry))) return null;
  if (!_isCentimes(balance) || !_isCentimes(initial)) return null;
  if (status is! int || status < 0 || status >= GiftCardStatus.values.length) {
    return null;
  }
  if (synced != null &&
      (synced is! int || synced < 0 || synced > _maxSyncSeconds)) {
    return null;
  }
  if (nickname != null && nickname is! String) return null;

  return GiftCard(
    id: null,
    cardNumber: number,
    pin: pin,
    nickname: nickname as String?,
    balance: balance == null ? 0 : _fromCentimes(balance as int),
    initialBalance: initial == null ? null : _fromCentimes(initial as int),
    status: GiftCardStatus.values[status],
    expiryDate: expiry as String?,
    lastRefreshed: synced == null ? null : (synced as int) * 1000,
    barcodeFormat: barcodeValue == null ? null : 'code128',
    barcodeValue: barcodeValue,
  );
}

/// True for a real calendar day written as YYYY-MM-DD. Parsing alone is not
/// enough: the date parser rolls an impossible day such as 2031-02-30 over
/// into March instead of rejecting it.
bool _isDate(String value) {
  if (!_dateRe.hasMatch(value)) return false;
  final date = DateTime.tryParse(value);
  if (date == null) return false;
  return date.year == int.parse(value.substring(0, 4)) &&
      date.month == int.parse(value.substring(5, 7)) &&
      date.day == int.parse(value.substring(8, 10));
}

bool _isCentimes(Object? value) =>
    value == null || (value is int && value >= 0 && value <= _maxCentimes);

int _toCentimes(double amount) => (amount * 100).round();

double _fromCentimes(int centimes) => centimes / 100;
