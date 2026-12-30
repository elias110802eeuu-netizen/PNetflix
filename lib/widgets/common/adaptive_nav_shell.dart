import 'package:flutter/material.dart';

import '../../services/app_breakpoints.dart';
import '../../services/app_units.dart';
import 'top_bar.dart';
import '../../services/theme/app_colors.dart';
import 'section_tabs.dart';

/// Tier-aware nav chrome wrapping the Media hub's content area.
///
/// Desktop and tablet use one [TopBar] row with the sections in it. A phone has
/// no width for that, so its sections take a row of their own underneath. There
/// is no bottom bar: the artwork runs to the end of the screen.
class AdaptiveNavShell extends StatelessWidget {
  final Widget child;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onSearchTap;
  final VoidCallback? onNewsTap;

  /// A TV draws no bars here: [TvSideMenu] carries the sections, Search and
  /// Settings from inside [child], so the remote can reach them.
  final bool tvLayout;

  const AdaptiveNavShell({
    super.key,
    required this.child,
    this.onSettingsTap,
    this.onSearchTap,
    this.onNewsTap,
    this.tvLayout = false,
  });

  @override
  Widget build(BuildContext context) {
    // Both bars below are handed down const, so they will not rebuild on a
    // theme change on their own -- see AppColors.dependOn.
    AppColors.dependOn(context);
    if (tvLayout) return child;
    final tier = AppBreakpoints.of(context);
    final topPadding = MediaQuery.paddingOf(context).top;

    if (tier == ScreenTier.mobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: topPadding),
          TopBar(
            onSettingsTap: onSettingsTap,
            onSearchTap: onSearchTap,
            onNewsTap: onNewsTap,
          ),
          const SectionTabs(),
          SizedBox(height: context.rem(AppRem.snug)),
          Expanded(child: child),
        ],
      );
    }

    return Column(
      children: [
        SizedBox(height: topPadding),
        // Outside `child` (NestedNavigator) on purpose: a page pushed within
        // the hub's own navigator (Details, Search, ...) replaces everything
        // inside it, and the sections have to outlive that.
        TopBar(
            onSettingsTap: onSettingsTap,
            onSearchTap: onSearchTap,
            onNewsTap: onNewsTap,
          ),
        Expanded(child: child),
      ],
    );
  }
}
