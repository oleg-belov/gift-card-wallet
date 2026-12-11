import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../services/external_apps.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/share_code_sheet.dart';
import '../widgets/stat_tile.dart';
import 'lock_screen.dart';
import 'statistics_screen.dart';

/// Profile tab: language, wallet stats, spending, security (PIN / lock),
/// the Lidl Plus shortcut and data housekeeping.
class ProfileTab extends ConsumerWidget {
  const ProfileTab({super.key, this.visible = true});

  /// Whether this tab is currently visible. The spending figures load from
  /// the activity log only once the tab is shown — the shell keeps every
  /// tab built in an [IndexedStack].
  final bool visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cards = ref.watch(cardListProvider).value ?? const [];
    final active = ref.watch(activeCardsProvider);
    final archived = ref.watch(archivedCardsProvider);
    final total = ref.watch(totalActiveBalanceProvider);
    final currentLanguage = Localizations.localeOf(context).languageCode;
    final currency = active.isEmpty ? 'CHF' : active.first.currency;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _SectionHeader(title: l10n.statsSection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: StatTile(
                  label: l10n.statTotalCards,
                  value: '${cards.length}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  label: l10n.statActiveCards,
                  value: '${active.length}',
                  highlight: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  label: l10n.statArchivedCards,
                  value: '${archived.length}',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: AppColors.heroGradient,
              borderRadius: BorderRadius.circular(24),
              boxShadow: AppColors.cardGlow,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.statTotalBalance.toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white70,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${total.toStringAsFixed(2)} $currency',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.savings_outlined,
                  color: AppColors.yellow,
                  size: 34,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _SpendingCard(
            visible: visible,
            currency: currency,
            onOpen: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const StatisticsScreen())),
          ),
        ),
        _SectionHeader(title: l10n.languageSection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.outline),
            ),
            child: Row(
              children: [
                _LanguageOption(
                  label: l10n.languageEnglish,
                  code: 'en',
                  selected: currentLanguage == 'en',
                ),
                _LanguageOption(
                  label: l10n.languageGerman,
                  code: 'de',
                  selected: currentLanguage == 'de',
                ),
              ],
            ),
          ),
        ),
        _SectionHeader(title: l10n.securitySection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.password, color: AppColors.blue),
                  title: Text(
                    l10n.changePinMenu,
                    style: theme.textTheme.titleMedium,
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.slateMuted,
                  ),
                  onTap: () => showChangePinSheet(context),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(
                    Icons.lock_outline,
                    color: AppColors.blue,
                  ),
                  title: Text(l10n.lockNow, style: theme.textTheme.titleMedium),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.slateMuted,
                  ),
                  onTap: () => ref.read(lockStateProvider.notifier).lock(),
                ),
              ],
            ),
          ),
        ),
        _SectionHeader(title: l10n.shareSection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.qr_code_2, color: AppColors.blue),
              title: Text(l10n.shareCards, style: theme.textTheme.titleMedium),
              subtitle: Text(
                l10n.shareCardsSubtitle,
                style: theme.textTheme.bodySmall,
              ),
              trailing: const Icon(
                Icons.chevron_right,
                color: AppColors.slateMuted,
              ),
              onTap: () => showShareCodeSheet(context, active),
            ),
          ),
        ),
        _SectionHeader(title: l10n.lidlPlusSection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(
                Icons.local_offer_outlined,
                color: AppColors.blue,
              ),
              title: Text(
                l10n.openLidlPlus,
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Text(
                l10n.lidlPlusSubtitle,
                style: theme.textTheme.bodySmall,
              ),
              trailing: const Icon(
                Icons.open_in_new,
                color: AppColors.slateMuted,
              ),
              onTap: () => openLidlPlus(context),
            ),
          ),
        ),
        _SectionHeader(title: l10n.aboutSection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.chipBlue,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.appTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.blue,
                  ),
                ),
                const SizedBox(height: 6),
                Text(l10n.personalUseNotice, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 8),
                Text(l10n.aboutBody, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
    );
  }
}

/// The last twelve months' spending at a glance; tapping opens the full
/// statistics screen.
class _SpendingCard extends ConsumerWidget {
  const _SpendingCard({
    required this.visible,
    required this.currency,
    required this.onOpen,
  });

  final bool visible;
  final String currency;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stats = visible ? ref.watch(spendingStatsProvider).value : null;

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.spendingWindowCaption.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.slateMuted,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      stats == null
                          ? '…'
                          : '${stats.totalSpent.toStringAsFixed(2)} $currency',
                      style: theme.textTheme.headlineMedium,
                    ),
                    Text(
                      l10n.monthlyAverageValue(
                        stats?.averagePerMonth.toStringAsFixed(2) ?? '…',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.slateMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _LanguageOption extends ConsumerWidget {
  const _LanguageOption({
    required this.label,
    required this.code,
    required this.selected,
  });

  final String label;
  final String code;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Expanded(
      child: Material(
        color: selected ? AppColors.chipBlue : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () async {
            final notifier = ref.read(localeProvider.notifier);
            final current = Localizations.localeOf(context).languageCode;
            // Only write when the choice actually changes.
            if (current != code) await notifier.toggle();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: selected ? AppColors.blue : AppColors.slate,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  code.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: selected ? AppColors.blue : AppColors.slateMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
