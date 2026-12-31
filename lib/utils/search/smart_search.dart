import '../../models/movie/movie.dart';
import '../../models/movie/movie_detail.dart';
import '../../models/movie/movie_year.dart';
import 'relevance_scorer.dart';

/// A search that understands sagas, on top of a catalog that understands
/// languages.
///
/// The catalog already finds *The Hunger Games* from "los juegos del hambre",
/// or from a misspelling of it. What it does not do is know that a number is
/// a place in a saga, or bring the whole saga when asked for one part of it.
/// So the query is also asked without its number, and once more by the name
/// the saga turned out to have, and the answers are put in order here.
abstract final class SmartSearch {
  /// How many years may separate two parts of one saga. Past it, a title of
  /// the same name is a remake or something unrelated.
  static const _sagaGap = 12;

  /// How far down its answer the catalog is trusted to list real parts, for
  /// the ones whose names alone do not show it: "The Matrix Reloaded".
  static const _bestCount = 4;

  static Future<List<Movie>> run(
    String query,
    Future<List<Movie>> Function(String query) ask,
  ) async {
    // The extra questions only add to the answer, so they may fail quietly.
    Future<List<Movie>> tryAsk(String text) =>
        ask(text).catchError((Object _) => const <Movie>[]);

    final (:base, :part, :saysPart) = splitPart(query);
    var best = const <String>{};
    final [direct, whole] = await Future.wait([
      ask(query),
      if (part == null) Future.value(const <Movie>[]) else tryAsk(base),
    ]).then((answers) {
      // As the catalog sent them, before exact titles are brought forward.
      final sent = answers.last.isEmpty ? answers.first : answers.last;
      best = {for (final m in sent.take(_bestCount)) m.id};
      return [_ranked(answers.first, query), _ranked(answers.last, base)];
    });
    final known = whole.isEmpty ? direct : whole;
    if (known.isEmpty) return _withFewerWords(query, tryAsk);

    final name = sagaName([for (final m in known.take(6)) m.name]);
    final byName = name.isEmpty || name == _key(base)
        ? const <Movie>[]
        : await tryAsk(name);
    return arrange(
      found: _distinct([...direct, ...whole, ...byName]),
      lead: known.first,
      best: best,
      name: name,
      query: query,
      base: base,
      part: part,
      saysPart: saysPart,
    );
  }

  /// How many words may be let go of a query that finds nothing.
  static const _spareWords = 3;

  /// The catalog knows titles, not who is in them: "prime time robert
  /// pattinson" answers nothing until the actor is left out.
  static Future<List<Movie>> _withFewerWords(
    String query,
    Future<List<Movie>> Function(String query) ask,
  ) async {
    final words = query.trim().split(RegExp(r'\s+'));
    // One word alone says too little to stand for all that was typed.
    final shorter = [
      for (var spare = 1; spare <= _spareWords; spare++)
        if (words.length - spare >= 2)
          words.take(words.length - spare).join(' '),
    ];
    final answers = await Future.wait(shorter.map(ask));
    // The longest one that is a title: the catalog also answers "prime time
    // robert", with whatever comes near. Failing that, the fewest words.
    String? chosen;
    for (final (i, kept) in shorter.indexed) {
      if (answers[i].isEmpty) continue;
      chosen = kept;
      final asked = _key(kept).replaceAll(' ', '');
      if (answers[i].any(
        (m) => _key(m.name).replaceAll(' ', '').startsWith(asked),
      )) {
        break;
      }
    }
    return chosen == null ? const [] : run(chosen, ask);
  }

  static List<Movie> _ranked(List<Movie> found, String query) =>
      RelevanceScorer.rank(found, query: query, titleOf: (m) => m.name);

  static List<Movie> _distinct(List<Movie> movies) {
    final seen = <String>{};
    return [
      for (final m in movies)
        if (seen.add(m.id)) m,
    ];
  }

  /// Whether [query] is after a series, given the best answer of each kind.
  ///
  /// A film is the first guess, and only a series watched several times as
  /// much overturns it. More so after a number: it is usually a part of a film
  /// saga, though "stranger things 4" is a season.
  static bool meansSeries(
    String query, {
    required MovieDetail? film,
    required MovieDetail? series,
  }) {
    if (film == null || series == null) return false;
    // What answers a series' name among the films is often a program about it.
    if (film.genres.any(_notParts.contains)) return true;
    final margin = splitPart(query).part == null ? 4 : 6;
    return series.popularity > film.popularity * margin;
  }

  // ── Reading the query ─────────────────────────────────────────────────

  static const _numberWords = {
    'uno': 1, 'una': 1, 'primera': 1, 'one': 1, //
    'dos': 2, 'segunda': 2, 'two': 2,
    'tres': 3, 'tercera': 3, 'three': 3,
    'cuatro': 4, 'cuarta': 4, 'four': 4,
    'cinco': 5, 'quinta': 5, 'five': 5,
    'seis': 6, 'six': 6,
    'siete': 7, 'seven': 7,
    'ocho': 8, 'eight': 8,
  };
  static const _romans = {
    'ii': 2, 'iii': 3, 'iv': 4, 'v': 5, 'vi': 6, 'vii': 7, 'viii': 8, //
    'ix': 9, 'x': 10,
  };
  static const _partWords = {
    'parte', 'part', 'pt', 'episodio', 'episode', 'capitulo', 'chapter', //
    'volumen', 'volume', 'vol', 'pelicula', 'movie',
  };

  /// Takes the number off the end of a query: "shrek 2", "padrino parte dos",
  /// "rocky iv". A number spelled out counts only after a word like "part",
  /// since plenty of titles simply end in one.
  static ({String base, int? part, bool saysPart}) splitPart(String query) {
    final none = (base: query.trim(), part: null, saysPart: false);
    final words = query.trim().split(RegExp(r'\s+'));
    if (words.length < 2) return none;
    final last = RelevanceScorer.normalize(words.last);
    final saysPart = words.length > 2 &&
        _partWords.contains(RelevanceScorer.normalize(words[words.length - 2]));
    final digits = int.tryParse(last);
    final part = digits ??
        _romans[last] ??
        (saysPart ? _numberWords[last] ?? (last == 'i' ? 1 : null) : null);
    // Past twenty it is a year or part of the name: "Blade Runner 2049".
    if (part == null || part < 1 || part > 20) return none;
    final kept = words.take(words.length - (saysPart ? 2 : 1));
    return (base: kept.join(' '), part: part, saysPart: saysPart);
  }

  // ── Reading the titles ────────────────────────────────────────────────

  static const _small = {
    'the', 'a', 'an', 'and', 'of', 'to', 'in', 'with', 'el', 'la', 'los', //
    'las', 'lo', 'un', 'una', 'y', 'e', 'de', 'del', 'al', 'en', 'que', 'con',
  };

  static int _contentWords(String text) => RelevanceScorer.normalize(text)
      .split(' ')
      .where((w) => w.isNotEmpty && !_small.contains(w))
      .length;

  /// A title as compared here: normalized, without its leading article.
  static String _key(String title) => RelevanceScorer.normalize(title)
      .replaceFirst(RegExp(r'^(?:the|a|an|el|la|los|las)\s+'), '');

  /// The name the first of [titles] shares with the others: "hunger games"
  /// for *The Hunger Games: Catching Fire* among its sequels. Alone, it is the
  /// title itself without its subtitle or number.
  static String sagaName(List<String> titles) {
    final own = _key(titles.first.split(RegExp(r':| - ')).first).split(' ');
    while (own.length > 1 && _isNumbering(own.last)) {
      own.removeLast();
    }
    final first = _key(titles.first).split(' ');
    final votes = <String, int>{};
    for (final other in titles.skip(1)) {
      final words = _key(other).split(' ');
      var shared = 0;
      while (shared < first.length &&
          shared < words.length &&
          first[shared] == words[shared]) {
        shared++;
      }
      while (shared > 0 &&
          (_small.contains(first[shared - 1]) ||
              (shared > 1 && _isNumbering(first[shared - 1])))) {
        shared--;
      }
      // One shared word is a coincidence, unless it is the whole name.
      if (shared < 2 && shared != own.length) continue;
      final name = first.take(shared).join(' ');
      votes[name] = (votes[name] ?? 0) + 1;
    }
    if (votes.isEmpty) return own.join(' ');
    return votes.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;
  }

  static bool _isNumbering(String word) =>
      word == 'part' || _romans.containsKey(word) || int.tryParse(word) != null;

  /// Whether [title] calls itself part [number], in digits or Roman numerals.
  static bool _isNumbered(String title, int number) =>
      _key(title).split(' ').skip(1).any(
            (w) => int.tryParse(w) == number || _romans[w] == number,
          ) ||
      (number == 1 && RegExp(r'\bpart (?:one|i)\b').hasMatch(_key(title))) ||
      (number == 2 && _key(title).contains('part two')) ||
      (number == 3 && _key(title).contains('part three'));

  /// Programs about a saga that are named like a part of it. A title that
  /// opens with a quoted name is always one: "'Harry Potter': Behind the Magic".
  static final _aboutSaga = RegExp(
    r"""^['"“‘]|behind[ -]the[ -]|making of|special presentation|appendices|\bspecial$""",
    caseSensitive: false,
  );

  static const _notParts = {'Documentary', 'Short', 'Talk-Show', 'News'};

  /// Whether [m] is a part of the saga called [name], rather than something
  /// about it. Judged by how sagas name their parts, since a search answer says
  /// little else: the bare name, or the name and then a subtitle, a number or
  /// "and the". "The Hunger Games Premiere" is none of those. A name that
  /// merely goes on counts for the [best] of the catalog's own answer.
  static bool _belongs(Movie m, String name, Set<String> best) {
    if (name.isEmpty ||
        m.genres.any(_notParts.contains) ||
        _aboutSaga.hasMatch(m.name)) {
      return false;
    }
    final key = _key(m.name);
    if (key == name) return true;
    if (!key.startsWith('$name ')) return false;
    if (best.contains(m.id)) return true;
    final rest = key.substring(name.length + 1);
    if (_isNumbering(rest.split(' ').first) || rest.startsWith('and the ')) {
      return true;
    }
    final colon = m.name.indexOf(':');
    return colon > 0 && _key(m.name.substring(0, colon)) == name;
  }

  /// The number a part carries right after the saga's name, as in "Rocky IV".
  static int? _ownNumber(Movie m, String name) {
    final key = _key(m.name);
    if (!key.startsWith('$name ')) return null;
    final words = key.substring(name.length + 1).split(' ');
    final word = words.first == 'part' && words.length > 1 ? words[1] : words[0];
    return int.tryParse(word) ?? _romans[word];
  }

  // ── Putting them in order ─────────────────────────────────────────────

  /// [found] as the viewer should read it: what they asked for, the rest of
  /// its saga by release, then everything else as the catalog sent it.
  static List<Movie> arrange({
    required List<Movie> found,
    required Movie lead,
    required Set<String> best,
    required String name,
    required String query,
    required String base,
    required int? part,
    required bool saysPart,
  }) {
    final saga = _sagaOf(found, lead, name, best);
    // "The hunger games" means the first film even when the catalog leads with
    // the newest. More words than the saga's name has ask for one film of it,
    // and the catalog already put that one first.
    // Spaces do not count: *Spider-Man* is "spider man" to who types it.
    String bare(String text) => _key(text).replaceAll(' ', '');
    final isGeneric = _contentWords(base) <= _contentWords(name) ||
        bare(base) == bare(name);
    final head = isGeneric && _key(lead.name) != name
        ? saga.where((m) => _key(m.name) == name).firstOrNull ?? lead
        : lead;

    final first = <Movie>[];
    if (part == null) {
      // A number too high to be a part is part of the name.
      if (int.tryParse(_key(query).split(' ').last) != null) {
        first.addAll(found.where((m) => _key(m.name) == _key(query)).take(1));
      }
      first.add(head);
    } else {
      // "Ocean's 11" and "Apollo 13" are names, not parts.
      first.addAll(found.where((m) => _key(m.name) == _key(query)).take(1));
      final numbered = saga.where((m) => _ownNumber(m, name) == part);
      final titled = saga.where((m) => _isNumbered(m.name, part));
      var inOrder = _nth(saga, head, name, part);
      // Fan films can upset the count. The catalog's own best are few but real.
      if (inOrder.isEmpty) {
        final real = saga.where((m) => best.contains(m.id)).toList();
        inOrder = _nth(real, head, name, part);
      }
      if (numbered.isNotEmpty) {
        first.addAll(numbered);
      } else {
        first.addAll(
          saysPart ? [...titled, ...inOrder] : [...inOrder, ...titled],
        );
      }
      // The saga goes by names we cannot count; the catalog's guess stands.
      if (first.isEmpty) first.add(found.first);
    }
    return _distinct([
      ...first,
      if (saga.contains(head)) head,
      ...saga,
      // Later parts and remakes. Of the films that share the bare name, only
      // the ones the catalog thinks much of: a 1916 *Avatar* went before *Fire
      // and Ash*, and five called *Prime Time* before *Primetime*.
      ...found.where(
        (m) => bare(m.name) == bare(name)
            ? best.contains(m.id)
            : _belongs(m, name, best),
      ),
      ...found,
    ]);
  }

  /// The film that came out in place [part], counting from [head]. Nothing when
  /// the parts carry numbers that disagree with the count: some are missing,
  /// so counting would name the wrong one.
  static List<Movie> _nth(List<Movie> saga, Movie head, String name, int part) {
    final counted =
        saga.where((m) => _yearOf(m) >= _yearOf(head)).toList();
    for (final (i, m) in counted.indexed) {
      final own = _ownNumber(m, name);
      if (own != null && own != i + 1) return const [];
    }
    return counted.skip(part - 1).take(1).toList();
  }

  static int _yearOf(Movie m) => startYearOf(m.year) ?? 9999;

  /// The parts of [lead]'s saga by release, without the older or newer titles
  /// that only share its name.
  static List<Movie> _sagaOf(
    List<Movie> found,
    Movie lead,
    String name,
    Set<String> best,
  ) {
    // One of each name: the first is the one the catalog ranks higher, and the
    // rest are fan films and games that borrowed it.
    final names = {_key(lead.name)};
    final parts = [
      for (final m in found)
        if (m.id == lead.id || (_belongs(m, name, best) && names.add(_key(m.name)))) m,
    ]..sort((a, b) => _yearOf(a).compareTo(_yearOf(b)));
    var start = parts.indexWhere((m) => m.id == lead.id);
    if (start < 0) return const [];
    var end = start;
    bool near(int a, int b) =>
        (_yearOf(parts[b]) - _yearOf(parts[a])) <= _sagaGap;
    while (start > 0 && near(start - 1, start)) {
      start--;
    }
    while (end < parts.length - 1 && near(end, end + 1)) {
      end++;
    }
    return parts.sublist(start, end + 1);
  }
}
