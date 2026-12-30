import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/window/window_service.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../widgets/settings/settings_list.dart';
import 'appearance/home_rows_settings_page.dart';
import 'appearance/live_tv_settings_page.dart';
import 'backup_settings_page.dart';
import 'debrid_settings_page.dart';
import 'keyboard_shortcuts_page.dart';
import 'source_filter_settings_page.dart';
import 'sync_settings_page.dart';
import 'video_player_settings_page.dart';

/// What few people need, kept off the first page so that nobody has to read
/// past it.
class AdvancedSettingsPage extends StatelessWidget {
  const AdvancedSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    SettingsRow row(IconData icon, String title, Widget page) => SettingsRow(
          icon: icon,
          title: title,
          onTap: () => pushPage(context, page),
        );
    return SettingsListPage(
      title: l10n.settingsAdvanced,
      note: l10n.settingsAdvancedNote,
      children: [
        row(
          Icons.cloud_download_rounded,
          l10n.settingsCategoryDebrid,
          const DebridSettingsPage(),
        ),
        row(
          Icons.link_rounded,
          l10n.settingsCategoryConnect,
          const SyncSettingsPage(),
        ),
        row(
          Icons.filter_alt_rounded,
          l10n.settingsCategorySources,
          const SourceFilterSettingsPage(),
        ),
        row(
          Icons.memory_rounded,
          l10n.settingsVideoEngine,
          const VideoPlayerSettingsPage(isEngine: true),
        ),
        row(
          Icons.view_carousel_rounded,
          l10n.homeRowsTitle,
          const HomeRowsSettingsPage(),
        ),
        row(
          Icons.live_tv_rounded,
          l10n.liveTvSettingsTitle,
          const LiveTvSettingsPage(),
        ),
        row(
          Icons.cloud_upload_rounded,
          l10n.settingsCloudBackup,
          const BackupSettingsPage(isCloud: true),
        ),
        // There is no keyboard to press them on elsewhere.
        if (WindowService.instance.isDesktop)
          row(
            Icons.keyboard_rounded,
            l10n.settingsCategoryKeyboardShortcuts,
            const KeyboardShortcutsPage(),
          ),
      ],
    );
  }
}
