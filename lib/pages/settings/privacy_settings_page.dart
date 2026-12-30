import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/continue_watching/continue_watching_service.dart';
import '../../services/p2p/p2p_settings_service.dart';
import '../../services/releases/release_alerts.dart';
import '../../services/theme/app_colors.dart';
import '../../widgets/settings/settings_list.dart';

/// P2P, the release alerts, and what this device remembers.
class PrivacySettingsPage extends StatelessWidget {
  const PrivacySettingsPage({super.key});

  Future<void> _clearHistory(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.raised,
        title: Text(l10n.clearHistory),
        content: Text(l10n.clearHistoryBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.addonsCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.clearHistoryAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ContinueWatchingService.clearAll();
    if (context.mounted) _say(context, l10n.clearHistoryDone);
  }

  Future<void> _freeSpace(BuildContext context) async {
    final done = context.l10n.freeSpaceDone;
    await CachedNetworkImageProvider.defaultCacheManager.emptyCache();
    PaintingBinding.instance.imageCache.clear();
    if (context.mounted) _say(context, done);
  }

  void _say(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final l10n = context.l10n;
    final titleStyle = TextStyle(
      color: AppColors.ink,
      fontSize: AppType.bodyLg,
      fontWeight: FontWeight.w600,
    );
    final bodyStyle =
        TextStyle(color: AppColors.inkMuted, fontSize: AppType.small);
    final divider =
        Divider(height: context.rem(AppRem.lg), color: AppColors.edge);
    return SettingsListPage(
      title: l10n.settingsPrivacyAlerts,
      children: [
        ValueListenableBuilder(
          valueListenable: P2pSettingsService.isP2pEnabled,
          builder: (context, isOn, _) => SwitchListTile.adaptive(
            contentPadding:
                EdgeInsets.symmetric(horizontal: context.rem(AppRem.sm)),
            title: Text(l10n.privacyP2p, style: titleStyle),
            subtitle: Text(l10n.privacyP2pBody, style: bodyStyle),
            activeTrackColor: AppColors.accent,
            value: isOn,
            onChanged: P2pSettingsService.setP2pEnabled,
          ),
        ),
        divider,
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.rem(AppRem.sm),
            vertical: context.rem(AppRem.snug),
          ),
          child: Text(l10n.alertsTitle, style: titleStyle),
        ),
        ValueListenableBuilder(
          valueListenable: ReleaseAlerts.scope,
          builder: (context, scope, _) => Column(
            children: [
              for (final option in AlertScope.values)
                ListTile(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: context.rem(AppRem.sm)),
                  dense: true,
                  selected: option == scope,
                  title: Text(
                    switch (option) {
                      AlertScope.all => l10n.alertsAll,
                      AlertScope.releases => l10n.alertsReleases,
                      AlertScope.watchlist => l10n.alertsWatchlist,
                      AlertScope.off => l10n.alertsOff,
                    },
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: AppType.bodyMd,
                    ),
                  ),
                  trailing: option == scope
                      ? Icon(Icons.check_rounded, color: AppColors.accent)
                      : null,
                  onTap: () => ReleaseAlerts.setScope(option),
                ),
            ],
          ),
        ),
        divider,
        SettingsRow(
          icon: Icons.history_rounded,
          title: l10n.clearHistory,
          onTap: () => _clearHistory(context),
        ),
        SettingsRow(
          icon: Icons.cleaning_services_rounded,
          title: l10n.freeSpace,
          value: l10n.freeSpaceBody,
          onTap: () => _freeSpace(context),
        ),
      ],
    );
  }
}
