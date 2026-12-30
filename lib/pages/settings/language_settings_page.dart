import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../../services/theme/app_theme_service.dart';
import '../../widgets/common/glass_back_button.dart';

/// One choice for the whole app: its own texts, and the titles and
/// descriptions of what it lists.
///
/// Each language is written in itself, so that someone lost in the wrong one
/// can still find theirs.
class LanguageSettingsPage extends StatelessWidget {
  const LanguageSettingsPage({super.key});

  static const _languages = <(Locale, String)>[
    (Locale('en'), 'English (United States)'),
    (Locale('es'), 'Español (España)'),
    (Locale('es', '419'), 'Español (Latinoamérica)'),
  ];

  /// The chosen language's own name, for the row that opens this page.
  static String currentName(BuildContext context) {
    final chosen = AppThemeService.locale.value;
    for (final (locale, name) in _languages) {
      if (locale == chosen) return name;
    }
    return context.l10n.languageAutomatic;
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final inset = AppSpacing.pageInset(context);
    final l10n = context.l10n;
    Widget note(String text) => Padding(
          padding: EdgeInsets.symmetric(
            horizontal: inset,
            vertical: context.rem(AppRem.sm),
          ),
          child: Text(
            text,
            style: TextStyle(color: AppColors.inkMuted, fontSize: AppType.body),
          ),
        );
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: AppThemeService.locale,
          builder: (context, chosen, _) => ListView(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: inset,
                  vertical: context.rem(AppRem.sm),
                ),
                child: Row(
                  children: [
                    const GlassBackButton(),
                    SizedBox(width: context.rem(AppRem.ms)),
                    Expanded(
                      child: Text(
                        l10n.languageSettings,
                        style: TextStyle(
                          color: AppColors.ink,
                          fontSize: AppType.heading,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              note(l10n.languageSettingsBody),
              _option(context, l10n.languageAutomatic, null, chosen),
              for (final (locale, name) in _languages)
                _option(context, name, locale, chosen),
              Divider(
                height: context.rem(AppRem.lg),
                color: AppColors.edge,
              ),
              ValueListenableBuilder(
                valueListenable: AppThemeService.preferNativeTitles,
                builder: (context, isNative, _) => SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.symmetric(horizontal: inset),
                  activeTrackColor: AppColors.accent,
                  title: Text(
                    l10n.appearanceNativeTitlesTitle,
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: AppType.bodyLg,
                    ),
                  ),
                  subtitle: Text(
                    l10n.appearanceNativeTitlesSubtitle,
                    style: TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppType.small,
                    ),
                  ),
                  value: isNative,
                  onChanged: AppThemeService.setPreferNativeTitles,
                ),
              ),
              note(l10n.languageCredit),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(
    BuildContext context,
    String name,
    Locale? locale,
    Locale? chosen,
  ) {
    final isChosen = locale == chosen;
    return ListTile(
      contentPadding:
          EdgeInsets.symmetric(horizontal: AppSpacing.pageInset(context)),
      selected: isChosen,
      title: Text(
        name,
        style: TextStyle(
          color: AppColors.ink,
          fontSize: AppType.bodyLg,
          fontWeight: isChosen ? FontWeight.w800 : FontWeight.w500,
        ),
      ),
      trailing: isChosen
          ? Icon(Icons.check_rounded, color: AppColors.accent)
          : null,
      onTap: () => AppThemeService.setLocale(locale),
    );
  }
}
