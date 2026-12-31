/// A match, race or fight to come, as `scripts/partidos.py` lists it.
class LiveMatch {
  final String id;
  final DateTime start;

  /// Whether the hour is known, and not only the day.
  final bool isTimed;

  /// One of the guide's sports: 'futbol', 'motor'...
  final String sport;
  final String league;

  /// Both empty when it is not between two sides.
  final String home;
  final String away;
  final String event;

  const LiveMatch({
    required this.id,
    required this.start,
    this.isTimed = true,
    required this.sport,
    required this.league,
    this.home = '',
    this.away = '',
    this.event = '',
  });

  factory LiveMatch.fromRow(List row) {
    final isTimed = row[2] == 1;
    final utc = DateTime.fromMillisecondsSinceEpoch(
      (row[1] as num).toInt() * 60000,
      isUtc: true,
    );
    return LiveMatch(
      id: '${row[0]}',
      // A day without an hour is that day everywhere, not the evening before.
      start: isTimed
          ? utc.toLocal()
          : DateTime(utc.year, utc.month, utc.day),
      isTimed: isTimed,
      sport: '${row[3]}',
      league: '${row[4]}',
      home: '${row[5]}',
      away: '${row[6]}',
      event: '${row[7]}',
    );
  }

  String get title => home.isEmpty ? event : '$home – $away';

  /// About when it ends: the list does not say.
  DateTime get _end => !isTimed
      ? DateTime(start.year, start.month, start.day + 1)
      : start.add(Duration(minutes: sport == 'futbol' ? 120 : 180));

  bool isOverAt(DateTime time) => !time.isBefore(_end);
  bool isOnAt(DateTime time) =>
      isTimed && !time.isBefore(start) && !isOverAt(time);
}
