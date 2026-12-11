import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../models/gift_card.dart';
import '../services/external_apps.dart';
import '../theme/app_theme.dart';
import '../utils/app_text.dart';
import '../utils/brightness_guard.dart';
import 'barcode_view.dart';

/// Opens the card's barcode for the cashier straight from the wallet: a
/// modal sheet with the scannable code at maximum brightness.
Future<void> showBarcodeSheet(
  BuildContext context,
  GiftCard card, {
  VoidCallback? onOpenDetails,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _BarcodeSheet(card: card, onOpenDetails: onOpenDetails),
  );
}

class _BarcodeSheet extends StatefulWidget {
  const _BarcodeSheet({required this.card, this.onOpenDetails});

  final GiftCard card;

  /// Called after the sheet closed when "View details" was tapped.
  final VoidCallback? onOpenDetails;

  @override
  State<_BarcodeSheet> createState() => _BarcodeSheetState();
}

class _BarcodeSheetState extends State<_BarcodeSheet> {
  final _brightness = BrightnessGuard();

  @override
  void initState() {
    super.initState();
    _brightness.raise();
  }

  @override
  void dispose() {
    _brightness.restore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final card = widget.card;
    final onOpenDetails = widget.onOpenDetails;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              card.nickname ?? l10n.fullScreenBarcode,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              '${card.balance.toStringAsFixed(2)} ${card.currency}',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // BarcodeView pads its code by 16 on each side; the code
                  // follows the sheet width so it fits every screen.
                  final width = (constraints.maxWidth - 32)
                      .clamp(240.0, 400.0)
                      .toDouble();
                  return BarcodeView(
                    data: card.checkoutBarcode,
                    barcodeFormat: card.barcodeFormat,
                    showText: false,
                    width: width,
                    height: width * 0.4,
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Text(
              groupDigits(card.checkoutBarcode),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(letterSpacing: 2),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.maxBrightnessNote,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                if (onOpenDetails != null)
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onOpenDetails();
                    },
                    icon: const Icon(Icons.info_outline, size: 18),
                    label: Text(l10n.viewDetails),
                  ),
                TextButton.icon(
                  onPressed: () => openLidlPlus(context),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(l10n.openLidlPlus),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
