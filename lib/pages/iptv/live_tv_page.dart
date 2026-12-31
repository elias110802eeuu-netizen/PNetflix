import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/iptv/live_channel.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/iptv/custom_channels_service.dart';
import '../../services/iptv/favorite_channels_service.dart';
import '../../services/iptv/hardcoded_channels.dart';
import '../../services/iptv/iptv_controller.dart';
import '../../services/iptv/live_guide.dart';
import '../../services/iptv/live_tv.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../widgets/common/browse_row_view.dart';
import '../../widgets/common/focus_fill.dart';
import '../../widgets/common/header_pill_style.dart';
import '../../widgets/iptv/guide_tiles.dart';
import '../../widgets/iptv/iptv_channel_card.dart';
import '../../widgets/iptv/iptv_slider_section.dart' show IptvCardSizing;
import 'iptv_channel_sheet.dart';
import 'iptv_multiview_page.dart';
import 'iptv_sources_page.dart';
import 'live_channels_page.dart';
import 'live_matches_page.dart';

/// Live TV, like a television: by theme and by country, with what is on now.
class LiveTvPage extends StatefulWidget {
  const LiveTvPage({super.key});

  @override
  State<LiveTvPage> createState() => _LiveTvPageState();
}

class _LiveTvPageState extends State<LiveTvPage> {
  /// Enough to choose from without leaving; "See all" has the rest.
  static const _perRow = 20;

  @override
  void initState() {
    super.initState();
    IptvController.instance.init();
    LiveTv.load();
  }

  void _open({String theme = '', String country = ''}) => pushPage(
    context,
    LiveChannelsPage(theme: theme, country: country),
  );

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          LiveTv.channels,
          LiveTv.failed,
          LiveGuide.revision,
          FavoriteChannelsService.items,
          CustomChannelsService.items,
        ]),
        builder: (context, _) => LiveTv.channels.value.isEmpty
            ? const LiveTvWaiting()
            : RefreshIndicator(
                onRefresh: LiveTv.load,
                child: _buildRows(context),
              ),
      ),
    );
  }

  Widget _buildRows(BuildContext context) {
    final l10n = context.l10n;
    final all = LiveTv.channels.value;
    final byTheme = <String, List<LiveChannel>>{};
    final countries = <String, int>{};
    for (final c in all) {
      (byTheme[c.theme] ??= []).add(c);
      if (c.isNonStop) (byTheme[LiveChannel.nonStop] ??= []).add(c);
      countries.update(c.country, (n) => n + 1, ifAbsent: () => 1);
    }
    // The guides of what these rows show.
    LiveGuide.ensure({
      for (final list in byTheme.values)
        for (final c in list.take(_perRow)) c.country,
    });

    return ListView(
      padding: EdgeInsets.only(bottom: context.rem(AppRem.xl)),
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.pageInset(context),
            vertical: context.rem(AppRem.sm),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.liveCount(all.length, countries.length),
                  style: TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppType.small,
                  ),
                ),
              ),
              HeaderPillIconButton(
                icon: Icons.settings_input_antenna_rounded,
                tooltip: l10n.iptvManagePortals,
                onTap: () => pushPage(context, const IptvSourcesPage()),
              ),
              SizedBox(width: context.rem(AppRem.sm)),
              HeaderPillIconButton(
                icon: Icons.grid_view_rounded,
                tooltip: l10n.iptvMultiViewTooltip,
                onTap: () => pushPage(context, const IptvMultiViewPage()),
              ),
            ],
          ),
        ),
        _Tiles([
          (
            Icon(Icons.event_rounded, color: AppColors.accent),
            l10n.matchesTitle,
            () => pushPage(context, const LiveMatchesPage()),
          ),
          for (final MapEntry(key: theme, value: icon) in liveThemes.entries)
            if (byTheme.containsKey(theme))
              (
                Icon(icon, color: AppColors.accent),
                themeLabel(l10n, theme),
                () => _open(theme: theme),
              ),
        ]),
        if (FavoriteChannelsService.resolvedChannels case final liked
            when liked.isNotEmpty)
          _row(l10n.libraryShelfLiked, liked),
        if (CustomChannelsService.items.value case final mine
            when mine.isNotEmpty)
          _row(l10n.iptvYourChannels, mine),
        for (final theme in liveThemes.keys)
          if (byTheme[theme] case final list?)
            _row(
              themeLabel(l10n, theme),
              [for (final c in list.take(_perRow)) c.asChannel],
              onSeeAll: () => _open(theme: theme),
            ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.pageInset(context),
            context.rem(AppRem.lg),
            AppSpacing.pageInset(context),
            context.rem(AppRem.sm),
          ),
          child: Text(
            l10n.liveByCountry,
            style: TextStyle(
              color: AppColors.ink,
              fontSize: AppType.headline,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        _Tiles([
          for (final MapEntry(key: country, value: count) in countries.entries)
            (
              Text(
                countryFlag(country),
                style: const TextStyle(fontSize: AppType.heading),
              ),
              '${countryName(l10n, country)} ($count)',
              () => _open(country: country),
            ),
        ]),
      ],
    );
  }

  Widget _row(
    String title,
    List<HardcodedChannel> channels, {
    VoidCallback? onSeeAll,
  }) => BrowseRowView<HardcodedChannel>(
    title: title,
    items: channels,
    onSeeAll: onSeeAll,
    sizingOf: (width, scale) =>
        IptvCardSizing.fromWidth(width, scale: scale).toRowSizing(),
    itemBuilder: (context, channel) => IptvChannelCard(
      channel: channel,
      onTap: () => IptvChannelSheet.show(context, channel),
    ),
  );
}

/// Shortcuts, as many to a line as fit.
class _Tiles extends StatelessWidget {
  final List<(Widget, String, VoidCallback)> tiles;

  const _Tiles(this.tiles);

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final radius = context.rem(AppRem.radiusMd);
    final gap = context.rem(AppRem.sm);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.pageInset(context)),
      child: LayoutBuilder(
        builder: (context, box) {
          final perLine = (box.maxWidth / context.rem(11)).floor().clamp(1, 8);
          final width = (box.maxWidth - gap * (perLine - 1)) / perLine;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final (picture, label, onTap) in tiles)
                SizedBox(
                  width: width,
                  child: Material(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(radius),
                    child: FocusFill(
                      radius: radius,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(radius),
                        onTap: onTap,
                        child: Padding(
                          padding: EdgeInsets.all(context.rem(AppRem.ms)),
                          child: Row(
                            children: [
                              picture,
                              SizedBox(width: gap),
                              Expanded(
                                child: Text(
                                  label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppColors.ink,
                                    fontSize: AppType.small,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
