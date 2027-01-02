import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/subtitle/subtitle_model.dart';
import '../../services/app_units.dart';
import '../../services/cast/cast_models.dart';
import '../../services/cast/cast_subtitles.dart';
import '../../services/subtitles/subtitle_parser.dart';
import 'audio_delay_control.dart';
import 'player_glass.dart';

/// What can be heard and read with the film that is being sent.
class CastOptions {
  /// The audio tracks, by their number in the file.
  final List<({int number, String title})> audio;

  /// Asked each time: they go on arriving while the film plays.
  final List<SubtitleLanguageGroup> Function() subtitles;

  /// Brings a subtitle. Null when it could not be.
  final Future<List<SubCue>?> Function(SubtitleVariant variant) read;

  const CastOptions({
    required this.audio,
    required this.subtitles,
    required this.read,
  });
}

/// Chooses sound and subtitles for the other screen, all at once: each change
/// stops the film there for a few seconds. Pops with the film as it is to be.
class CastOptionsDialog extends StatefulWidget {
  final CastMedia media;
  final CastOptions options;

  /// The tracks the screen takes, and the one it was given.
  final List<int> playableAudio;
  final int? chosenAudio;

  /// The subtitle on the screen, to show it as chosen.
  final SubtitleVariant? variant;

  const CastOptionsDialog({
    super.key,
    required this.media,
    required this.options,
    required this.playableAudio,
    this.chosenAudio,
    this.variant,
  });

  @override
  State<CastOptionsDialog> createState() => _CastOptionsDialogState();
}

class _CastOptionsDialogState extends State<CastOptionsDialog> {
  late int? _audio = widget.chosenAudio;
  late double _delay = widget.media.audioDelay.inMilliseconds / 1000;
  late SubtitleVariant? _variant = widget.variant;
  late bool _isOnTop = widget.media.subtitles?.isOnTop ?? false;
  late final List<SubtitleLanguageGroup> _groups = widget.options
      .subtitles()
      .where((g) => g.variants.isNotEmpty)
      .toList();
  bool _isReading = false;
  bool _hasFailed = false;

  SubtitleLanguageGroup? get _group => _groups
      .where((g) => g.variants.any((v) => identical(v, _variant)))
      .firstOrNull;

  Future<void> _apply() async {
    final variant = _variant;
    CastSubtitles? subtitles;
    if (variant != null && identical(variant, widget.variant)) {
      subtitles = widget.media.subtitles?.onTop(_isOnTop);
    } else if (variant != null) {
      setState(() {
        _isReading = true;
        _hasFailed = false;
      });
      final cues = await widget.options.read(variant);
      if (!mounted) return;
      if (cues == null || cues.isEmpty) {
        return setState(() {
          _isReading = false;
          _hasFailed = true;
        });
      }
      subtitles = CastSubtitles(cues, isOnTop: _isOnTop);
    }
    Navigator.pop(context, (
      media: widget.media.changed(
        audioTrack: _audio,
        audioDelay: Duration(milliseconds: (_delay * 1000).round()),
        subtitles: () => subtitles,
      ),
      variant: variant,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final gap = SizedBox(height: context.rem(AppRem.md));
    const ink = TextStyle(color: PlayerTheme.ink, fontSize: AppType.body);
    final heading = ink.copyWith(fontWeight: FontWeight.w600);
    final audio = [
      for (final track in widget.options.audio)
        if (widget.playableAudio.contains(track.number)) track,
    ];
    final group = _group;
    return AlertDialog(
      backgroundColor: PlayerTheme.canvas,
      scrollable: true,
      title: Text(l10n.playerAudioAndSubtitles),
      content: SizedBox(
        width: context.rem(26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (audio.isNotEmpty) ...[
              Text(l10n.playerAudioTracks, style: heading),
              DropdownButton<int>(
                isExpanded: true,
                value: audio.any((t) => t.number == _audio) ? _audio : null,
                items: [
                  for (final track in audio)
                    DropdownMenuItem(
                      value: track.number,
                      child: Text(track.title, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (number) => setState(() => _audio = number),
              ),
              gap,
              AudioDelayControl(
                value: _delay,
                onChanged: (value) => setState(() => _delay = value),
              ),
              gap,
            ],
            Text(l10n.castSubtitles, style: heading),
            DropdownButton<SubtitleLanguageGroup?>(
              isExpanded: true,
              value: group,
              items: [
                DropdownMenuItem(child: Text(l10n.playerSubtitleOff)),
                for (final g in _groups)
                  DropdownMenuItem(value: g, child: Text(g.language)),
              ],
              onChanged: (g) => setState(() {
                _variant = g?.variants.first;
                _hasFailed = false;
              }),
            ),
            if (group != null) ...[
              // They are made for one release or another, and only the right
              // one goes with what is said.
              if (group.variants.length > 1)
                DropdownButton<SubtitleVariant>(
                  isExpanded: true,
                  value: _variant,
                  items: [
                    for (final v in group.variants)
                      DropdownMenuItem(
                        value: v,
                        child: Text(
                          v.title.isEmpty ? v.providerName : v.title,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _variant = v),
                ),
              SizedBox(height: context.rem(AppRem.sm)),
              Wrap(
                spacing: context.rem(AppRem.sm),
                children: [
                  for (final (isOnTop, label) in [
                    (false, l10n.castSubtitlesBottom),
                    (true, l10n.castSubtitlesTop),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _isOnTop == isOnTop,
                      onSelected: (_) => setState(() => _isOnTop = isOnTop),
                    ),
                ],
              ),
              SizedBox(height: context.rem(AppRem.sm)),
              Text(
                l10n.castSubtitlesSize,
                style: const TextStyle(
                  color: PlayerTheme.inkMuted,
                  fontSize: AppType.caption,
                ),
              ),
            ],
            if (_hasFailed)
              Text(
                l10n.playerSubDownloadFailed,
                style: const TextStyle(color: PlayerTheme.danger),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.addonsCancel),
        ),
        FilledButton(
          onPressed: _isReading ? null : _apply,
          child: _isReading
              ? SizedBox.square(
                  dimension: context.rem(1),
                  child: const CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.castApply),
        ),
      ],
    );
  }
}
