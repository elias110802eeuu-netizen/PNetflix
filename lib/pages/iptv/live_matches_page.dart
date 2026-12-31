import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/iptv/live_match.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/iptv/live_guide.dart';
import '../../services/iptv/live_matches.dart';
import '../../services/iptv/live_tv.dart';
import '../../services/theme/app_colors.dart';
import '../../widgets/common/glass_back_button.dart';
import '../../widgets/iptv/guide_chips.dart';
import '../../widgets/iptv/guide_tiles.dart';
import '../../widgets/iptv/match_tile.dart';
import 'iptv_channel_sheet.dart';

/// The matches of the next days, by day, with the free channel of each.
class LiveMatchesPage extends StatefulWidget {
  const LiveMatchesPage({super.key});

  @override
  State<LiveMatchesPage> createState() => _LiveMatchesPageState();
}

class _LiveMatchesPageState extends State<LiveMatchesPage> {
  final _controller = TextEditingController();
  String _sport = '';
  String _query = '';
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _load();
    // Matches start and end while the page is open.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _load() async {
    await Future.wait([LiveMatches.load(), LiveTv.load()]);
    await LiveGuide.ensureAll();
  }

  @override
  void dispose() {
    _clock.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leadingWidth: AppSpacing.pageInset(context) + context.rem(3),
        leading: Padding(
          padding: EdgeInsetsDirectional.only(
            start: AppSpacing.pageInset(context),
          ),
          child: const Center(child: GlassBackButton()),
        ),
        title: TextField(
          controller: _controller,
          style: TextStyle(color: AppColors.ink, fontSize: AppType.body),
          onChanged: (text) => setState(() => _query = text.trim()),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppColors.inkAlpha(0.08),
            hintText: context.l10n.matchesSearchHint,
            hintStyle: TextStyle(color: AppColors.inkSubtle),
            prefixIcon: Icon(Icons.search_rounded, color: AppColors.accent),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: context.l10n.commonClose,
                    icon: Icon(Icons.close_rounded, color: AppColors.inkSubtle),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _query = '');
                    },
                  ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(context.rem(0.875)),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          LiveMatches.matches,
          LiveMatches.failed,
          LiveTv.channels,
          LiveGuide.revision,
        ]),
        builder: (context, _) => _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final l10n = context.l10n;
    if (LiveMatches.matches.value.isEmpty) {
      if (LiveMatches.failed.value) {
        return _Note(l10n.matchesFailed, onRetry: _load);
      }
      if (LiveMatches.isLoading) {
        return Center(child: CircularProgressIndicator(color: AppColors.accent));
      }
      return _Note(l10n.matchesNone);
    }
    final now = DateTime.now();
    final onOffer = {for (final m in LiveMatches.find(at: now)) m.sport};
    final found = LiveMatches.find(sport: _sport, query: _query, at: now);
    return Column(
      children: [
        GuideChips([
          for (final sport in guideSports)
            if (sport.isEmpty || sport == _sport || onOffer.contains(sport))
              (
                sportLabel(l10n, sport),
                _sport == sport,
                () => setState(() => _sport = sport),
              ),
        ]),
        Expanded(
          child: found.isEmpty
              ? _Note(l10n.matchesNone)
              : ListView.builder(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppSpacing.pageInset(context),
                    vertical: context.rem(AppRem.sm),
                  ),
                  itemCount: found.length,
                  itemBuilder: (context, i) => _buildMatch(
                    context,
                    found[i],
                    i == 0 ? null : found[i - 1],
                  ),
                ),
        ),
      ],
    );
  }

  /// A match, under the name of its day when it is the first of it.
  Widget _buildMatch(BuildContext context, LiveMatch match, LiveMatch? above) {
    final tile = MatchTile(
      match: match,
      channels: LiveMatches.channelsOf(match),
      onPlay: (channel) => IptvChannelSheet.show(context, channel.asChannel),
    );
    if (above != null && DateUtils.isSameDay(above.start, match.start)) {
      return tile;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(vertical: context.rem(AppRem.sm)),
          child: Text(
            _dayName(context, match.start),
            style: TextStyle(
              color: AppColors.ink,
              fontSize: AppType.headline,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        tile,
      ],
    );
  }

  String _dayName(BuildContext context, DateTime day) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(day, now)) return context.l10n.matchesToday;
    if (DateUtils.isSameDay(day, DateTime(now.year, now.month, now.day + 1))) {
      return context.l10n.guideTomorrow;
    }
    return MaterialLocalizations.of(context).formatMediumDate(day);
  }
}

class _Note extends StatelessWidget {
  final String text;
  final VoidCallback? onRetry;

  const _Note(this.text, {this.onRetry});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppSpacing.pageInset(context)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.inkMuted),
            ),
            if (onRetry != null) ...[
              SizedBox(height: context.rem(AppRem.ms)),
              FilledButton(
                onPressed: onRetry,
                child: Text(context.l10n.commonTryAgain),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
