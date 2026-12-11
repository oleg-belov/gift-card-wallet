import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/generated/app_localizations.dart';
import '../models/gift_card.dart';
import '../state/providers.dart';

/// Opens the "Edit manually" sheet for [card]: remaining balance, initial
/// amount, expiry date and nickname.
Future<void> showCardEditSheet(
  BuildContext context,
  WidgetRef ref,
  GiftCard card,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CardEditSheet(card: card),
  );
}

/// Manual corrections for one card. Editing never triggers an online query;
/// the next answer only moves the remaining balance again.
class _CardEditSheet extends ConsumerStatefulWidget {
  const _CardEditSheet({required this.card});

  final GiftCard card;

  @override
  ConsumerState<_CardEditSheet> createState() => _CardEditSheetState();
}

class _CardEditSheetState extends ConsumerState<_CardEditSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _balanceCtrl = TextEditingController(
    text: widget.card.balance.toStringAsFixed(2),
  );
  late final _initialCtrl = TextEditingController(
    text: widget.card.initialBalance?.toStringAsFixed(2) ?? '',
  );
  late final _nicknameCtrl = TextEditingController(
    text: widget.card.nickname ?? '',
  );
  final _expiryCtrl = TextEditingController();

  /// ISO day (`YYYY-MM-DD`) matching [GiftCard.expiryDate]; null = unknown.
  String? _expiry;

  @override
  void initState() {
    super.initState();
    _setExpiryText(widget.card.expiryDate);
  }

  @override
  void dispose() {
    _balanceCtrl.dispose();
    _initialCtrl.dispose();
    _nicknameCtrl.dispose();
    _expiryCtrl.dispose();
    super.dispose();
  }

  static double? _parseAmount(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  void _setExpiryText(String? iso) {
    _expiry = iso;
    _expiryCtrl.text = iso == null
        ? ''
        : DateFormat('dd.MM.yyyy').format(DateTime.parse(iso));
  }

  Future<void> _pickExpiry() async {
    // Dates before the validity window (a long-expired card) only need to
    // stay selectable as the picker's starting point.
    final firstDate = DateTime(2015);
    final lastDate = DateTime(2100, 12, 31);
    var initialDate = _expiry == null
        ? DateTime.now()
        : DateTime.parse(_expiry!);
    if (initialDate.isBefore(firstDate)) initialDate = firstDate;
    if (initialDate.isAfter(lastDate)) initialDate = lastDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked == null || !mounted) return;
    setState(
      () => _setExpiryText(
        GiftCard.isoDate(DateTime(picked.year, picked.month, picked.day)),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final newBalance = _parseAmount(_balanceCtrl.text)!;
    final typedInitial = _initialCtrl.text.trim();
    final nickname = _nicknameCtrl.text.trim();
    final card = widget.card;
    await ref
        .read(cardListProvider.notifier)
        .updateCard(
          card.copyWith(
            balance: newBalance,
            // The typed amount wins. Left empty, a stored amount stays as it is
            // and the very first manual entry fixes the initial amount to the
            // balance (a 0.00 balance leaves it unknown).
            initialBalance: typedInitial.isEmpty
                ? (card.initialBalance ?? newBalance)
                : _parseAmount(typedInitial),
            expiryDate: _expiry,
            clearExpiryDate: _expiry == null,
            nickname: nickname.isEmpty ? null : nickname,
            isManuallyEdited: true,
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.editTitle,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _balanceCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: l10n.balanceField),
                validator: (v) {
                  final parsed = _parseAmount(v ?? '');
                  if (parsed == null || parsed < 0) {
                    return l10n.invalidAmount;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _initialCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: l10n.initialBalanceField,
                ),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.isEmpty) return null;
                  final parsed = _parseAmount(text);
                  if (parsed == null || parsed <= 0) {
                    return l10n.invalidAmount;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                readOnly: true,
                controller: _expiryCtrl,
                onTap: _pickExpiry,
                decoration: InputDecoration(
                  labelText: l10n.expiryField,
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_expiry != null)
                        IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: l10n.clearExpiry,
                          onPressed: () => setState(() => _setExpiryText(null)),
                        ),
                      IconButton(
                        icon: const Icon(Icons.calendar_month_outlined),
                        tooltip: l10n.expiryLabel,
                        onPressed: _pickExpiry,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nicknameCtrl,
                decoration: InputDecoration(labelText: l10n.nicknameField),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                icon: const Icon(Icons.save_outlined),
                label: Text(l10n.save),
                onPressed: _save,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
