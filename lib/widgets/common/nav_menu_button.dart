import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../../pages/hub/section_page.dart';
import '../../utils/hub_controller.dart';
import '../../utils/navigation/route_transitions.dart';
import 'focus_highlight.dart';

/// The menu at the end of [TopBar]: the secondary sections, each opening on a
/// page of its own, and Settings.
class NavMenuButton extends StatelessWidget {
  final VoidCallback onSettingsTap;

  const NavMenuButton({super.key, required this.onSettingsTap});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return FocusHighlight(
      child: MenuAnchor(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(AppColors.raised),
          elevation: const WidgetStatePropertyAll(0),
          side: WidgetStatePropertyAll(BorderSide(color: AppColors.edge)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius:
                  BorderRadius.circular(context.rem(AppRem.radiusMd)),
            ),
          ),
        ),
        menuChildren: [
          for (final section in HubController.instance.currentSections)
            if (section.isSecondary)
              _item(
                context,
                section.icon,
                section.localizedLabel(context),
                () => pushPage(context, SectionPage(section: section)),
              ),
          Divider(height: context.rem(AppRem.sm), color: AppColors.edge),
          _item(
            context,
            Icons.settings_rounded,
            context.l10n.commonSettings,
            onSettingsTap,
          ),
        ],
        builder: (context, menu, _) => IconButton(
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          tooltip: context.l10n.navMenu,
          padding: EdgeInsets.zero,
          constraints: BoxConstraints.tightFor(
            width: context.rem(AppRem.target),
            height: context.rem(AppRem.target),
          ),
          color: AppColors.ink,
          icon: Icon(Icons.menu_rounded, size: context.rem(AppRem.iconMd)),
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) =>
      MenuItemButton(
        onPressed: onTap,
        leadingIcon: Icon(
          icon,
          color: AppColors.inkMuted,
          size: context.rem(AppRem.icon),
        ),
        child: Text(
          label,
          style: TextStyle(color: AppColors.ink, fontSize: AppType.bodyMd),
        ),
      );
}
