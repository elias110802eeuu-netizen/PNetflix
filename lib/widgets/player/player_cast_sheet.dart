import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/cast/air_play.dart';
import '../../services/cast/airplay/hap.dart';
import '../../services/cast/cast_awake.dart';
import '../../services/cast/cast_discovery.dart';
import '../../services/cast/cast_models.dart';
import '../../services/cast/cast_relay.dart';
import '../../utils/navigation/adaptive_sheet.dart';
import '../common/focus_fill.dart';
import 'player_cast_options.dart';
import 'player_cast_page.dart';
import 'player_glass.dart';

/// Sends [media] to a screen the viewer picks, and stays with it until they
/// stop it. Completes with the place it was left at, or null when nothing was
/// sent.
///
/// [onSending] is for silencing the player here as soon as a screen is chosen:
/// while it loads, both would play, and share the connection that the film
/// comes through. [onNotSent] is for going on if nothing came of it, and
/// [onProgress] for keeping the place while the film goes on elsewhere.
/// [options] are the sound and the subtitles that can be changed meanwhile.
Future<Duration?> castVideo(
  BuildContext context,
  CastMedia media, {
  required VoidCallback onSending,
  VoidCallback? onNotSent,
  ValueChanged<Duration>? onProgress,
  CastOptions? options,
}) async {
  final navigator = Navigator.of(context);
  CastReceiver? receiver;
  var isSilent = false;
  void silence() {
    if (isSilent) return;
    isSilent = true;
    onSending();
  }

  void goOn() {
    if (!isSilent) return;
    isSilent = false;
    onNotSent?.call();
  }

  final session = await showAdaptiveSheet<CastSession>(
    context: context,
    backgroundColor: Colors.transparent,
    // Half of a phone lying on its side is too little for the list.
    isScrollControlled: true,
    builder: (_) => PlayerCastSheet(
      media: media,
      onSending: silence,
      onNotSent: goOn,
      onChosen: (chosen) => receiver = chosen,
    ),
  );
  Duration? left;
  if (session != null) {
    silence();
    await CastAwake.hold();
    left = await navigator.push<Duration>(MaterialPageRoute(
      builder: (_) => PlayerCastPage(
        session: session,
        media: media,
        onProgress: onProgress,
        options: options,
        receiver: receiver,
      ),
    ));
    left ??= session.progress.value.position;
    await CastAwake.release();
  } else {
    goOn();
  }
  await CastRelay.instance.close();
  return left;
}

/// The screens found on the network.
class PlayerCastSheet extends StatefulWidget {
  final CastMedia media;

  /// Replaces the search in tests.
  final CastDiscovery? discovery;

  /// A screen was chosen, and nothing came of it.
  final VoidCallback? onSending, onNotSent;
  final ValueChanged<CastReceiver>? onChosen;

  const PlayerCastSheet({
    super.key,
    required this.media,
    this.discovery,
    this.onSending,
    this.onNotSent,
    this.onChosen,
  });

  @override
  State<PlayerCastSheet> createState() => _PlayerCastSheetState();
}

class _PlayerCastSheetState extends State<PlayerCastSheet> {
  late final CastDiscovery _discovery = widget.discovery ?? CastDiscovery();
  CastReceiver? _connecting;
  bool _isDone = false;
  String Function(AppLocalizations)? _error;

  /// What went wrong as the code says it, small, for whoever is asked about it.
  String? _detail;

  @override
  void initState() {
    super.initState();
    _discovery.start();
  }

  @override
  void dispose() {
    _discovery.stop();
    if (AirPlayReceiver.isSupported &&
        _connecting?.kind == CastKind.airPlay &&
        !_isDone) {
      unawaited(AirPlayReceiver.cancel());
    }
    super.dispose();
  }

  Future<void> _castTo(CastReceiver receiver) async {
    if (_connecting != null) return;
    setState(() {
      _connecting = receiver;
      _error = null;
      _detail = null;
    });
    widget.onSending?.call();
    widget.onChosen?.call(receiver);
    String Function(AppLocalizations)? error;
    String? detail;
    try {
      final session = await receiver.play(widget.media, askCode: _askCode);
      if (mounted) {
        _isDone = true;
        Navigator.pop(context, session);
      } else {
        // The sheet was closed meanwhile: nobody would be there to stop it.
        await session.stop();
      }
      return;
    } on CastCancelled {
      // Their own choice; nothing to say.
    } on HapRefused catch (e) {
      detail = 'pairing ${e.code}';
      error = (l10n) => e.isBusy ? l10n.playerCastFailed : l10n.castCodeWrong;
    } on CastUnsupported catch (e) {
      debugPrint('[PlayerCastSheet] ${receiver.kind.name}: $e');
      detail = e.format;
      error = (l10n) => l10n.castUnsupported;
    } on CastStalled catch (e) {
      debugPrint('[PlayerCastSheet] ${receiver.kind.name}: $e');
      detail = e.detail;
      error = (l10n) => l10n.castStalled;
    } catch (e) {
      // Only the ones that never carry an address of the film.
      detail = switch (e) {
        HttpException(:final message) => message,
        SocketException(:final message, :final osError) =>
          osError?.message ?? message,
        _ => '${e.runtimeType}',
      };
      debugPrint('[PlayerCastSheet] ${receiver.kind.name}: $detail');
      error = (l10n) => l10n.playerCastFailed;
    }
    if (!mounted) return;
    widget.onNotSent?.call();
    setState(() {
      _connecting = null;
      _error = error;
      _detail = detail;
    });
  }

  /// The code an Apple TV shows the first time.
  Future<String?> _askCode(String name) async {
    if (!mounted) return null;
    final code = TextEditingController();
    final given = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: PlayerTheme.canvas,
        title: Text(context.l10n.castCodeTitle(name)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.castCodeBody),
            TextField(
              controller: code,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: AppType.heading),
              onSubmitted: (text) => Navigator.pop(context, text),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.addonsCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, code.text),
            child: Text(context.l10n.castCodeDone),
          ),
        ],
      ),
    );
    final digits = given?.replaceAll(RegExp(r'\D'), '') ?? '';
    return digits.isEmpty ? null : digits;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget note(String text) => Padding(
          padding: EdgeInsets.all(context.rem(AppRem.sm)),
          child: Text(
            text,
            style: const TextStyle(
              color: PlayerTheme.inkMuted,
              fontSize: AppType.small,
            ),
          ),
        );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          context.rem(AppRem.md),
          context.rem(AppRem.sm),
          context.rem(AppRem.md),
          context.rem(AppRem.md),
        ),
        child: PlayerGlassCard(
          padding: EdgeInsets.all(context.rem(AppRem.md)),
          // The modal decides the height, not the content.
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.playerCastToDevice,
                        style: const TextStyle(
                          color: PlayerTheme.ink,
                          fontSize: AppType.bodyLg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    PlayerIconButton(
                      size: context.rem(AppRem.target),
                      iconSize: context.rem(AppRem.iconSm),
                      icon: const Icon(Icons.close_rounded),
                      tooltip: l10n.playerClose,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                if (_error case final error?)
                  Padding(
                    padding: EdgeInsets.all(context.rem(AppRem.sm)),
                    child: Text(
                      error(l10n),
                      style: const TextStyle(
                        color: PlayerTheme.danger,
                        fontSize: AppType.small,
                      ),
                    ),
                  ),
                if (_detail case final detail?) note(detail),
                if (AirPlayReceiver.isSupported)
                  _row(const AirPlayReceiver()),
                ValueListenableBuilder(
                  valueListenable: _discovery.receivers,
                  builder: (context, receivers, _) => Column(
                    children: [for (final r in receivers) _row(r)],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(context.rem(AppRem.sm)),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: context.rem(1),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: PlayerTheme.accent,
                        ),
                      ),
                      SizedBox(width: context.rem(AppRem.ms)),
                      Expanded(
                        child: Text(
                          l10n.playerCastLooking,
                          style: const TextStyle(
                            color: PlayerTheme.inkMuted,
                            fontSize: AppType.small,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                note(l10n.castHelp),
                if (Platform.isIOS) note(l10n.castMirror),
                if (Platform.isAndroid) note(l10n.castMirrorAndroid),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(CastReceiver receiver) {
    final l10n = context.l10n;
    final radius = context.rem(AppRem.radiusMd);
    return Material(
      key: ValueKey(receiver.id),
      color: Colors.transparent,
      child: FocusFill(
        radius: radius,
        child: ListTile(
          contentPadding:
              EdgeInsets.symmetric(horizontal: context.rem(AppRem.sm)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          leading: Icon(
            receiver.kind == CastKind.airPlay
                ? Icons.airplay_rounded
                : Icons.tv_rounded,
            color: PlayerTheme.ink,
            size: context.rem(AppRem.iconMd),
          ),
          title: Text(
            receiver.name,
            style: const TextStyle(
              color: PlayerTheme.ink,
              fontSize: AppType.body,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            switch (receiver.kind) {
              CastKind.airPlay when receiver is AirPlayReceiver =>
                l10n.castAirPlayBody,
              CastKind.airPlay => 'AirPlay', // l10n-ignore: a brand
              CastKind.googleCast => 'Chromecast', // l10n-ignore: a brand
              CastKind.dlna => 'Smart TV', // l10n-ignore: said the same
            },
            style: const TextStyle(
              color: PlayerTheme.inkMuted,
              fontSize: AppType.caption,
            ),
          ),
          trailing: _connecting?.id == receiver.id
              ? SizedBox.square(
                  dimension: context.rem(1),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: PlayerTheme.accent,
                  ),
                )
              : null,
          onTap: _connecting == null ? () => _castTo(receiver) : null,
        ),
      ),
    );
  }
}
