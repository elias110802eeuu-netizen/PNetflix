/// Advanced relevance scoring utility for search results.
class RelevanceScorer {
  /// Calculate a numeric relevance score for a [title] given a search [query].
  /// Higher score means higher relevance.
  static double score({required String title, required String query}) {
    final cleanTitle = normalize(title);
    final cleanQuery = normalize(query);

    if (cleanTitle.isEmpty || cleanQuery.isEmpty) return 0.0;

    final strippedTitle = _stripArticles(cleanTitle);
    final strippedQuery = _stripArticles(cleanQuery);

    // 1. Exact Match (with or without leading "the/a/an")
    if (cleanTitle == cleanQuery || strippedTitle == strippedQuery) {
      // Above anything a longer title can add up to, or "Shrek 2" would beat
      // "Shrek" for "shrek".
      return 20000.0;
    }

    double totalScore = 0.0;

    // 2. Direct Substring Match of FULL QUERY (e.g. "vampire diaries" inside title)
    if (cleanTitle.contains(cleanQuery) || strippedTitle.contains(strippedQuery)) {
      totalScore += 5000.0;
    }

    // 3. Prefix Match of FULL QUERY
    if (cleanTitle.startsWith(cleanQuery) || strippedTitle.startsWith(strippedQuery)) {
      totalScore += 3000.0;
    }

    // 4. Word Token Matching
    final queryTokens = cleanQuery.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final titleTokens = cleanTitle.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toSet();

    if (queryTokens.isNotEmpty) {
      int matchedCount = 0;

      for (int i = 0; i < queryTokens.length; i++) {
        final qToken = queryTokens[i];
        if (titleTokens.contains(qToken)) {
          matchedCount++;
        } else {
          // Substring token match
          final isPartialMatch = titleTokens.any((t) => t.contains(qToken) || qToken.contains(t));
          if (isPartialMatch) {
            matchedCount++;
          }
        }
      }

      final tokenMatchRatio = matchedCount / queryTokens.length;

      // CRITICAL: If multi-word query and NOT all query tokens matched, severely cap score
      if (queryTokens.length > 1 && tokenMatchRatio < 1.0) {
        totalScore = (totalScore + (tokenMatchRatio * 200.0)) * 0.1;
      } else {
        totalScore += tokenMatchRatio * 1000.0;
        if (tokenMatchRatio == 1.0) {
          totalScore += 2000.0; // Huge bonus when ALL search terms exist in title
        }
      }
    }

    return totalScore;
  }

  static String _stripArticles(String s) {
    return s.replaceAll(RegExp(r'^(?:the|a|an)\s+', caseSensitive: false), '').trim();
  }

  /// Lowercased, without accents or punctuation, single-spaced.
  ///
  /// Letters of every script stay: `\w` is ASCII only in Dart, so matching on
  /// it turned "Metrópolis" into "metrpolis" and a Japanese title into nothing.
  static String normalize(String input) => String.fromCharCodes(
        input.toLowerCase().runes.map((r) => _folded[r] ?? r),
      )
          .replaceAll(_combiningMarks, '')
          .replaceAll(_punctuation, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  static final _combiningMarks = RegExp(r'[\u0300-\u036f]');
  static final _punctuation = RegExp(r'[^\p{L}\p{N}\p{M}_\s]', unicode: true);

  static final Map<int, int> _folded = {
    for (final MapEntry(key: base, value: accented) in const {
      'a': 'áàâäãåā',
      'c': 'çćč',
      'e': 'éèêëēę',
      'i': 'íìîïī',
      'n': 'ñń',
      'o': 'óòôöõøō',
      's': 'śš',
      'u': 'úùûüū',
      'y': 'ýÿ',
      'z': 'źżž',
    }.entries)
      for (final rune in accented.runes) rune: base.codeUnitAt(0),
  };

  /// [items] as a search should list them, given the order the addon sent.
  ///
  /// The addon's first answer stays first. It matches titles in every
  /// language and we only see one of them: for "El padrino" it answers *The
  /// Godfather*, which shares no word with the query, so ranking by the
  /// visible title buried the very film that was asked for. The best exact
  /// title follows, for addons whose own order is poor, then the rest as sent:
  /// a name can be shared by a dozen films, most of them forgotten.
  static List<T> rank<T>(
    List<T> items, {
    required String query,
    required String Function(T) titleOf,
  }) {
    if (items.length < 3) return items;
    // Compared, not scored: a longer title that starts with the query scores
    // above an exact one.
    // Without spaces: *Spider-Man* is typed "spider man" as often as
    // "spiderman".
    String bare(String s) => _stripArticles(normalize(s)).replaceAll(' ', '');
    final wanted = bare(query);
    bool isExact(T item) => bare(titleOf(item)) == wanted;
    final rest = items.skip(1);
    final exact = rest.where(isExact).take(1).toList();
    return [
      items.first,
      ...exact,
      ...rest.where((item) => exact.isEmpty || !identical(item, exact.first)),
    ];
  }
}
