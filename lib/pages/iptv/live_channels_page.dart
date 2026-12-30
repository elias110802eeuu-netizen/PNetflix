import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/iptv/live_channel.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/iptv/live_guide.dart';
import '../../services/iptv/live_tv.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/search/relevance_scorer.dart';
import '../../widgets/common/focus_fill.dart';
import '../../widgets/common/glass_back_button.dart';
import '../../widgets/iptv/guide_tiles.dart';
import 'iptv_channel_sheet.dart';

/// Channels in a list, like a TV guide: what is on, what is next, and filters
/// by theme, sport, country and quality. Typing searches programmes too.
class LiveChannelsPage extends StatefulWidget {
  final String theme;
  final String country;

  /// Opened from the magnifier: the keyboard is up, over everything there is.
  final bool isSearch;

  const LiveChannelsPage({
    super.key,
    this.theme = '',
    this.country = '',
    this.isSearch = false,
  });

  @override
  State<LiveChannelsPage> createState() => _LiveChannelsPageState();
}

enum _Quality { any, hd, normal }

class _LiveChannelsPageState extends State<LiveChannelsPage> {
  final _controller = TextEditingController();
  late String _theme = widget.theme;
  late String _country = widget.country;
  String _sport = '';

  /// Within the round-the-clock channels, what kind.
  String _kind = '';
  _Quality _quality = _Quality.any;
  String _query = '';
  Timer? _typing;
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    LiveTv.load();
    if (widget.isSearch) LiveGuide.ensureAll();
    // Programmes end while the page is open.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _typing?.cancel();
    _clock.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onTyped(String text) {
    LiveGuide.ensureAll();
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _query = text.trim());
    });
  }

  void _play(LiveChannel channel) =>
      IptvChannelSheet.show(context, channel.asChannel);

  bool _passes(LiveChannel c, {bool theme = true, bool country = true}) =>
      (!theme || _theme.isEmpty || c.isIn(_theme)) &&
      (!theme || _kind.isEmpty || c.theme == _kind) &&
      (!country || _country.isEmpty || c.country == _country) &&
      switch (_quality) {
        _Quality.any => true,
        _Quality.hd => c.isHd,
        _Quality.normal => !c.isHd,
      };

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
          autofocus: widget.isSearch,
          style: TextStyle(color: AppColors.ink, fontSize: AppType.body),
          onChanged: _onTyped,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppColors.inkAlpha(0.08),
            hintText: context.l10n.guideSearchHint,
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
          LiveTv.channels,
          LiveTv.failed,
          LiveGuide.revision,
        ]),
        builder: (context, _) {
          if (LiveTv.channels.value.isEmpty) return const LiveTvWaiting();
          return Column(
            children: [
              if (_query.isEmpty) ..._buildFilters(context),
              Expanded(
                child: _query.isEmpty
                    ? _buildList(context)
                    : _buildFound(context),
              ),
            ],
          );
        },
      ),
    );
  }

  // ── Filters ───────────────────────────────────────────────────────────

  List<Widget> _buildFilters(BuildContext context) {
    final l10n = context.l10n;
    final all = LiveTv.channels.value;
    final themes = {
      for (final c in all)
        if (_passes(c, theme: false)) ...[
          c.theme,
          if (c.isNonStop) LiveChannel.nonStop,
        ],
    };
    final countries = {
      for (final c in all)
        if (_passes(c, country: false)) c.country,
    };
    return [
      _ChipRow([
        (l10n.sportAll, _theme.isEmpty, () => _setTheme('')),
        for (final theme in liveThemes.keys)
          if (themes.contains(theme) || _theme == theme)
            (themeLabel(l10n, theme), _theme == theme, () => _setTheme(theme)),
      ]),
      if (_theme == 'deportes')
        _ChipRow([
          for (final sport in guideSports)
            if (sport.isEmpty ||
                sport == _sport ||
                _sportsOnOffer.contains(sport))
              (
                sportLabel(l10n, sport),
                _sport == sport,
                () => setState(() => _sport = sport),
              ),
        ]),
      if (_theme == LiveChannel.nonStop)
        _ChipRow([
          for (final kind in ['', ...liveThemes.keys])
            if (kind.isEmpty || all.any((c) => c.isNonStop && c.theme == kind))
              (
                kind.isEmpty ? l10n.sportAll : themeLabel(l10n, kind),
                _kind == kind,
                () => setState(() => _kind = kind),
              ),
        ]),
      _ChipRow([
        (
          'HD',
          _quality == _Quality.hd,
          () => setState(
            () =>
                _quality = _quality == _Quality.hd ? _Quality.any : _Quality.hd,
          ),
        ),
        (
          l10n.liveNormalQuality,
          _quality == _Quality.normal,
          () => setState(
            () => _quality = _quality == _Quality.normal
                ? _Quality.any
                : _Quality.normal,
          ),
        ),
        for (final country in {if (_country.isNotEmpty) _country, ...countries})
          (
            '${countryFlag(country)} ${countryName(l10n, country)}',
            _country == country,
            () => setState(() => _country = _country == country ? '' : country),
          ),
      ]),
    ];
  }

  /// The sports there is a channel or a programme of.
  Set<String> get _sportsOnOffer => {
    for (final c in LiveTv.channels.value)
      if (c.theme == 'deportes' && _passes(c, theme: false)) ...[
        c.sport,
        for (final p in LiveGuide.scheduleOf(c)) p.sport,
      ],
  };

  void _setTheme(String theme) => setState(() {
    _theme = theme;
    _sport = '';
    _kind = '';
  });

  // ── The list ──────────────────────────────────────────────────────────

  Widget _buildList(BuildContext context) {
    final now = DateTime.now();
    var shown = <(LiveChannel, GuideProgram?)>[
      for (final c in LiveTv.channels.value)
        if (_passes(c)) (c, null),
    ];
    if (_theme == 'deportes' && _sport.isNotEmpty) {
      LiveGuide.ensure({for (final (c, _) in shown) c.country});
      shown = _ofSport(now);
    }
    if (shown.isEmpty) {
      return Center(
        child: Text(
          context.l10n.iptvNoChannelsMatch,
          style: TextStyle(color: AppColors.inkSubtle),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.pageInset(context),
        vertical: context.rem(AppRem.sm),
      ),
      itemCount: shown.length,
      itemBuilder: (context, i) => _tile(shown[i].$1, shown[i].$2),
    );
  }

  /// Channels of the chosen sport, and any other showing it: what is on now
  /// first, then by the time it starts, then the channels with nothing known.
  List<(LiveChannel, GuideProgram?)> _ofSport(DateTime now) {
    final found = <(LiveChannel, GuideProgram?)>[];
    for (final c in LiveTv.channels.value) {
      if (!_passes(c, theme: false)) continue;
      GuideProgram? match;
      for (final p in LiveGuide.scheduleOf(c, at: now)) {
        if (LiveGuide.sportOf(p, c) == _sport) {
          match = p;
          break;
        }
      }
      if (match != null || c.sport == _sport) found.add((c, match));
    }
    int rank(GuideProgram? p) => p == null
        ? 1 << 60
        : p.isOnAt(now)
        ? 0
        : p.start.millisecondsSinceEpoch;
    final order = {for (final (i, f) in found.indexed) f.$1.id: i};
    return found..sort((a, b) {
      final by = rank(a.$2).compareTo(rank(b.$2));
      return by != 0 ? by : order[a.$1.id]!.compareTo(order[b.$1.id]!);
    });
  }

  Widget _tile(LiveChannel channel, GuideProgram? highlight) {
    // Asked for as it scrolls into view, one file for the whole country.
    LiveGuide.ensure([channel.country]);
    return GuideChannelTile(
      channel: channel,
      schedule: LiveGuide.scheduleOf(channel),
      highlight: highlight,
      onPlay: () => _play(channel),
    );
  }

  // ── Search ────────────────────────────────────────────────────────────

  Widget _buildFound(BuildContext context) {
    final asked = RelevanceScorer.normalize(_query);
    final named = asked.isEmpty
        ? const <LiveChannel>[]
        : [
            for (final c in LiveTv.channels.value)
              if (RelevanceScorer.normalize(c.name).contains(asked)) c,
          ];
    return CustomScrollView(
      slivers: [
        if (named.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.pageInset(context),
            ),
            sliver: SliverList.builder(
              // The rest of a long list of names would bury the programmes.
              itemCount: named.length > 6 ? 6 : named.length,
              itemBuilder: (context, i) => _tile(named[i], null),
            ),
          ),
        GuideResults(query: _query, onPlay: _play, showsEmpty: named.isEmpty),
      ],
    );
  }
}

/// While the list comes, or when it did not.
class LiveTvWaiting extends StatelessWidget {
  const LiveTvWaiting({super.key});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    if (!LiveTv.failed.value) {
      return Center(child: CircularProgressIndicator(color: AppColors.accent));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.l10n.liveListFailed,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.inkMuted),
          ),
          SizedBox(height: context.rem(AppRem.ms)),
          FilledButton(
            onPressed: LiveTv.load,
            child: Text(context.l10n.commonTryAgain),
          ),
        ],
      ),
    );
  }
}

class _ChipRow extends StatefulWidget {
  final List<(String, bool, VoidCallback)> chips;

  const _ChipRow(this.chips);

  @override
  State<_ChipRow> createState() => _ChipRowState();
}

class _ChipRowState extends State<_ChipRow> {
  /// On the last chosen chip, to bring it into view: a page opened on
  /// "Cartoons" showed a row where nothing seemed chosen.
  final _chosen = GlobalKey();

  String get _label =>
      widget.chips.where((c) => c.$2).map((c) => c.$1).lastOrNull ?? '';

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_ChipRow old) {
    super.didUpdateWidget(old);
    final before = old.chips.where((c) => c.$2).map((c) => c.$1).lastOrNull;
    if ((before ?? '') != _label) _reveal();
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _chosen.currentContext;
    if (chip != null && mounted) Scrollable.ensureVisible(chip, alignment: 0.5);
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final radius = context.rem(1.25);
    return SizedBox(
      height: AppSpacing.textScaledHeight(context, 46),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.pageInset(context),
          vertical: context.rem(AppRem.xs),
        ),
        child: Row(
          children: [
            for (final chip in widget.chips) _buildChip(context, chip, radius),
          ],
        ),
      ),
    );
  }

  Widget _buildChip(
    BuildContext context,
    (String, bool, VoidCallback) chip,
    double radius,
  ) {
    final (label, isSelected, onTap) = chip;
    return Padding(
      key: isSelected && label == _label ? _chosen : null,
      padding: EdgeInsetsDirectional.only(end: context.rem(AppRem.sm)),
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          color: isSelected ? AppColors.accent : AppColors.inkAlpha(0.06),
          borderRadius: BorderRadius.circular(radius),
          child: FocusFill(
            radius: radius,
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: context.rem(0.875)),
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isSelected
                          ? AppColors.onAccent
                          : AppColors.inkMuted,
                      fontSize: AppType.captionPlus,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
