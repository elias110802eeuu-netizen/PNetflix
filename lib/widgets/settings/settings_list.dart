import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../../services/tv_mode_service.dart';
import '../common/first_focus_scope.dart';
import 'settings_scroll_view.dart';

/// A settings page that is a plain list: a title, and rows under it.
class SettingsListPage extends StatelessWidget {
  final String title;

  /// Said once above the rows, where the page needs explaining.
  final String? note;
  final List<Widget> children;

  const SettingsListPage({
    super.key,
    required this.title,
    this.note,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: context.l10n.commonBack,
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: context.rem(AppRem.icon),
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: AppType.titleSm,
          ),
        ),
      ),
      // A remote needs a starting point; a finger or a mouse does not.
      // Listened to because the answer can arrive after the first frame.
      body: ValueListenableBuilder<bool>(
        valueListenable: TvModeService.isTv,
        builder: (context, isTv, child) =>
            FirstFocusScope(ready: isTv, child: child!),
        child: SettingsScrollView(
          topPadding: 8,
          bottomPadding: 32 + MediaQuery.paddingOf(context).bottom,
          children: [
            if (note != null)
              Padding(
                padding: EdgeInsets.only(bottom: context.rem(AppRem.ms)),
                child: Text(
                  note!,
                  style: TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppType.body,
                  ),
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// One row: what it is, what it is set to, and an arrow.
class SettingsRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback onTap;

  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Material(
      color: Colors.transparent,
      child: ListTile(
        contentPadding: EdgeInsets.symmetric(
          horizontal: context.rem(AppRem.sm),
          vertical: context.rem(AppRem.snug),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.rem(AppRem.radiusMd)),
        ),
        focusColor: AppColors.inkAlpha(0.12),
        leading: Icon(
          icon,
          color: AppColors.ink,
          size: context.rem(AppRem.iconLg),
        ),
        title: Text(
          title,
          style: TextStyle(
            color: AppColors.ink,
            fontSize: AppType.bodyLg,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: value == null
            ? null
            : Text(
                value!,
                style: TextStyle(
                  color: AppColors.inkSubtle,
                  fontSize: AppType.small,
                ),
              ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: AppColors.inkDisabled,
          size: context.rem(AppRem.icon),
        ),
        onTap: onTap,
      ),
    );
  }
}
