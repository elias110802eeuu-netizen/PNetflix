/// Which countries' titles a viewer may be suggested.
///
/// A popular list is the whole world's, and nothing told it that a viewer who
/// never saw an Indian film may not want ten of them. What is familiar is what
/// is made in the viewer's language or in English, and where the titles they
/// chose or watch come from: one of those is enough to open the door to more.
class FamiliarOrigin {
  /// Countries by the language most of their films are in.
  static const _countries = <String, Set<String>>{
    'en': {
      'united states', 'united states of america', 'usa', 'us', //
      'united kingdom', 'uk', 'gb', 'canada', 'ca', 'australia', 'au',
      'new zealand', 'nz', 'ireland', 'ie',
    },
    'es': {
      'spain', 'es', 'mexico', 'mx', 'argentina', 'ar', 'colombia', 'co', //
      'chile', 'cl', 'peru', 'pe', 'uruguay', 'uy', 'venezuela', 've',
      'ecuador', 'ec', 'bolivia', 'bo', 'paraguay', 'py', 'cuba', 'cu',
      'dominican republic', 'do', 'puerto rico', 'pr', 'costa rica', 'cr',
      'guatemala', 'gt', 'panama', 'pa', 'honduras', 'hn', 'nicaragua', 'ni',
      'el salvador', 'sv',
    },
    'pt': {'portugal', 'pt', 'brazil', 'br', 'angola', 'ao'},
    'fr': {'france', 'fr', 'belgium', 'be'},
    'de': {'germany', 'de', 'west germany', 'austria', 'at'},
    'it': {'italy', 'it'},
    'ar': {
      'egypt', 'eg', 'saudi arabia', 'sa', 'lebanon', 'lb', 'syria', 'sy', //
      'jordan', 'jo', 'kuwait', 'kw', 'united arab emirates', 'ae', 'iraq',
      'iq', 'morocco', 'ma', 'algeria', 'dz', 'tunisia', 'tn', 'qatar', 'qa',
      'bahrain', 'bh', 'oman', 'om', 'palestine', 'ps', 'yemen', 'ye',
      'libya', 'ly', 'sudan', 'sd',
    },
    'ja': {'japan', 'jp'},
    'ko': {'south korea', 'korea', 'kr'},
    'zh': {'china', 'cn', 'hong kong', 'hk', 'taiwan', 'tw'},
    'hi': {'india', 'in'},
    'tr': {'turkey', 'türkiye', 'tr'},
    'ru': {'russia', 'ru', 'soviet union'},
  };

  /// Languages that are not written in the Latin alphabet.
  static const _otherAlphabets = {
    'ar', 'fa', 'ur', 'hi', 'bn', 'ta', 'te', 'ja', 'ko', 'zh', 'ru', 'uk', //
    'bg', 'sr', 'el', 'he', 'th', 'ka', 'hy',
  };

  static final _letter = RegExp(r'\p{L}', unicode: true);
  static final _latin = RegExp(r'\p{Script=Latin}', unicode: true);

  final String _language;
  final Set<String> _known;

  /// [language] is the viewer's, and [seen] where each title they chose or
  /// watch comes from, as its catalog says it.
  FamiliarOrigin(String language, {Iterable<String> seen = const []})
      : _language = language,
        _known = {..._countries['en']!, ...?_countries[language]} {
    for (final origin in seen) {
      final countries = _split(origin);
      // A film made with others says nothing of them if it is from home too.
      if (countries.isEmpty || countries.any(_known.contains)) continue;
      final first = countries.first;
      _known.add(first);
      for (final group in _countries.values) {
        if (group.contains(first)) _known.addAll(group);
      }
    }
  }

  static List<String> _split(String origin) => [
        for (final country in origin.split(RegExp('[,/|]')))
          if (country.trim().isNotEmpty) country.trim().toLowerCase(),
      ];

  /// Whether a title from [origin], written as [name], may be suggested.
  /// Without an origin only the alphabet of its name is left to go by.
  bool has(String? origin, String name) {
    final countries = _split(origin ?? '');
    if (countries.isNotEmpty) return countries.any(_known.contains);
    return _otherAlphabets.contains(_language) ||
        !_letter.hasMatch(name) ||
        _latin.hasMatch(name);
  }
}
