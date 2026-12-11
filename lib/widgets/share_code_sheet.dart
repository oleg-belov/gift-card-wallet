import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../models/gift_card.dart';
import '../services/share_code.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../utils/brightness_guard.dart';
import 'barcode_view.dart';

/// Shows [cards] as share codes for another phone running this app: one QR
/// code, or several one after another when they do not fit in one. The
/// other phone scans them in its Scan tab.
///
/// A wallet without cards, or a card with incomplete data, gets a message
/// instead of a sheet.
Future<void> showShareCodeSheet(
  BuildContext context,
  List<GiftCard> cards,
) async {
  final l10n = AppLocalizations.of(context);
  final List<List<GiftCard>> pages;
  try {
    pages = paginateShareCode(cards);
  } on ArgumentError {
    _showMessage(context, l10n.shareCodeInvalidCard);
    return;
  }
  if (pages.isEmpty) {
    _showMessage(context, l10n.shareNoCards);
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ShareCodeSheet(cards: cards, pages: pages),
  );
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// The sender side of sharing cards: a share code at maximum brightness.
/// Closes itself as soon as the app locks — the code carries card numbers
/// and PINs and must not stay on screen above the lock screen.
class ShareCodeSheet extends ConsumerStatefulWidget {
  const ShareCodeSheet({super.key, required this.cards, required this.pages});

  /// Every card being shared.
  final List<GiftCard> cards;

  /// The cards grouped as shown: one entry per code.
  final List<List<GiftCard>> pages;

  @override
  ConsumerState<ShareCodeSheet> createState() => _ShareCodeSheetState();
}

class _ShareCodeSheetState extends ConsumerState<ShareCodeSheet> {
  final _brightness = BrightnessGuard();

  /// The code of every page, built once — they never change while shown.
  late final List<String> _codes;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _brightness.raise();
    _codes = [for (final page in widget.pages) encodeShareCode(page)];
  }

  @override
  void dispose() {
    _brightness.restore();
    super.dispose();
  }

  void _onLockChange(AppLockState? previous, AppLockState next) {
    if (next != AppLockState.unlocked) _close();
  }

  void _close() {
    final route = ModalRoute.of(context);
    // Already closing: a second pop would close the screen underneath.
    if (route != null && !route.isCurrent) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppLockState>(lockStateProvider, _onLockChange);
    // Nothing sensitive is drawn while locked, not even for the frames in
    // which the sheet is still sliding away.
    if (ref.watch(lockStateProvider) != AppLockState.unlocked) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final single = widget.cards.length == 1;
    final last = _page == _codes.length - 1;
    final number = single ? widget.cards.single.cardNumber : '';

    // On a short screen the code gives way to the text and the buttons
    // below it; the sheet only scrolls if even that is not enough.
    final maxSide = MediaQuery.sizeOf(context).height * 0.45;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              single
                  ? l10n.shareCardTitle
                  : l10n.shareCardsTitle(widget.cards.length),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              single
                  ? (widget.cards.single.nickname ??
                        l10n.cardEndingIn(number.substring(number.length - 4)))
                  : l10n.maxBrightnessNote,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // BarcodeView pads its code by 16 on each side, which is
                  // the quiet zone; the code follows the sheet width and is
                  // capped so the buttons below it stay on screen.
                  final width = math.min(
                    (constraints.maxWidth - 32).clamp(240.0, 400.0).toDouble(),
                    maxSide,
                  );
                  return BarcodeView(
                    data: _codes[_page],
                    barcodeFormat: 'qr',
                    showText: false,
                    width: width,
                    height: width,
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Text(
              l10n.shareCodeHint(l10n.scanTab),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 6),
            Text(
              l10n.shareCodeWarning,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.slateMuted,
              ),
            ),
            if (_codes.length > 1) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.shareCodePage(_page + 1, _codes.length),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (!last)
                    FilledButton.icon(
                      onPressed: () => setState(() => _page++),
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: Text(l10n.shareCodeNext),
                    )
                  else
                    OutlinedButton(
                      onPressed: _close,
                      child: Text(l10n.shareCodeDone),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
