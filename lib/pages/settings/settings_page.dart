import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app_info.dart';
import '../../l10n/l10n.dart';
import '../../services/addon/addon_manager.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../widgets/settings/settings_list.dart';
import '../taste/taste_picker_page.dart';
import 'about_settings_page.dart';
import 'addons_settings_page.dart';
import 'advanced_settings_page.dart';
import 'appearance_settings_page.dart';
import 'backup_settings_page.dart';
import 'guide_settings_page.dart';
import 'language_settings_page.dart';
import 'privacy_settings_page.dart';
import 'video_player_settings_page.dart';

/// What people actually change. The rest is one row down, in Advanced.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? _appVersion;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final info = await PackageInfo.fromPlatform().catchError((_) => PackageInfo(
          appName: AppInfo.name,
          packageName: 'com.pnetflix.app',
          version: AppInfo.fallbackVersion,
          buildNumber: AppInfo.fallbackBuildNumber,
        ));
    if (mounted) {
      setState(() => _appVersion = AppInfo.versionLabel(info.version));
    }
  }

  Future<void> _navigateTo(Widget page) async {
    await pushPage(context, page);
    // The rows say what each page is set to.
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final l10n = context.l10n;
    return SettingsListPage(
      title: l10n.settingsTitle,
      children: [
        SettingsRow(
          icon: Icons.extension_rounded,
          title: l10n.settingsCategoryAddons,
          value: AddonManager.instance.addons
              .map((a) => a.manifest.name)
              .join(', '),
          onTap: () => _navigateTo(const AddonsSettingsPage()),
        ),
        SettingsRow(
          icon: Icons.school_rounded,
          title: l10n.guideTitle,
          value: l10n.guideSubtitle,
          onTap: () => _navigateTo(const GuideSettingsPage()),
        ),
        SettingsRow(
          icon: Icons.favorite_rounded,
          title: l10n.tasteSettings,
          onTap: () => _navigateTo(
            Builder(
              builder: (context) => TastePickerPage(
                isFirstRun: false,
                onDone: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
        SettingsRow(
          icon: Icons.translate_rounded,
          title: l10n.languageSettings,
          value: LanguageSettingsPage.currentName(context),
          onTap: () => _navigateTo(const LanguageSettingsPage()),
        ),
        SettingsRow(
          icon: Icons.play_circle_outline_rounded,
          title: l10n.settingsVideoSubs,
          onTap: () => _navigateTo(const VideoPlayerSettingsPage()),
        ),
        SettingsRow(
          icon: Icons.palette_rounded,
          title: l10n.settingsCategoryAppearance,
          onTap: () => _navigateTo(const AppearanceSettingsPage()),
        ),
        SettingsRow(
          icon: Icons.notifications_rounded,
          title: l10n.settingsPrivacyAlerts,
          onTap: () => _navigateTo(const PrivacySettingsPage()),
        ),
        SettingsRow(
          icon: Icons.save_alt_rounded,
          title: l10n.settingsCategoryBackup,
          onTap: () => _navigateTo(const BackupSettingsPage()),
        ),
        Divider(height: context.rem(AppRem.lg), color: AppColors.edge),
        SettingsRow(
          icon: Icons.tune_rounded,
          title: l10n.settingsAdvanced,
          onTap: () => _navigateTo(const AdvancedSettingsPage()),
        ),
        SettingsRow(
          icon: Icons.info_outline_rounded,
          title: l10n.settingsCategoryAbout(AppInfo.name),
          value: _appVersion,
          onTap: () => _navigateTo(const AboutSettingsPage()),
        ),
      ],
    );
  }
}
