/// Finds a genre in an addon's own list of them.
///
/// Every addon writes genres its own way: "Sci-Fi", "Science Fiction",
/// "Sci-Fi & Fantasy", or in the language it was set up in. And what an addon
/// calls a genre may be a year or a language, and asked there for "Action" it
/// answers with the same titles whatever the genre.
abstract final class GenreNames {
  static const _names = <String, List<String>>{
    'action': ['accion', 'acao', 'حركة', 'أكشن'],
    'adventure': ['aventura', 'aventuras', 'مغامرة', 'مغامرات'],
    'animation': ['animacion', 'animacao', 'رسوم متحركة'],
    'biography': ['biographical', 'biografia', 'سيرة ذاتية'],
    'comedy': ['comedia', 'كوميديا'],
    'crime': ['crimen', 'جريمة'],
    'documentary': ['documental', 'documentario', 'وثائقي'],
    'drama': ['دراما'],
    'family': ['familia', 'familiar', 'عائلي'],
    'fantasy': ['fantasia', 'فانتازيا'],
    'history': ['historical', 'historia', 'تاريخ'],
    'horror': ['terror', 'رعب'],
    'music': ['musica', 'موسيقى'],
    'mystery': ['misterio', 'غموض'],
    'reality': ['realitytv'],
    'romance': ['romantica', 'رومنسية', 'رومانسية'],
    'scifi': [
      'sciencefiction',
      'cienciaficcion',
      'ficcaocientifica',
      'خيال علمي',
    ],
    'sport': ['sports', 'deporte', 'deportes', 'esporte'],
    'talk': ['talkshow'],
    'thriller': ['suspense', 'suspenso', 'إثارة'],
    'war': ['belica', 'guerra', 'حرب'],
    'western': ['faroeste', 'غربي'],
  };

  static final Map<String, String> _canonical = {
    for (final MapEntry(:key, :value) in _names.entries)
      for (final name in [key, ...value]) _plain(name): key,
  };

  static const _accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', //
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'í': 'i', 'ï': 'i', 'î': 'i',
    'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
    'ú': 'u', 'ü': 'u', 'û': 'u',
    'ç': 'c', 'ñ': 'n',
  };

  static String _plain(String name) => name
      .toLowerCase()
      .split('')
      .map((c) => _accents[c] ?? c)
      .join()
      .replaceAll(RegExp(r'[\s\-_.]+'), '');

  static String _key(String name) {
    final plain = _plain(name);
    return _canonical[plain] ?? plain;
  }

  /// The genres in a name that joins two, as "Action & Adventure".
  static Set<String> _parts(String name) => {
        for (final part in name.split(RegExp(r'\s*[&/,]\s*')))
          if (part.trim().isNotEmpty) _key(part),
      };

  /// The one of [options] that means [wanted], as the addon writes it. Null
  /// when it has none.
  static String? find(String wanted, Iterable<String> options) {
    final key = _key(wanted);
    for (final option in options) {
      if (_key(option) == key) return option;
    }
    final parts = _parts(wanted);
    for (final option in options) {
      if (_parts(option).any(parts.contains)) return option;
    }
    return null;
  }
}
