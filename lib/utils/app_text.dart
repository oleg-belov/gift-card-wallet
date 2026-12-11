import '../l10n/generated/app_localizations.dart';
import '../models/gift_card.dart';
import '../services/balance_service.dart';

/// Groups a card number or barcode payload in blocks of four digits, as
/// printed on the voucher: "2112 2462 7680 2960 28".
String groupDigits(String number) {
  final buffer = StringBuffer();
  for (var i = 0; i < number.length; i++) {
    buffer.write(number[i]);
    if ((i + 1) % 4 == 0 && i + 1 != number.length) buffer.write(' ');
  }
  return buffer.toString();
}

/// Maps a machine-readable refresh error key to a localized message.
String localizedRefreshError(
  AppLocalizations l10n,
  String? key,
  String? detail,
) {
  final base = switch (key) {
    RefreshErrors.cancelled => l10n.errCancelled,
    RefreshErrors.webviewStart => l10n.errWebviewStart,
    RefreshErrors.loadFailed => l10n.errLoadFailed,
    RefreshErrors.formNotReady => l10n.errFormNotReady,
    RefreshErrors.fillFailed => l10n.errFillFailed,
    RefreshErrors.noResult => l10n.errNoResult,
    RefreshErrors.cardNotFound => l10n.errCardNotFound,
    RefreshErrors.apiError => l10n.errApiError,
    RefreshErrors.generic || null => l10n.errQueryFailedGeneric,
    _ => key,
  };
  return detail == null || detail.isEmpty ? base : '$base ($detail)';
}

/// Localized display label for a card status.
String localizedStatusLabel(AppLocalizations l10n, GiftCardStatus status) {
  switch (status) {
    case GiftCardStatus.aktiv:
      return l10n.statusAktiv;
    case GiftCardStatus.eingeloest:
      return l10n.statusEingeloest;
    case GiftCardStatus.abgelaufen:
      return l10n.statusAbgelaufen;
    case GiftCardStatus.unbekannt:
      return l10n.statusUnbekannt;
  }
}
