import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cast_subtitles.dart';

/// How a receiver is spoken to.
enum CastKind { airPlay, googleCast, dlna }

/// What is to be played on the other screen.
class CastMedia {
  /// An address, or the path of a downloaded file.
  final String url;

  /// What the source asks for with every request. Receivers cannot send
  /// these, so a source that has them goes through [CastRelay].
  final Map<String, String> headers;
  final String title;
  final String? posterUrl;
  final bool isLive;
  final Duration start;

  /// Which of the file's audio tracks is being listened to, from 1, for where
  /// only one can be sent.
  final int? audioTrack;

  /// How much later the sound is to be heard, for files where it does not go
  /// with the picture. Sooner when it is negative.
  final Duration audioDelay;

  final CastSubtitles? subtitles;

  const CastMedia({
    required this.url,
    this.headers = const {},
    required this.title,
    this.posterUrl,
    this.isLive = false,
    this.start = Duration.zero,
    this.audioTrack,
    this.audioDelay = Duration.zero,
    this.subtitles,
  });

  /// The same film from [start], with other sound or subtitles.
  CastMedia changed({
    Duration? start,
    int? audioTrack,
    Duration? audioDelay,
    CastSubtitles? Function()? subtitles,
  }) =>
      CastMedia(
        url: url,
        headers: headers,
        title: title,
        posterUrl: posterUrl,
        isLive: isLive,
        start: start ?? this.start,
        audioTrack: audioTrack ?? this.audioTrack,
        audioDelay: audioDelay ?? this.audioDelay,
        subtitles: subtitles == null ? this.subtitles : subtitles(),
      );

  /// The downloaded file behind [url], or null for anything on a network.
  File? get file {
    if (url.startsWith('file://')) return File.fromUri(Uri.parse(url));
    return url.contains('://') ? null : File(url);
  }
}

/// The receiver cannot play this kind of video.
class CastUnsupported implements Exception {
  final String format;
  const CastUnsupported(this.format);

  @override
  String toString() => 'CastUnsupported: $format';
}

/// The receiver took the video, and never got to play it.
class CastStalled implements Exception {
  /// What is known of it, without any address.
  final String detail;
  const CastStalled(this.detail);

  @override
  String toString() => 'CastStalled: $detail';
}

/// The viewer chose nothing, or gave no code.
class CastCancelled implements Exception {
  const CastCancelled();
}

/// Asks the viewer for the code [receiverName] is showing. Null when they
/// give none.
typedef CodePrompt = Future<String?> Function(String receiverName);

/// Something that can show a video, found on the network.
abstract class CastReceiver {
  String get id;
  String get name;
  CastKind get kind;

  /// Starts [media] there and completes once it plays. [askCode] is for those
  /// that must be paired with first.
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode});
}

@immutable
class CastProgress {
  final Duration position;
  final Duration duration;
  final bool isPlaying;

  const CastProgress({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isPlaying = true,
  });
}

/// A video playing on another screen, and its remote control.
abstract class CastSession {
  String get receiverName;

  final ValueNotifier<CastProgress> progress =
      ValueNotifier(const CastProgress());

  /// Turns true when it stops from the other side: the film ended, or someone
  /// used the television's own remote.
  final ValueNotifier<bool> isEnded = ValueNotifier(false);

  /// Whether [changeVolume] does anything.
  bool get hasVolume => true;

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// Up or down by [step], a fraction of the whole range.
  Future<void> changeVolume(double step);
  Future<void> stop();
}
