import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/subtitle/subtitle_model.dart';
import '../../services/app_units.dart';
import '../../services/cast/cast_models.dart';
import '../../services/cast/cast_relay.dart';
import 'player_cast_options.dart';
import 'player_glass.dart';

/// The remote control for a film playing on another screen. It lies over the
/// player, which waits underneath, and leaving it stops the other screen.
/// Pops with the place the film was left at.
class PlayerCastPage extends StatefulWidget {
  final CastSession session;
  final CastMedia media;
  final ValueChanged<Duration>? onProgress;

  /// The sound and subtitles there are, and who to send the film to again when
  /// others are chosen. Without them there is nothing to choose.
  final CastOptions? options;
  final CastReceiver? receiver;

  const PlayerCastPage({
    super.key,
    required this.session,
    required this.media,
    this.onProgress,
    this.options,
    this.receiver,
  });

  @override
  State<PlayerCastPage> createState() => _PlayerCastPageState();
}

class _PlayerCastPageState extends State<PlayerCastPage> {
  /// Where the bar is being dragged to.
  Duration? _dragged;
  bool _isLeaving = false;

  late CastSession _session = widget.session;
  late CastMedia _media = widget.media;
  SubtitleVariant? _variant;
  bool _isChanging = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _session.progress.addListener(_onProgress);
    _session.isEnded.addListener(_onEnded);
    // It may have ended before anybody was listening.
    if (_session.isEnded.value) scheduleMicrotask(_onEnded);
  }

  void _stopListening() {
    _session.progress.removeListener(_onProgress);
    _session.isEnded.removeListener(_onEnded);
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  Future<void> _choose() async {
    final converted = CastRelay.instance.converted;
    if (converted == null) return;
    final chosen =
        await showDialog<({CastMedia media, SubtitleVariant? variant})>(
      context: context,
      builder: (_) => CastOptionsDialog(
        media: _media,
        options: widget.options!,
        playableAudio: converted.playableAudio,
        chosenAudio: converted.chosenAudio,
        variant: _variant,
      ),
    );
    if (chosen == null || !mounted || _isLeaving) return;
    await _sendAgain(chosen.media, chosen.variant);
  }

  /// What the screen has cannot be changed: it is given the film again, from
  /// where it was. If that fails, as it was before.
  Future<void> _sendAgain(CastMedia media, SubtitleVariant? variant) async {
    final at = _session.progress.value;
    _stopListening();
    setState(() => _isChanging = true);
    await _do(_session.stop);
    for (final (next, nextVariant) in [
      (media, variant),
      (media, variant),
      (_media, _variant),
    ]) {
      // It takes a moment to let go of the one before.
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;
      final sent = next.changed(start: at.position);
      try {
        final session = await widget.receiver!.play(sent);
        if (!mounted || _isLeaving) return unawaited(session.stop());
        _session = session;
        _media = sent;
        _variant = nextVariant;
        setState(() => _isChanging = false);
        _listen();
        if (!at.isPlaying) await _do(session.pause);
        return;
      } catch (e) {
        debugPrint('[Cast] not sent again: ${e.runtimeType}');
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.castChangeFailed)),
    );
    await _leave(stop: false);
  }

  void _onProgress() => widget.onProgress?.call(_session.progress.value.position);

  void _onEnded() => _leave(stop: false);

  Future<void> _leave({bool stop = true}) async {
    if (_isLeaving || !mounted) return;
    _isLeaving = true;
    final position = _session.progress.value.position;
    if (stop) unawaited(_do(_session.stop));
    // A dialog above, or the route not on top yet, would be popped instead.
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route, position);
    }
  }

  /// A television that misses an order is no reason for an error screen: the
  /// button can be pressed again.
  Future<void> _do(Future<void> Function() order) async {
    try {
      await order();
    } catch (e) {
      debugPrint('[Cast] order not taken: ${e.runtimeType}');
    }
  }

  void _skip(Duration by) {
    final now = _session.progress.value;
    var to = now.position + by;
    if (to < Duration.zero) to = Duration.zero;
    if (now.duration > Duration.zero && to > now.duration) to = now.duration;
    _do(() => _session.seek(to));
  }

  static String _clock(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final rest = '${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
    return d.inHours > 0 ? '${d.inHours}:$rest' : rest;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final poster = widget.media.posterUrl;
    Widget button(
      IconData icon,
      String tooltip,
      VoidCallback onPressed, {
      bool isMain = false,
    }) =>
        PlayerIconButton(
          icon: Icon(icon),
          tooltip: tooltip,
          size: context.rem(isMain ? 4.5 : 3),
          iconSize: context.rem(isMain ? 2.25 : 1.5),
          autofocus: isMain,
          onPressed: onPressed,
        );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: PlayerTheme.canvas,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(context.rem(AppRem.lg)),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: context.rem(32)),
                child: Column(
                  children: [
                    if (poster != null &&
                        MediaQuery.orientationOf(context) ==
                            Orientation.portrait) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          context.rem(AppRem.radiusLg),
                        ),
                        child: CachedNetworkImage(
                          imageUrl: poster,
                          height: context.rem(16),
                          errorWidget: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                      SizedBox(height: context.rem(AppRem.lg)),
                    ],
                    Text(
                      widget.media.title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: PlayerTheme.ink,
                        fontSize: AppType.title,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: context.rem(AppRem.xs)),
                    ValueListenableBuilder(
                      valueListenable: _session.progress,
                      builder: (context, _, __) => Text(
                        l10n.castPlayingOn(_session.receiverName),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: PlayerTheme.accent,
                          fontSize: AppType.body,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    SizedBox(height: context.rem(AppRem.md)),
                    ValueListenableBuilder(
                      valueListenable: _session.progress,
                      builder: (context, now, _) => Column(
                        children: [
                          if (!widget.media.isLive &&
                              now.duration > Duration.zero)
                            _bar(now),
                          SizedBox(height: context.rem(AppRem.sm)),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: context.rem(AppRem.md),
                            children: [
                              if (!widget.media.isLive)
                                button(
                                  Icons.replay_10_rounded,
                                  l10n.castBack,
                                  () => _skip(const Duration(seconds: -10)),
                                ),
                              button(
                                now.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                now.isPlaying
                                    ? l10n.playerPause
                                    : l10n.playerPlay,
                                () => _do(now.isPlaying
                                    ? _session.pause
                                    : _session.play),
                                isMain: true,
                              ),
                              if (!widget.media.isLive)
                                button(
                                  Icons.forward_10_rounded,
                                  l10n.castForward,
                                  () => _skip(const Duration(seconds: 10)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: context.rem(AppRem.md)),
                    if (_session.hasVolume)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          button(
                            Icons.volume_down_rounded,
                            l10n.castQuieter,
                            () => _do(() => _session.changeVolume(-0.05)),
                          ),
                          SizedBox(width: context.rem(AppRem.md)),
                          button(
                            Icons.volume_up_rounded,
                            l10n.castLouder,
                            () => _do(() => _session.changeVolume(0.05)),
                          ),
                        ],
                      ),
                    if (widget.options != null &&
                        widget.receiver != null &&
                        CastRelay.instance.converted != null) ...[
                      SizedBox(height: context.rem(AppRem.md)),
                      FilledButton.tonalIcon(
                        onPressed: _isChanging ? null : _choose,
                        icon: _isChanging
                            ? SizedBox.square(
                                dimension: context.rem(1),
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.subtitles_rounded),
                        label: Text(_isChanging
                            ? l10n.castChanging
                            : l10n.playerAudioAndSubtitles),
                      ),
                    ],
                    SizedBox(height: context.rem(AppRem.md)),
                    OutlinedButton.icon(
                      onPressed: _leave,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: PlayerTheme.ink,
                        side: const BorderSide(color: PlayerTheme.edge),
                      ),
                      icon: const Icon(Icons.stop_rounded),
                      label: Text(l10n.playerCastStop),
                    ),
                    if (CastRelay.instance.isServing) ...[
                      SizedBox(height: context.rem(AppRem.md)),
                      Text(
                        l10n.castKeepOpen,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: PlayerTheme.inkMuted,
                          fontSize: AppType.small,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(CastProgress now) {
    const style = TextStyle(
      color: PlayerTheme.inkMuted,
      fontSize: AppType.small,
    );
    final end = now.duration.inSeconds.toDouble();
    final at = _dragged ?? now.position;
    return Column(
      children: [
        Slider(
          value: at.inSeconds.toDouble().clamp(0, end),
          max: end,
          activeColor: PlayerTheme.accent,
          semanticFormatterCallback: (v) =>
              _clock(Duration(seconds: v.round())),
          onChanged: (v) =>
              setState(() => _dragged = Duration(seconds: v.round())),
          onChangeEnd: (v) {
            setState(() => _dragged = null);
            _do(() => _session.seek(Duration(seconds: v.round())));
          },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_clock(at), style: style),
            Text(_clock(now.duration), style: style),
          ],
        ),
      ],
    );
  }
}
