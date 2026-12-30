import 'focus_highlight.dart';
import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';

import '../../services/releases/release_alerts.dart';
import '../../services/app_breakpoints.dart';
import '../../services/app_units.dart';
import 'nav_menu_button.dart';
import 'section_tabs.dart';
import 'sidebar_logo.dart';
import '../../services/theme/app_colors.dart';

/// The bar above the hub's content, one definition for every tier: the app's
/// name, then Search, the bell and the menu. On tablet and desktop the hub's
/// sections sit in it too (see [SectionTabs]); a phone has them underneath.
class TopBar extends StatelessWidget {
  /// The height available to the bar, or null for the standard one,
  /// [AppRem.bar] at the current text size. Callers should inset their content
  /// by this amount so nothing sits beneath the bar.
  final double? height;

  /// Invoked when Settings is picked in the menu.
  final VoidCallback? onSettingsTap;

  /// Invoked when the search button is tapped.
  final VoidCallback? onSearchTap;

  /// Invoked when the bell is tapped.
  final VoidCallback? onNewsTap;

  /// The standard bar's height at the default text size; it grows with the
  /// text (see [AppRem.bar]).
  static const double sharedHeight = AppRem.bar * AppUnits.remPixels;

  const TopBar({
    super.key,
    this.height,
    this.onSettingsTap,
    this.onSearchTap,
    this.onNewsTap,
  });

  @override
  Widget build(BuildContext context) {
    // AdaptiveNavShell passes `onSettingsTap`, so this one is not const --
    // but its parent is reached through a const HubPage, so the chain above
    // it does not rebuild either.
    AppColors.dependOn(context);
    final tier = AppBreakpoints.of(context);
    final hasSections = tier != ScreenTier.mobile;
    return Container(
      height: height ?? context.rem(AppRem.bar),
      // The page's own color, with no edge: the bar is part of the page.
      color: AppColors.canvas,
      padding: EdgeInsets.symmetric(horizontal: context.rem(AppRem.md)),
      // spaceBetween, not a Spacer() alongside Flexible: both default to
      // flex 1, so a Spacer sibling splits the remaining width evenly with
      // the logo's Flexible allocation instead of yielding it all -- since
      // Flexible only shrinks to content (FlexFit.loose) and Flutter's Flex
      // layout doesn't reclaim an undersized flex child's unused
      // allocation for its sibling, that leftover became a growing gap
      // between the logo and the button as the bar got wider. spaceBetween
      // has no such competition: the Flexible logo (alone, no competing
      // flex sibling) shrinks to its own content, and spaceBetween pushes
      // whatever's actually left to the far right.
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // The wordmark gives way on a tablet: with it, the tabs and the
          // buttons do not fit 600px.
          if (hasSections) ...[
            SidebarLogo(showWordmark: tier == ScreenTier.desktop),
            SizedBox(width: context.rem(AppRem.md)),
            const Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SectionTabs(),
              ),
            ),
          ] else
            const Flexible(child: SidebarLogo()),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onSearchTap != null) SearchIconButton(onTap: onSearchTap!),
              if (onNewsTap != null) NewsIconButton(onTap: onNewsTap!),
              if (onSettingsTap != null)
                NavMenuButton(onSettingsTap: onSettingsTap!),
            ],
          ),
        ],
      ),
    );
  }
}

/// The Search button in [TopBar].
class SearchIconButton extends StatelessWidget {
  final VoidCallback onTap;

  const SearchIconButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return FocusHighlight(
      child: IconButton(
        onPressed: onTap,
        tooltip: context.l10n.commonSearch,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(
        width: context.rem(AppRem.target),
        height: context.rem(AppRem.target),
      ),
        style: IconButton.styleFrom(
          foregroundColor: AppColors.ink,
        ),
        icon: Icon(Icons.search_rounded, size: context.rem(AppRem.icon)),
      ),
    );
  }
}

/// The bell, styled to match the buttons beside it, with a count of the titles
/// that became playable since it was last opened.
class NewsIconButton extends StatelessWidget {
  final VoidCallback onTap;

  const NewsIconButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return FocusHighlight(
      child: IconButton(
        onPressed: onTap,
        tooltip: context.l10n.newsTitle,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(
          width: context.rem(AppRem.target),
          height: context.rem(AppRem.target),
        ),
        style: IconButton.styleFrom(
          foregroundColor: AppColors.ink,
        ),
        icon: ValueListenableBuilder(
          valueListenable: ReleaseAlerts.unread,
          builder: (context, unread, _) => Badge.count(
            count: unread,
            isLabelVisible: unread > 0,
            child: Icon(
              Icons.notifications_rounded,
              size: context.rem(AppRem.icon),
            ),
          ),
        ),
      ),
    );
  }
}
