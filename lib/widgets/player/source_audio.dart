import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/sources/source_filter_settings.dart';
import '../../services/theme/app_colors.dart';

/// The languages a source is heard in, said in full words on a line of their
/// own: it is what decides between two sources for most people, and it used to
/// be one small tag among six.
class SourceAudioLine extends StatelessWidget {
  /// Keys as `StreamSource.statedAudio` gives them. Empty when the source does
  /// not say, which is said too rather than guessed.
  final List<String> languages;

  const SourceAudioLine({super.key, required this.languages});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final isStated = languages.isNotEmpty;
    final color = isStated ? Colors.white : Colors.white54;
    return Row(
      children: [
        Icon(
          isStated ? Icons.volume_up_rounded : Icons.help_outline_rounded,
          color: isStated ? AppColors.accent : color,
          size: context.rem(AppRem.iconSm),
        ),
        SizedBox(width: context.rem(AppRem.snug)),
        Expanded(
          child: Text(
            isStated
                ? [
                    for (final key in languages)
                      audioFilterLabel(context.l10n, key),
                  ].join('  ·  ')
                : context.l10n.audioNotStated,
            style: TextStyle(
              color: color,
              fontSize: isStated ? AppType.bodyMd : AppType.small,
              fontWeight: isStated ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
