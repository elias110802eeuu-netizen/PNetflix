import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../models/iptv/live_channel.dart';
import '../../services/iptv/live_guide.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/navigation/adaptive_sheet.dart';
import '../common/focus_fill.dart';

/// The filters, in the order they are shown. Empty is "all".
const guideSports = [
  '', 'futbol', 'baloncesto', 'tenis', 'beisbol', 'americano', 'contacto', //
  'motor', 'cricket', 'golf', 'hockey', 'rugby', 'raqueta', 'voleibol',
  'ciclismo', 'extremo', 'billar', 'fuerza', 'esports',
];

String sportLabel(AppLocalizations l10n, String sport) => switch (sport) {
  'futbol' => l10n.sportFootball,
  'contacto' => l10n.sportCombat,
  'motor' => l10n.sportMotor,
  'tenis' => l10n.sportTennis,
  'raqueta' => l10n.sportRacket,
  'cricket' => l10n.sportCricket,
  'rugby' => l10n.sportRugby,
  'voleibol' => l10n.sportVolleyball,
  'ciclismo' => l10n.sportCycling,
  'esports' => l10n.sportEsports,
  'baloncesto' => l10n.sportBasketball,
  'americano' => l10n.sportAmerican,
  'beisbol' => l10n.sportBaseball,
  'golf' => l10n.sportGolf,
  'hockey' => l10n.sportHockey,
  'extremo' => l10n.sportExtreme,
  'billar' => l10n.sportBilliards,
  'fuerza' => l10n.sportStrength,
  _ => l10n.sportAll,
};

/// "18:30", with the day in front when it is not today.
String guideTime(BuildContext context, DateTime time) {
  final hour = TimeOfDay.fromDateTime(time).format(context);
  final now = DateTime.now();
  final days = DateTime(time.year, time.month, time.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inHours;
  if (days < 12) return hour;
  if (days < 36) return '${context.l10n.guideTomorrow}, $hour';
  return '${MaterialLocalizations.of(context).formatShortMonthDay(time)}, $hour';
}

class _Box extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;

  const _Box({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final radius = context.rem(AppRem.radiusMd);
    return Padding(
      padding: EdgeInsets.only(bottom: context.rem(AppRem.sm)),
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
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final LiveChannel channel;

  const _Logo(this.channel);

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final fallback = Icon(Icons.live_tv_rounded, color: AppColors.inkSubtle);
    return Container(
      width: context.rem(4),
      height: context.rem(3),
      padding: EdgeInsets.all(context.rem(AppRem.snug)),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(context.rem(AppRem.radiusSm)),
      ),
      child: channel.logo.isEmpty
          ? fallback
          : CachedNetworkImage(
              imageUrl: channel.logo,
              fit: BoxFit.contain,
              errorWidget: (_, _, _) => fallback,
            ),
    );
  }
}

TextStyle _title(BuildContext context) => TextStyle(
  color: AppColors.ink,
  fontSize: AppType.small,
  fontWeight: FontWeight.w700,
);

TextStyle _detail(BuildContext context) =>
    TextStyle(color: AppColors.inkMuted, fontSize: AppType.caption);

/// The channel's name, with what to expect of it.
class _ChannelLine extends StatelessWidget {
  final LiveChannel channel;

  const _ChannelLine(this.channel);

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final l10n = context.l10n;
    final notes = [
      countryFlag(channel.country),
      channel.name,
      if (channel.height >= 1080) 'Full HD' else if (channel.isHd) 'HD',
      if (channel.isLocalOnly)
        l10n.liveOnlyIn(countryName(l10n, channel.country))
      else if (channel.isUnsteady)
        l10n.liveUnsteady,
    ];
    return Text(
      notes.join('  ·  ').replaceFirst('  ·  ', ' '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _detail(context),
    );
  }
}

/// The flag of an ISO country code, which is its two letters in another part
/// of Unicode.
String countryFlag(String code) => code.length != 2
    ? ''
    : String.fromCharCodes(code.codeUnits.map((c) => c + 0x1F1E6 - 0x41));

String countryName(AppLocalizations l10n, String code) {
  final (en, es, pt) = switch (code) {
    'ES' => ('Spain', 'España', 'Espanha'),
    'MX' => ('Mexico', 'México', 'México'),
    'AR' => ('Argentina', 'Argentina', 'Argentina'),
    'CO' => ('Colombia', 'Colombia', 'Colômbia'),
    'CL' => ('Chile', 'Chile', 'Chile'),
    'PE' => ('Peru', 'Perú', 'Peru'),
    'VE' => ('Venezuela', 'Venezuela', 'Venezuela'),
    'EC' => ('Ecuador', 'Ecuador', 'Equador'),
    'DO' => ('Dominican Republic', 'Rep. Dominicana', 'Rep. Dominicana'),
    'PR' => ('Puerto Rico', 'Puerto Rico', 'Porto Rico'),
    'CU' => ('Cuba', 'Cuba', 'Cuba'),
    'GT' => ('Guatemala', 'Guatemala', 'Guatemala'),
    'HN' => ('Honduras', 'Honduras', 'Honduras'),
    'SV' => ('El Salvador', 'El Salvador', 'El Salvador'),
    'NI' => ('Nicaragua', 'Nicaragua', 'Nicarágua'),
    'CR' => ('Costa Rica', 'Costa Rica', 'Costa Rica'),
    'PA' => ('Panama', 'Panamá', 'Panamá'),
    'BO' => ('Bolivia', 'Bolivia', 'Bolívia'),
    'PY' => ('Paraguay', 'Paraguay', 'Paraguai'),
    'UY' => ('Uruguay', 'Uruguay', 'Uruguai'),
    'US' => ('United States', 'Estados Unidos', 'Estados Unidos'),
    'GB' => ('United Kingdom', 'Reino Unido', 'Reino Unido'),
    'CA' => ('Canada', 'Canadá', 'Canadá'),
    'IE' => ('Ireland', 'Irlanda', 'Irlanda'),
    'AU' => ('Australia', 'Australia', 'Austrália'),
    'PT' => ('Portugal', 'Portugal', 'Portugal'),
    'BR' => ('Brazil', 'Brasil', 'Brasil'),
    'FR' => ('France', 'Francia', 'França'),
    'BE' => ('Belgium', 'Bélgica', 'Bélgica'),
    'CH' => ('Switzerland', 'Suiza', 'Suíça'),
    'IT' => ('Italy', 'Italia', 'Itália'),
    'DE' => ('Germany', 'Alemania', 'Alemanha'),
    'AT' => ('Austria', 'Austria', 'Áustria'),
    'NL' => ('Netherlands', 'Países Bajos', 'Países Baixos'),
    _ => (code, code, code),
  };
  if (l10n.localeName.startsWith('es')) return es;
  if (l10n.localeName.startsWith('pt')) return pt;
  return en;
}

/// The themes, in the order they are shown, with their picture.
const liveThemes = {
  'deportes': Icons.sports_soccer_rounded,
  'noticias': Icons.newspaper_rounded,
  'general': Icons.tv_rounded,
  'cine': Icons.movie_rounded,
  'series': Icons.live_tv_rounded,
  'animacion': Icons.animation_rounded,
  'infantil': Icons.child_care_rounded,
  LiveChannel.nonStop: Icons.all_inclusive_rounded,
  'musica': Icons.music_note_rounded,
  'documentales': Icons.public_rounded,
  'entretenimiento': Icons.theater_comedy_rounded,
  'religion': Icons.church_rounded,
};

String themeLabel(AppLocalizations l10n, String theme) => switch (theme) {
  'deportes' => l10n.themeSports,
  'noticias' => l10n.themeNews,
  'cine' => l10n.themeMovies,
  'series' => l10n.themeSeries,
  'animacion' => l10n.themeCartoons,
  'infantil' => l10n.themeKids,
  LiveChannel.nonStop => l10n.themeNonStop,
  'musica' => l10n.themeMusic,
  'documentales' => l10n.themeDocumentaries,
  'entretenimiento' => l10n.themeEntertainment,
  'religion' => l10n.themeReligion,
  _ => l10n.themeGeneral,
};

/// "NOW", in the red of a live broadcast.
class GuideOnAir extends StatelessWidget {
  const GuideOnAir({super.key});

  @override
  Widget build(BuildContext context) => Text(
    context.l10n.guideNow.toUpperCase(),
    style: const TextStyle(
      color: Color(0xFFEF4444),
      fontSize: AppType.tiny,
      fontWeight: FontWeight.w800,
    ),
  );
}

/// A channel: what is on, how far in, and what comes next.
class GuideChannelTile extends StatelessWidget {
  final LiveChannel channel;
  final List<GuideProgram> schedule;

  /// The programme that put the channel in a filtered list, when it is not
  /// the one on air.
  final GuideProgram? highlight;
  final VoidCallback onPlay;

  const GuideChannelTile({
    super.key,
    required this.channel,
    required this.schedule,
    required this.onPlay,
    this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final time = DateTime.now();
    final now = schedule.where((p) => p.isOnAt(time)).firstOrNull;
    final next =
        highlight != null && highlight != now
        ? highlight
        : schedule.where((p) => p.start.isAfter(time)).firstOrNull;
    return _Box(
      onTap: onPlay,
      child: Row(
        children: [
          _Logo(channel),
          SizedBox(width: context.rem(AppRem.ms)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ChannelLine(channel),
                if (now != null) ...[
                  Text(
                    now.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _title(context),
                  ),
                  SizedBox(height: context.rem(AppRem.xs)),
                  LinearProgressIndicator(
                    value: now.progressAt(time),
                    minHeight: 3, // px: a hairline, not a layout size
                    backgroundColor: AppColors.inkAlpha(0.1),
                    color: AppColors.accent,
                  ),
                ],
                if (next != null) ...[
                  SizedBox(height: context.rem(AppRem.xs)),
                  Text(
                    '${guideTime(context, next.start)} · ${next.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _detail(context),
                  ),
                ],
              ],
            ),
          ),
          if (schedule.isNotEmpty)
            IconButton(
              tooltip: context.l10n.guideSchedule,
              icon: Icon(Icons.event_note_rounded, color: AppColors.inkMuted),
              onPressed: () => showGuideSchedule(context, channel, onPlay),
            ),
        ],
      ),
    );
  }
}

/// The programmes that answer a search, as a sliver.
class GuideResults extends StatelessWidget {
  final String query;
  final void Function(LiveChannel channel) onPlay;

  /// Whether to say so when there is nothing.
  final bool showsEmpty;

  const GuideResults({
    super.key,
    required this.query,
    required this.onPlay,
    this.showsEmpty = false,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final (:items, :exact) = LiveGuide.search(query);
    final now = DateTime.now();
    final note = items.isEmpty
        ? (showsEmpty ? context.l10n.guideNothing : null)
        : (exact ? null : context.l10n.guidePartial);
    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.pageInset(context),
        vertical: context.rem(AppRem.sm),
      ),
      sliver: SliverList.list(
        children: [
          if (note != null)
            Padding(
              padding: EdgeInsets.only(bottom: context.rem(AppRem.ms)),
              child: Text(note, style: _detail(context)),
            ),
          for (final (program, channel) in items)
            _Box(
              onTap: program.isOnAt(now)
                  ? () => onPlay(channel)
                  : () => showGuideSchedule(
                      context,
                      channel,
                      () => onPlay(channel),
                    ),
              child: Row(
                children: [
                  _Logo(channel),
                  SizedBox(width: context.rem(AppRem.ms)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (program.isOnAt(now))
                          const GuideOnAir()
                        else
                          Text(
                            guideTime(context, program.start),
                            style: _detail(context),
                          ),
                        Text(
                          program.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: _title(context),
                        ),
                        _ChannelLine(channel),
                      ],
                    ),
                  ),
                  if (program.isOnAt(now))
                    Icon(Icons.play_arrow_rounded, color: AppColors.accent),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The channel's whole running order, like a TV listing.
Future<void> showGuideSchedule(
  BuildContext context,
  LiveChannel channel,
  VoidCallback onPlay,
) {
  final schedule = LiveGuide.scheduleOf(channel);
  return showAdaptiveSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    builder: (sheet) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(sheet).height * 0.75,
        child: ListView(
          padding: EdgeInsets.all(sheet.rem(AppRem.md)),
          children: [
            Text(
              channel.name,
              style: TextStyle(
                color: AppColors.ink,
                fontSize: AppType.headline,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: sheet.rem(AppRem.ms)),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(sheet);
                onPlay();
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(sheet.l10n.guideWatch),
            ),
            SizedBox(height: sheet.rem(AppRem.ms)),
            for (final program in schedule)
              Padding(
                padding: EdgeInsets.symmetric(vertical: sheet.rem(AppRem.sm)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (program.isOnAt(DateTime.now()))
                      const GuideOnAir()
                    else
                      Text(
                        guideTime(sheet, program.start),
                        style: _detail(sheet),
                      ),
                    Text(program.title, style: _title(sheet)),
                    if (program.description.isNotEmpty &&
                        program.description != program.title)
                      Text(
                        program.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: _detail(sheet),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
