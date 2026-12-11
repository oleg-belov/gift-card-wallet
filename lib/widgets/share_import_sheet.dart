import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../models/card_transaction.dart';
import '../models/gift_card.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';

/// Outcome of a share import: how many cards were added to the wallet and
/// how many were already in it.
typedef ShareImportResult = ({int added, int skipped});

/// Asks before adding cards read from another phone's share code, then adds
/// the ones the wallet does not have yet. Returns null when the sheet was
/// dismissed without adding.
Future<ShareImportResult?> showShareImportSheet(
  BuildContext context,
  List<GiftCard> cards,
) {
  return showModalBottomSheet<ShareImportResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ShareImportSheet(cards: cards),
  );
}

/// The receiving side of sharing cards. It shows what the scanned code
/// holds and adds it in one tap; cards already in the wallet are left
/// alone. Closes itself as soon as the app locks, like the sheet that
/// shows the code.
class ShareImportSheet extends ConsumerStatefulWidget {
  const ShareImportSheet({super.key, required this.cards});

  /// Cards read from the share code, not saved yet.
  final List<GiftCard> cards;

  @override
  ConsumerState<ShareImportSheet> createState() => _ShareImportSheetState();
}

class _ShareImportSheetState extends ConsumerState<ShareImportSheet> {
  bool _adding = false;

  void _onLockChange(AppLockState? previous, AppLockState next) {
    if (next != AppLockState.unlocked) _close();
  }

  void _close([ShareImportResult? result]) {
    final route = ModalRoute.of(context);
    // Already closing: a second pop would close the screen underneath.
    if (route != null && !route.isCurrent) return;
    Navigator.of(context).pop(result);
  }

  Future<void> _add() async {
    setState(() => _adding = true);
    var added = 0;
    var skipped = 0;
    try {
      for (final card in widget.cards) {
        final result = await ref.read(cardListProvider.notifier).addCard(card);
        if (result.isDuplicate) {
          skipped++;
          continue;
        }
        added++;
        await _recordActivation(result.id!, card);
      }
    } on StateError {
      // The app locked mid-import: the sheet is already closing and the
      // wallet lists what was saved before that.
      return;
    }
    if (!mounted) return;
    _close((added: added, skipped: skipped));
  }

  /// The sender's balance is the first one known here, so the activity log
  /// starts the way it does after a card's first online check. A card that
  /// was never synced has no balance to log.
  Future<void> _recordActivation(int cardId, GiftCard card) async {
    final syncedAt = card.lastRefreshed;
    if (syncedAt == null) return;
    try {
      await ref
          .read(transactionDaoProvider)
          .insert(
            CardTransaction(
              cardId: cardId,
              type: CardTransactionType.activation,
              amount: card.balance,
              balanceAfter: card.balance,
              createdAt: syncedAt,
            ),
          );
    } on StateError {
      // Crypto session locked mid-import; skip the history row.
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppLockState>(lockStateProvider, _onLockChange);
    // Nothing of the code is drawn while locked, not even for the frames in
    // which the sheet is still sliding away.
    if (ref.watch(lockStateProvider) != AppLockState.unlocked) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final inWallet = {
      for (final card
          in ref.watch(cardListProvider).value ?? const <GiftCard>[])
        card.cardNumber,
    };
    final newCount = widget.cards
        .where((c) => !inWallet.contains(c.cardNumber))
        .length;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              newCount == 0
                  ? l10n.shareImportAllKnown
                  : l10n.shareImportTitle(newCount),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            // Flexible, so a long list scrolls and the button stays visible.
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.cards.length,
                itemBuilder: (context, index) => _ImportRow(
                  card: widget.cards[index],
                  known: inWallet.contains(widget.cards[index].cardNumber),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (newCount == 0)
              OutlinedButton(
                onPressed: () => _close(),
                child: Text(l10n.shareImportClose),
              )
            else
              FilledButton.icon(
                onPressed: _adding ? null : _add,
                icon: const Icon(Icons.download_done_outlined, size: 20),
                label: Text(l10n.shareImportAdd(newCount)),
              ),
          ],
        ),
      ),
    );
  }
}

/// One card of the scanned code: its name and balance, or a note that the
/// wallet already has it.
class _ImportRow extends StatelessWidget {
  const _ImportRow({required this.card, required this.known});

  final GiftCard card;

  /// A card with this number is already in the wallet.
  final bool known;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final number = card.cardNumber;
    final color = known ? AppColors.slateMuted : AppColors.blue;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        known ? Icons.check_circle_outline : Icons.credit_card_outlined,
        color: color,
      ),
      title: Text(
        card.nickname ?? l10n.cardEndingIn(number.substring(number.length - 4)),
        style: theme.textTheme.titleMedium?.copyWith(
          color: known ? AppColors.slateMuted : null,
        ),
      ),
      subtitle: Text(
        card.lastRefreshed == null
            ? l10n.shareImportBalanceUnknown
            : '${card.balance.toStringAsFixed(2)} ${card.currency}',
        style: theme.textTheme.bodySmall,
      ),
      trailing: known
          ? Text(
              l10n.shareImportDuplicate,
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppColors.slateMuted,
              ),
            )
          : null,
    );
  }
}
