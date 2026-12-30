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
