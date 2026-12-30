import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../common/focus_fill.dart';
import 'player_glass.dart';

/// "Audio" and "Subs", above whichever of the two lists is open.
class PlayerTracksTabs extends StatelessWidget {
  final bool showsSubtitles;
  final ValueChanged<bool> onChanged;

  const PlayerTracksTabs({
    super.key,
    required this.showsSubtitles,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _Tab(
            icon: Icons.audiotrack_rounded,
            label: context.l10n.playerTabAudio,
            isSelected: !showsSubtitles,
            onTap: () => onChanged(false),
          ),
        ),
        SizedBox(width: context.rem(AppRem.snug)),
        Expanded(
          child: _Tab(
            icon: Icons.subtitles_rounded,
            label: context.l10n.playerTabSubtitles,
            isSelected: showsSubtitles,
            onTap: () => onChanged(true),
          ),
        ),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _Tab({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = context.rem(0.5625);
    final color = isSelected ? PlayerTheme.ink : PlayerTheme.inkSubtle;
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        type: MaterialType.transparency,
        child: FocusFill(
          radius: radius,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(radius),
            child: Container(
              constraints: BoxConstraints(minHeight: context.rem(2.5)),
              padding: EdgeInsets.all(context.rem(AppRem.xs)),
              decoration: BoxDecoration(
                color: isSelected
                    ? PlayerTheme.accent.withValues(alpha: 0.18)
                    : PlayerTheme.raised,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: isSelected
                      ? PlayerTheme.accent.withValues(alpha: 0.55)
                      : PlayerTheme.edgeSoft,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: context.rem(1), color: color),
                  SizedBox(width: context.rem(AppRem.snug)),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: AppType.caption,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
