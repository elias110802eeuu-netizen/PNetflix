import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/player/tv_upscaler.dart';
import 'player_glass.dart';
import 'player_menu_row.dart';

/// A screen with sparkles on it: the television upscaler.
class UpscaleIcon extends StatelessWidget {
  const UpscaleIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final size = IconTheme.of(context).size ?? 24;
    return Stack(
      alignment: Alignment.center,
      children: [
        const Icon(Icons.tv_rounded),
        Icon(Icons.auto_awesome_rounded, size: size * 0.42),
      ],
    );
  }
}

/// Off, or how far to take the picture up.
class PlayerUpscaleMenu extends StatelessWidget {
  final List<TvUpscale> levels;
  final TvUpscale selected;
  final ValueChanged<TvUpscale> onSelected;

  const PlayerUpscaleMenu({
    super.key,
    required this.levels,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // A stored 4K on a screen that stops at 2K is the best it has.
    final current = levels.contains(selected) ? selected : levels.last;
    return PlayerGlassCard(
      width: PlayerTheme.menuWidthFor(context),
      padding: EdgeInsets.all(context.rem(0.625)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlayerMenuHeader(title: l10n.playerUpscale.toUpperCase()),
          SizedBox(height: context.rem(AppRem.snug)),
          for (final level in levels)
            PlayerMenuRow(
              leading: Icon(
                level == TvUpscale.off
                    ? Icons.tv_off_rounded
                    : Icons.auto_awesome_rounded,
                size: context.rem(1),
                color: PlayerTheme.inkMuted,
              ),
              title: upscaleLabel(l10n, level),
              isSelected: level == current,
              onTap: () => onSelected(level),
            ),
          Padding(
            padding: EdgeInsets.all(context.rem(AppRem.sm)),
            child: Text(
              l10n.playerUpscaleHint,
              style: const TextStyle(
                color: PlayerTheme.inkSubtle,
                fontSize: AppType.caption,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Off", or the resolution the picture ends up at on this television.
String upscaleLabel(AppLocalizations l10n, TvUpscale level) {
  if (level == TvUpscale.off) return l10n.playerUpscaleOff;
  final height = TvUpscaler.targetHeight(level);
  return switch (height) {
    >= 2160 => '4K',
    >= 1440 => '2K',
    _ => '${height}p',
  };
}
