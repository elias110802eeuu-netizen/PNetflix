/// A well-known film or series offered on the taste picker.
class FamousTitle {
  /// IMDb id, which is also the id the default catalog files it under.
  final String id;

  /// `movie` or `series`.
  final String type;
  final String name;

  /// The title it was released under in Spanish.
  final String spanishName;
  final int year;

  /// In the catalog's own English names, since they are sent back to it.
  final List<String> genres;

  const FamousTitle(
    this.id,
    this.type,
    this.name,
    this.spanishName,
    this.year,
    this.genres,
  );

  String nameIn(String languageCode) =>
      languageCode == 'es' ? spanishName : name;

  String get posterUrl =>
      'https://images.metahub.space/poster/small/$id/img';
}
