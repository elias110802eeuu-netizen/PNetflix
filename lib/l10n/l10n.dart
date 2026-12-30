// lib/l10n/l10n.dart
import 'package:flutter/widgets.dart';

import 'app_localizations.dart';
import 'app_localizations_en.dart';
import '../services/locale/system_language.dart';
import '../services/theme/app_theme_service.dart';

/// The app's strings, falling back to English when no delegate is in scope.
///
/// `AppLocalizations.of(context)` is generated with `nullable-getter: false`
/// (see `l10n.yaml`), so it force-unwraps and *throws* rather than returning
/// null when no delegate is registered. That is the right default for a real
/// screen -- a missing delegate in the app is a bug -- but it is wrong for a
/// widget that existing tests pump in a bare `MaterialApp`, which is most of
/// them. Those tests are not asserting anything about translation, and
/// rewriting each one to register four delegates would be a lot of noise for
/// no coverage.
///
/// So: use `context.l10n` in widgets that tests pump bare, and the generated
/// `AppLocalizations.of(context)` where a delegate is guaranteed. The English
/// fallback is the same string the widget rendered before it was translated,
/// so a bare-pumped test sees exactly what it saw before.
extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      AppLocalizationsEn();
}

/// The app's strings where there is no [BuildContext]: a service that reports
/// its own status. Follows the language the viewer chose, else the device's.
AppLocalizations get currentL10n {
  final locale = AppThemeService.locale.value ??
      AppThemeService.resolveLocale(
        Locale(SystemLanguage.code),
        AppLocalizations.supportedLocales,
      );
  return AppLocalizations.delegate.isSupported(locale)
      ? lookupAppLocalizations(locale)
      : AppLocalizationsEn();
}

/// A catalog row's title in the viewer's language.
///
/// Addons name their own catalogs, so only the generic names nearly all of
/// them share are translated. Anything else is shown as the addon wrote it.
/// Display only: the raw title is what rows are identified by.
String localizedCatalogTitle(BuildContext context, String title) =>
    switch (title.trim().toLowerCase()) {
      'popular' => context.l10n.catalogRowPopular,
      'new' => context.l10n.catalogRowNew,
      'featured' => context.l10n.catalogRowFeatured,
      _ => title,
    };

/// A Live TV row's heading in the viewer's language. [id] is the English name
/// the row is stored under in the visible-rows setting, so it stays as is.
String localizedLiveTvRow(BuildContext context, String id) => switch (id) {
      'Premier Live Broadcasts' => context.l10n.liveTvRowFeatured,
      'ESPN & College Basketball (NCAA)' => context.l10n.liveTvRowEspn,
      'US Major Leagues & Sports' => context.l10n.liveTvRowUsSports,
      'Global Football & Soccer' => context.l10n.liveTvRowSoccer,
      'Combat & Martial Arts' => context.l10n.liveTvRowCombat,
      'Motorsport & Racing' => context.l10n.liveTvRowRacing,
      'Movies & Premium Networks' => context.l10n.liveTvRowMovies,
      'Music Television' => context.l10n.liveTvRowMusic,
      '24/7 Global News Networks' => context.l10n.liveTvRowNews,
      'Arabic & Regional Hub' => context.l10n.liveTvRowArabic,
      'Discovery & Documentaries' => context.l10n.liveTvRowDiscovery,
      'Kids & Family' => context.l10n.liveTvRowKids,
      'Spanish TV' => context.l10n.liveTvRowSpanish,
      'German TV' => context.l10n.liveTvRowGerman,
      'Russian TV' => context.l10n.liveTvRowRussian,
      'Chinese TV' => context.l10n.liveTvRowChinese,
      _ => id,
    };

/// A genre in the viewer's language. [name] is the catalog's own English name.
String localizedGenre(BuildContext context, String name) => switch (name) {
      'Action' => context.l10n.genreNameAction,
      'Adventure' => context.l10n.genreNameAdventure,
      'Animation' => context.l10n.genreNameAnimation,
      'Biography' => context.l10n.genreNameBiography,
      'Comedy' => context.l10n.genreNameComedy,
      'Crime' => context.l10n.genreNameCrime,
      'Documentary' => context.l10n.genreNameDocumentary,
      'Drama' => context.l10n.genreNameDrama,
      'Family' => context.l10n.genreNameFamily,
      'Fantasy' => context.l10n.genreNameFantasy,
      'History' => context.l10n.genreNameHistory,
      'Horror' => context.l10n.genreNameHorror,
      'Music' => context.l10n.genreNameMusic,
      'Mystery' => context.l10n.genreNameMystery,
      'Romance' => context.l10n.genreNameRomance,
      'Sci-Fi' => context.l10n.genreNameSciFi,
      'Sport' => context.l10n.genreNameSport,
      'Thriller' => context.l10n.genreNameThriller,
      'War' => context.l10n.genreNameWar,
      'Western' => context.l10n.genreNameWestern,
      _ => name,
    };
