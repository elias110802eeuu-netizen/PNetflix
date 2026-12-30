import 'package:flutter/material.dart';
import '../../app_info.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';

/// The app's name in the header: the word alone, or the icon alone where the
/// header shares its row with the section tabs on a tablet.
class SidebarLogo extends StatelessWidget {
  /// Whether the wordmark is drawn beside the icon. Off only where the header
  /// has to share its row with the section tabs on a tablet, which cannot
  /// hold both at 600px.
  final bool showWordmark;

  const SidebarLogo({super.key, this.showWordmark = true});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    if (!showWordmark) {
      final iconSize = context.rem(AppRem.logo);
      return Image.asset(
        'assets/icon.png',
        width: iconSize,
        height: iconSize,
        fit: BoxFit.contain,
      );
    }
    return Text(
      AppInfo.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      // Clamped: this sits inside TopBar's fixed height, which every caller
      // uses to inset content below the bar (#69).
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: TextStyle(
        color: AppColors.ink,
        fontWeight: FontWeight.w900,
        fontSize: AppType.title,
        letterSpacing: -0.5, // px: tracking, not a layout size
      ),
    );
  }
}
