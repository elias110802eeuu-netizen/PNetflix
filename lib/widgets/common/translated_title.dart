import 'package:flutter/widgets.dart';

import '../../services/titles/title_translations.dart';

/// Builds with a title's translation, null until it arrives and wherever there
/// is none, and again when it does.
class TranslatedTitle extends StatelessWidget {
  /// `movie` or `series`.
  final String type;
  final String id;
  final Widget Function(BuildContext context, TitleTranslation? translation)
      builder;

  const TranslatedTitle({
    super.key,
    required this.type,
    required this.id,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: TitleTranslations.of(type, id),
        builder: (context, translation, _) => builder(context, translation),
      );
}
