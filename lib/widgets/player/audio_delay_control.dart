import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import 'player_glass.dart';

/// Moves the sound so that it goes with the picture, in files where it does
/// not: dubs are often put together from different releases.
class AudioDelayControl extends StatelessWidget {
  /// In seconds. Above zero the sound is heard later.
  final double value;
  final ValueChanged<double> onChanged;

  const AudioDelayControl({
    super.key,
    required this.value,
    required this.onChanged,
  });

  static const _most = 5.0;
  static const _step = 0.05;

  void _set(double to) =>
      onChanged(((to / _step).round() * _step).clamp(-_most, _most));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget button(IconData icon, double by) => PlayerIconButton(
          size: context.rem(AppRem.target),
          iconSize: context.rem(AppRem.iconSm),
          icon: Icon(icon),
          tooltip: '${by > 0 ? '+' : ''}$by s',
          onPressed: () => _set(value + by),
        );
    const muted = TextStyle(
      color: PlayerTheme.inkMuted,
      fontSize: AppType.caption,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.playerAudioSync,
                style: const TextStyle(
                  color: PlayerTheme.ink,
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            button(Icons.remove_rounded, -_step),
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: context.rem(4)),
              child: Text(
                '${value > 0 ? '+' : ''}${value.toStringAsFixed(2)} s',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PlayerTheme.ink,
                  fontSize: AppType.small,
                ),
              ),
            ),
            button(Icons.add_rounded, _step),
          ],
        ),
        Slider(
          value: value.clamp(-_most, _most),
          min: -_most,
          max: _most,
          activeColor: PlayerTheme.accent,
          onChanged: _set,
        ),
        Text(l10n.playerAudioSyncHint, style: muted),
      ],
    );
  }
}
