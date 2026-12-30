import 'package:flutter/painting.dart';

import '../../services/iptv/hardcoded_channels.dart';
import 'iptv_models.dart';

/// A channel that broadcasts free, as `scripts/canales.py` lists it.
class LiveChannel {
  static const _prefix = 'live:';

  final String id;
  final String name;
  final String logo;

  /// ISO code, and the language it mostly speaks.
  final String country;
  final String language;

  /// 'deportes', 'noticias', 'cine'... and for a sports channel, which sport.
  final String theme;
  final String sport;

  /// Lines of picture, and how often out of a hundred it has answered.
  final int height;
  final int steady;

  /// Shows one programme round the clock.
  final bool isNonStop;

  /// Only plays inside its country.
  final bool isLocalOnly;

  /// Where it broadcasts, best first. The player goes down the list.
  final List<String> urls;

  const LiveChannel({
    required this.id,
    required this.name,
    this.logo = '',
    this.country = '',
    this.language = '',
    this.theme = 'general',
    this.sport = '',
    this.height = 0,
    this.steady = 100,
    this.isLocalOnly = false,
    this.isNonStop = false,
    required this.urls,
  });

  factory LiveChannel.fromRow(List row) => LiveChannel(
    id: '${row[0]}',
    name: '${row[1]}',
    logo: '${row[2]}',
    country: '${row[3]}',
    language: '${row[4]}',
    theme: '${row[5]}',
    sport: '${row[6]}',
    height: (row[7] as num).toInt(),
    steady: (row[8] as num).toInt(),
    isLocalOnly: row[9] == 1,
    urls: (row[10] as List).cast<String>(),
    isNonStop: row.length > 11 && row[11] == 1,
  );

  bool get isHd => height >= 720;

  /// Whether it belongs in [section]: a theme, or [nonStop], which cuts across
  /// them.
  bool isIn(String section) =>
      section == nonStop ? isNonStop : theme == section;

  static const nonStop = '24/7';
  bool get isUnsteady => steady < 80 && !isLocalOnly;

  static bool isLive(HardcodedChannel channel) =>
      channel.id.startsWith(_prefix);
  static String idOf(String channelId) => channelId.startsWith(_prefix)
      ? channelId.substring(_prefix.length)
      : channelId;

  /// As the player, the cards and the favorites know a channel.
  HardcodedChannel get asChannel => HardcodedChannel(
    id: '$_prefix$id',
    name: name,
    short: name.isEmpty ? 'TV' : name.substring(0, name.length < 3 ? name.length : 3).toUpperCase(),
    category: country,
    keywords: [name],
    gradient: const [Color(0xFF1E293B), Color(0xFF0F172A)],
    iconUrl: logo.isEmpty ? null : logo,
  );

  /// One per address, all under the same id: they are the same channel.
  List<ChannelHit> get hits => [
    for (final url in urls)
      ChannelHit(
        portal: VerifiedPortal(
          portal: IptvPortal(
            url: url,
            username: '',
            password: '',
            source: 'M3U',
          ),
          name: name,
          expiry: '',
          maxConnections: '1',
          activeConnections: '0',
        ),
        stream: IptvStream(
          streamId: id,
          name: name,
          icon: logo,
          categoryId: theme,
          containerExt: 'm3u8',
          kind: 'live',
        ),
        streamUrl: url,
      ),
  ];
}

/// One programme in a channel's running order.
class GuideProgram {
  final DateTime start;
  final DateTime stop;
  final String title;
  final String description;

  /// What it is about ('futbol', 'motor'...), whatever channel it is on.
  final String sport;

  const GuideProgram({
    required this.start,
    required this.stop,
    required this.title,
    this.description = '',
    this.sport = '',
  });

  bool isOnAt(DateTime time) => !time.isBefore(start) && time.isBefore(stop);

  double progressAt(DateTime time) =>
      (time.difference(start).inSeconds / stop.difference(start).inSeconds)
          .clamp(0.0, 1.0);
}
