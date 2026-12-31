import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/iptv/live_channel.dart';
import '../../models/iptv/live_match.dart';
import '../../services/app_units.dart';
import '../../services/iptv/live_matches.dart';
import '../../services/theme/app_colors.dart';
import 'guide_tiles.dart';

/// A match: when, who plays, and where to watch it.
class MatchTile extends StatelessWidget {
  /// More would bury the next match.
  static const _maxChannels = 3;

  final LiveMatch match;
  final List<LiveChannel> channels;
  final void Function(LiveChannel channel) onPlay;

  const MatchTile({
    super.key,
    required this.match,
    required this.channels,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final l10n = context.l10n;
    final now = DateTime.now();
    final isOn = match.isOnAt(now);
    final detail = TextStyle(
      color: AppColors.inkMuted,
      fontSize: AppType.caption,
    );
    final hour = match.isTimed
        ? TimeOfDay.fromDateTime(match.start).format(context)
        : l10n.matchesNoHour;
    return Padding(
      padding: EdgeInsets.only(bottom: context.rem(AppRem.sm)),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(context.rem(AppRem.radiusMd)),
        child: Padding(
          padding: EdgeInsets.all(context.rem(AppRem.ms)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('$hour  ·  ${match.league}', style: detail),
                  ),
                  if (isOn) const GuideOnAir(),
                ],
              ),
              SizedBox(height: context.rem(AppRem.xs)),
              Text(
                match.title,
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: context.rem(AppRem.xs)),
              if (channels.isEmpty)
                Text(
                  match.start.difference(now) < LiveMatches.guideReach
                      ? l10n.matchesNoFree
                      : l10n.matchesChannelLater,
                  style: detail,
                ),
              for (final channel in channels.take(_maxChannels))
                TextButton.icon(
                  onPressed: () => onPlay(channel),
                  icon: Icon(
                    isOn ? Icons.play_arrow_rounded : Icons.live_tv_rounded,
                  ),
                  label: Text(_label(context, channel, isOn: isOn)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _label(BuildContext context, LiveChannel c, {required bool isOn}) {
    final l10n = context.l10n;
    final name = '${countryFlag(c.country)} ${c.name}';
    return [
      isOn ? l10n.matchesWatchOn(name) : l10n.matchesWillBeOn(name),
      if (c.isLocalOnly) l10n.liveOnlyIn(countryName(l10n, c.country)),
    ].join('  ·  ');
  }
}
