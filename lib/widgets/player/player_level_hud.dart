import 'package:flutter/material.dart';

import '../../services/app_units.dart';

/// The volume or the brightness while it is being changed: an icon, a bar and
/// the figure, at the top so it does not cover the scene.
///
/// The bar carries a mark at 100%, and turns orange past it.
class PlayerLevelHud extends StatelessWidget {
  final IconData icon;

  /// 1 is 100%.
  final double level;
  final double max;
  final String label;

  const PlayerLevelHud({
    super.key,
    required this.icon,
    required this.level,
    required this.max,
    required this.label,
  });

  static const _boost = Color(0xFFFF8A00);

  @override
  Widget build(BuildContext context) {
    final color = level > 1.001 ? _boost : Colors.white;
    final height = context.rem(AppRem.snug);
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: EdgeInsets.only(top: context.rem(AppRem.lg)),
          padding: EdgeInsets.symmetric(
            horizontal: context.rem(AppRem.md),
            vertical: context.rem(AppRem.ms),
          ),
          decoration: BoxDecoration(
            color: const Color(0xD90F1117),
            borderRadius: BorderRadius.circular(context.rem(AppRem.radiusLg)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: context.rem(AppRem.iconMd)),
              SizedBox(width: context.rem(AppRem.ms)),
              SizedBox(
                width: context.rem(AppRem.cardMax),
                height: height,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(height),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0x33FFFFFF)),
                      FractionallySizedBox(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: (level / max).clamp(0, 1),
                        child: ColoredBox(color: color),
                      ),
                      Align(
                        // From -1 to 1 across the bar.
                        alignment: AlignmentDirectional(2 / max - 1, 0),
                        child: SizedBox(
                          width: context.rem(AppRem.xxs),
                          child: const ColoredBox(color: Color(0xFF0F1117)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: context.rem(AppRem.ms)),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: AppType.bodyLg,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
