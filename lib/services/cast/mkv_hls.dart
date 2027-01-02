import 'dart:math';
import 'dart:typed_data';

import 'cast_models.dart';

/// A Matroska file served as an HLS stream, without recompressing anything.
///
/// Apple's player, and so AirPlay, takes H.264 and HEVC but not the container
/// most films come in. The pictures and the sound are copied as they are into
/// the container it does take, one piece at a time as they are asked for.
///
/// One video and one audio track go through, and no subtitles.
class MkvHls {
  MkvHls._(this._reader, this._keptBytes);

  /// Bytes from `start` to `end`, fewer at the end of the file.
  final _Reader _reader;

  static const _minSegment = 6.0;

  late final int _segmentStart;
  late final int _segmentEnd;

  /// Ticks of the file's clock in one second.
  double _rate = 1000;
  double _duration = 0;

  /// In seconds, or zero when the file does not say.
  double get duration => _duration;

  /// How many seconds later than in the file the sound is given.
  double _audioDelay = 0;

  /// The audio tracks that can be given, numbered from 1 as in the file, and
  /// the one that is.
  List<int> playableAudio = const [];
  int? chosenAudio;
  final List<_Track> _tracks = [];
  final Map<int, int> _positions = {};
  late final _Track _video;
  _Track? _audio;

  /// Where each segment starts: its first picture's time, and its cluster.
  final List<({int time, int offset})> _segments = [];

  late final Uint8List initSegment;

  /// The last segments, made or on their way: a receiver asks again for one it
  /// gave up on, and the next is made before it is asked for.
  final Map<int, Future<Uint8List>> _made = {};
  static const _keptSegments = 3;

  /// And as many bytes of them. A film in 4K has fifty megabytes in a segment,
  /// and a phone that runs out of memory closes the app.
  final int _keptBytes;
  bool _isClosed = false;

  static Future<MkvHls> open(
    Future<Uint8List> Function(int start, int end) read, {
    int? audioTrack,
    Duration audioDelay = Duration.zero,
    int keptBytes = 96 << 20,
  }) async {
    final file = MkvHls._(_Reader(read), keptBytes)
      .._audioDelay = audioDelay.inMilliseconds / 1000;
    await file._readHeaders();
    await file._chooseTracks(audioTrack);
    file.initSegment = file._buildInit();
    return file;
  }

  // ── Reading the file ──────────────────────────────────────────────────

  Future<void> _readHeaders() async {
    final header = await _reader.element(0);
    if (header.id != 0x1a45dfa3) throw const CastUnsupported('not Matroska');
    final segment = await _reader.element(header.end);
    if (segment.id != 0x18538067) throw const CastUnsupported('no segment');
    _segmentStart = segment.start;
    _segmentEnd = segment.size == null ? 1 << 62 : segment.end;

    var cues = <({int time, int offset})>[];
    // Read once the tracks are known, which may come after it.
    _Element? index;
    var hasTracks = false;
    var at = _segmentStart;
    while (at < _segmentEnd) {
      final e = await _reader.element(at);
      if (e.id == 0x1f43b675 || e.size == null) break;
      if (e.id == 0x1654ae6b) hasTracks = true;
      if (e.id == 0x1c53bb6b) {
        index = e;
      } else {
        await _readTop(e);
      }
      at = e.end;
    }
    for (final id in const [0x1549a966, 0x1654ae6b]) {
      final position = _positions[id];
      if (id == 0x1654ae6b ? hasTracks : _duration > 0) continue;
      if (position != null) await _readTop(await _reader.element(position));
    }
    if (index != null) cues = _readCues(await _reader.body(index));
    if (cues.isEmpty && _positions[0x1c53bb6b] != null) {
      final e = await _reader.element(_positions[0x1c53bb6b]!);
      if (e.id == 0x1c53bb6b) cues = _readCues(await _reader.body(e));
    }
    if (cues.isEmpty) throw const CastUnsupported('no index');
    for (final cue in cues..sort((a, b) => a.time.compareTo(b.time))) {
      if (_segments.isEmpty ||
          (cue.time - _segments.last.time) / _rate >= _minSegment) {
        _segments.add(cue);
      }
    }
  }

  Future<void> _readTop(_Element e) async {
    switch (e.id) {
      case 0x114d9b74: // SeekHead
        for (final seek in _children(await _reader.body(e))) {
          if (seek.$1 != 0x4dbb) continue; // A checksum may come first.
          final parts = {for (final c in _children(seek.$2)) c.$1: c.$2};
          final id = parts[0x53ab];
          final position = parts[0x53ac];
          if (id != null && position != null) {
            _positions[_uint(id)] = _segmentStart + _uint(position);
          }
        }
      case 0x1549a966: // Info
        final parts = {
          for (final c in _children(await _reader.body(e))) c.$1: c.$2,
        };
        final scale = parts[0x2ad7b1];
        _rate = 1e9 / (scale == null ? 1000000 : _uint(scale));
        final duration = parts[0x4489];
        if (duration != null) _duration = _float(duration) / _rate;
      case 0x1654ae6b: // Tracks
        for (final (id, body) in _children(await _reader.body(e))) {
          if (id == 0xae) _tracks.add(_Track.parse(body));
        }
    }
  }

  List<({int time, int offset})> _readCues(Uint8List body) {
    final video = _tracks.where((t) => t.type == 1).firstOrNull?.number;
    final cues = <({int time, int offset})>[];
    for (final (id, point) in _children(body)) {
      if (id != 0xbb) continue;
      int? time;
      int? offset;
      for (final (id, part) in _children(point)) {
        if (id == 0xb3) time = _uint(part);
        if (id != 0xb7) continue;
        final place = {for (final c in _children(part)) c.$1: c.$2};
        if (place[0xf7] != null && _uint(place[0xf7]!) == video) {
          offset = _uint(place[0xf1]!);
        }
      }
      if (time != null && offset != null) {
        cues.add((time: time, offset: _segmentStart + offset));
      }
    }
    return cues;
  }

  Future<void> _chooseTracks(int? audioTrack) async {
    final video = _tracks.where((t) => t.type == 1).firstOrNull;
    if (video == null ||
        !video.isReadable ||
        video.private.isEmpty ||
        !const {'V_MPEG4/ISO/AVC', 'V_MPEGH/ISO/HEVC'}.contains(video.codec)) {
      throw CastUnsupported(video?.codec ?? 'no video');
    }
    _video = video;
    final sounds = _tracks.where((t) => t.type == 2).toList();
    final playable = sounds.where((t) => t.isReadable && t.isApple).toList();
    if (playable.isEmpty) {
      if (sounds.isEmpty) return;
      throw CastUnsupported(sounds.first.codec);
    }
    // The one being listened to, or another dub in its language when Apple
    // does not take that one's format.
    final wanted = audioTrack == null ? null : sounds.elementAtOrNull(audioTrack - 1);
    final audio = playable.where((t) => t == wanted).firstOrNull ??
        playable.where((t) => t.language == wanted?.language).firstOrNull ??
        playable.where((t) => t.isDefault).firstOrNull ??
        playable.first;
    _audio = audio;
    playableAudio = [for (final t in playable) sounds.indexOf(t) + 1];
    chosenAudio = sounds.indexOf(audio) + 1;
    // Dolby is described by its own frames, not by the file.
    if (!audio.codec.startsWith('A_AAC')) {
      await _walk(_segments.first.offset, (track, _, __, frames) {
        if (track != audio.number || frames.isEmpty) return true;
        audio.private = _dolbyConfig(audio, frames.first);
        return false;
      });
      if (audio.private.isEmpty) throw CastUnsupported(audio.codec);
    }
  }

  /// Goes through the blocks from the cluster at [offset], in file order,
  /// until [onBlock] returns false.
  Future<void> _walk(
    int offset,
    bool Function(int track, int time, bool isKey, List<Uint8List> frames)
        onBlock, {
    _Reader? from,
  }) async {
    final reader = from ?? _reader;
    var at = offset;
    var clusterTime = 0;
    while (at < _segmentEnd) {
      final _Element e;
      try {
        e = await reader.element(at);
      } on RangeError {
        return; // The end of the file.
      }
      switch (e.id) {
        case 0x1f43b675: // Cluster: go into it
          at = e.start;
          continue;
        case 0xe7:
          clusterTime = _uint(await reader.body(e));
        case 0xa3 || 0xa0:
          var body = await reader.body(e);
          var isKey = false;
          if (e.id == 0xa0) {
            Uint8List? block;
            isKey = true;
            for (final (id, part) in _children(body)) {
              if (id == 0xa1) block = part;
              if (id == 0xfb) isKey = false;
            }
            if (block == null) break;
            body = block;
          }
          final (number, length) = _vint(body, 0, keepMarker: false);
          final track = _tracks.where((t) => t.number == number).firstOrNull;
          if (track == null || body.length < length + 3) break;
          final time = clusterTime +
              ByteData.sublistView(body).getInt16(length);
          final flags = body[length + 2];
          if (e.id == 0xa3) isKey = flags & 0x80 != 0;
          final frames = _unlace(body, length + 3, (flags >> 1) & 3);
          if (!onBlock(
            number,
            time,
            isKey,
            track.stripped.isEmpty
                ? frames
                : [
                    for (final f in frames)
                      Uint8List.fromList([...track.stripped, ...f]),
                  ],
          )) {
            return;
          }
      }
      if (e.size == null) return;
      at = e.end;
    }
  }

  /// Several frames may share one block, their sizes written in front.
  static List<Uint8List> _unlace(Uint8List b, int start, int lacing) {
    if (lacing == 0) return [Uint8List.sublistView(b, start)];
    final count = b[start] + 1;
    var at = start + 1;
    final sizes = <int>[];
    if (lacing == 2) {
      final each = (b.length - at) ~/ count;
      sizes.addAll(List.filled(count - 1, each));
    } else if (lacing == 1) {
      for (var i = 0; i < count - 1; i++) {
        var size = 0;
        int byte;
        do {
          byte = b[at++];
          size += byte;
        } while (byte == 255);
        sizes.add(size);
      }
    } else {
      for (var i = 0; i < count - 1; i++) {
        final (value, length) = _vint(b, at, keepMarker: false);
        at += length;
        // After the first, each is the difference from the one before.
        sizes.add(i == 0
            ? value
            : sizes.last + value - ((1 << (7 * length - 1)) - 1));
      }
    }
    final frames = <Uint8List>[];
    for (final size in sizes) {
      frames.add(Uint8List.sublistView(b, at, at + size));
      at += size;
    }
    return frames..add(Uint8List.sublistView(b, at));
  }

  // ── Writing the stream ────────────────────────────────────────────────

  String get playlist {
    double length(int i) {
      final end = i + 1 < _segments.length
          ? _segments[i + 1].time / _rate
          : max(_duration, _segments[i].time / _rate + 0.1);
      return end - _segments[i].time / _rate;
    }

    final lengths = [for (var i = 0; i < _segments.length; i++) length(i)];
    return [
      '#EXTM3U',
      '#EXT-X-VERSION:7',
      '#EXT-X-TARGETDURATION:${lengths.reduce(max).ceil()}',
      '#EXT-X-PLAYLIST-TYPE:VOD',
      '#EXT-X-MAP:URI="init.mp4"',
      for (final (i, seconds) in lengths.indexed) ...[
        '#EXTINF:${seconds.toStringAsFixed(3)},',
        '$i.m4s',
      ],
      '#EXT-X-ENDLIST',
      '',
    ].join('\n');
  }

  /// Segment [index], and the one after it made ready meanwhile: a source far
  /// away takes a while to answer, and the film must not wait for it each time.
  Future<Uint8List> segment(int index) {
    final wanted = _prepare(index);
    wanted.then((_) {
      if (index + 1 < _segments.length &&
          !_isClosed &&
          _sizeOf(index) + _sizeOf(index + 1) <= _keptBytes) {
        _prepare(index + 1).ignore();
      }
    }).ignore();
    return wanted;
  }

  Future<Uint8List> _prepare(int index) {
    final segment = _made.remove(index) ?? _readSegment(index);
    _made[index] = segment;
    // One that failed is to be tried again, not remembered.
    segment.then((_) {}, onError: (Object _) {
      if (identical(_made[index], segment)) _made.remove(index);
    });
    while (_made.length > _keptSegments ||
        (_made.length > 1 &&
            _made.keys.fold(0, (sum, i) => sum + _sizeOf(i)) > _keptBytes)) {
      _made.remove(_made.keys.first);
    }
    return segment;
  }

  /// What segment [index] takes, near enough: what there is of the file up to
  /// the next. The last one is taken for as long as the one before it.
  int _sizeOf(int index) {
    final i = min(index, _segments.length - 2);
    return i < 0 ? 0 : _segments[i + 1].offset - _segments[i].offset;
  }

  /// Nobody is watching any more.
  void close() {
    _isClosed = true;
    _made.clear();
  }

  /// Segment [index]: from its key picture up to the next segment's, taking
  /// the sound that lies between them in the file. So none is lost or sent
  /// twice, whatever the file's way of interleaving.
  Future<Uint8List> _readSegment(int index) async {
    final from = _segments[index];
    final until =
        index + 1 < _segments.length ? _segments[index + 1].time : null;
    final pictures = <({int time, bool isKey, Uint8List data})>[];
    final sounds = <Uint8List>[];
    int? soundTime;
    var hasStarted = index == 0;
    // Its own reader: two segments read at once would keep taking the bite
    // from each other. It knows how far it goes, so a segment is a request or
    // two and not one for every megabyte.
    final reader = _Reader(
      _reader.read,
      until: index + 1 < _segments.length ? _segments[index + 1].offset : null,
    );
    await _walk(from.offset, from: reader, (track, time, isKey, frames) {
      if (track == _video.number) {
        if (isKey && time >= from.time) hasStarted = true;
        if (isKey && until != null && time >= until) return false;
        if (hasStarted && (pictures.isNotEmpty || isKey)) {
          pictures.add((time: time, isKey: isKey, data: frames.first));
        }
      } else if (hasStarted && track == _audio?.number) {
        soundTime ??= time;
        sounds.addAll(frames);
      }
      return true;
    });
    final audio = _audio;
    var start = audio == null
        ? 0
        : (((soundTime ?? from.time) / _rate + _audioDelay) * audio.sampleRate)
            .round();
    // Given sooner, the first would have to be heard before the film starts.
    if (audio != null && start < 0) {
      final lost = min(sounds.length, (-start / audio.frameSamples).ceil());
      sounds.removeRange(0, lost);
      start = max(0, start + lost * audio.frameSamples);
    }
    return _buildSegment(index, pictures, sounds, start);
  }

  Uint8List _buildSegment(
    int index,
    List<({int time, bool isKey, Uint8List data})> pictures,
    List<Uint8List> sounds,
    int soundTime,
  ) {
    // Pictures are stored in the order they are decoded and carry the time
    // they are shown. The sorted times serve as the clock for decoding, and
    // each picture says how far from it it is shown.
    final shown = [for (final p in pictures) p.time]..sort();
    final usual = (_video.frameSeconds ?? 1 / 24) * _rate;
    final video = _Writer();
    for (final (i, p) in pictures.indexed) {
      video
        ..u32(i + 1 < shown.length
            ? shown[i + 1] - shown[i]
            : max(1, usual.round()))
        ..u32(p.data.length)
        ..u32(p.isKey ? 0x02000000 : 0x01010000)
        ..u32(p.time - shown[i]);
    }
    final videoBytes = pictures.fold(0, (n, p) => n + p.data.length);

    Uint8List moof(int videoOffset) {
      Uint8List run(int count, int flags, int offset, List<int> table) =>
          _box('trun', [
            ..._be32(0x01000000 | flags),
            ..._be32(count),
            ..._be32(offset),
            ...table,
          ]);
      Uint8List header(int track, int time, [int? duration]) =>
          Uint8List.fromList([
            ..._box('tfhd', [
              ..._be32(0x020000 | (duration == null ? 0 : 0x8)),
              ..._be32(track),
              if (duration != null) ..._be32(duration),
            ]),
            ..._box('tfdt', [..._be32(0x01000000), ..._be64(max(0, time))]),
          ]);
      final audio = _audio;
      return _box('moof', [
        ..._box('mfhd', [..._be32(0), ..._be32(index + 1)]),
        if (pictures.isNotEmpty)
          ..._box('traf', [
            ...header(1, shown.first),
            ...run(pictures.length, 0xf01, videoOffset, video.bytes),
          ]),
        if (audio != null && sounds.isNotEmpty)
          ..._box('traf', [
            ...header(
              2,
              soundTime,
              audio.frameSamples,
            ),
            ...run(sounds.length, 0x201, videoOffset + videoBytes, [
              for (final s in sounds) ..._be32(s.length),
            ]),
          ]),
      ]);
    }

    final size = moof(0).length;
    final data = BytesBuilder(copy: false)
      ..add(moof(size + 8))
      ..add(_be32(8 +
          videoBytes +
          sounds.fold<int>(0, (n, s) => n + s.length)))
      ..add('mdat'.codeUnits);
    for (final p in pictures) {
      data.add(p.data);
    }
    sounds.forEach(data.add);
    return data.takeBytes();
  }

  Uint8List _buildInit() {
    final video = _video;
    final audio = _audio;
    const matrix = [
      0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, //
      0, 0, 0, 0, 0, 0, 0, 0, 0x40, 0, 0, 0,
    ];
    Uint8List track(
      int id,
      int rate,
      String handler,
      List<int> mediaHeader,
      List<int> entry, {
      int width = 0,
      int height = 0,
      bool isSound = false,
    }) =>
        _box('trak', [
          ..._box('tkhd', [
            ..._be32(3),
            ..._be32(0),
            ..._be32(0),
            ..._be32(id),
            ..._be32(0),
            ..._be32(0),
            ..._be64(0),
            ..._be32(0),
            ..._be32(isSound ? 0x01000000 : 0),
            ...matrix,
            ..._be32(width << 16),
            ..._be32(height << 16),
          ]),
          ..._box('mdia', [
            ..._box('mdhd', [
              ..._be32(0),
              ..._be64(0),
              ..._be32(rate),
              ..._be32(0),
              ..._be32(0x55c40000),
            ]),
            ..._box('hdlr', [
              ..._be32(0),
              ..._be32(0),
              ...handler.codeUnits,
              ...List.filled(13, 0),
            ]),
            ..._box('minf', [
              ...mediaHeader,
              ..._box('dinf', [
                ..._box('dref', [
                  ..._be32(0),
                  ..._be32(1),
                  ..._box('url ', _be32(1)),
                ]),
              ]),
              ..._box('stbl', [
                ..._box('stsd', [..._be32(0), ..._be32(1), ...entry]),
                ..._box('stts', _be64(0)),
                ..._box('stsc', _be64(0)),
                ..._box('stsz', [..._be64(0), ..._be32(0)]),
                ..._box('stco', _be64(0)),
              ]),
            ]),
          ]),
        ]);

    final isHevc = video.codec.contains('HEVC');
    final shown = video.displayWidth * video.height;
    final stored = video.displayHeight * video.width;
    final picture = _box(isHevc ? 'hvc1' : 'avc1', [
      ...List.filled(6, 0), 0, 1, //
      ...List.filled(16, 0),
      ..._be16(video.width), ..._be16(video.height),
      ..._be32(0x00480000), ..._be32(0x00480000), ..._be32(0), 0, 1,
      ...List.filled(32, 0), 0, 0x18, 0xff, 0xff,
      ..._box(isHevc ? 'hvcC' : 'avcC', video.private),
      // Pictures stored narrower than they are shown.
      if (shown > 0 && stored > 0 && (shown / stored - 1).abs() > 0.01)
        ..._box('pasp', [
          ..._be32(shown ~/ shown.gcd(stored)),
          ..._be32(stored ~/ shown.gcd(stored)),
        ]),
    ]);

    return Uint8List.fromList([
      ..._box('ftyp', [
        ...'iso6'.codeUnits, ..._be32(0), //
        ...'iso6mp41hlsf'.codeUnits,
      ]),
      ..._box('moov', [
        ..._box('mvhd', [
          ..._be32(0), ..._be64(0), ..._be32(1000), ..._be32(0), //
          ..._be32(0x00010000), ..._be32(0x01000000), ..._be64(0),
          ...matrix, ...List.filled(24, 0), ..._be32(3),
        ]),
        ...track(
          1,
          _rate.round(),
          'vide',
          _box('vmhd', [..._be32(1), ..._be64(0)]),
          picture,
          width: video.displayWidth,
          height: video.displayHeight,
        ),
        if (audio != null)
          ...track(
            2,
            audio.sampleRate,
            'soun',
            _box('smhd', _be64(0)),
            _soundEntry(audio),
            isSound: true,
          ),
        ..._box('mvex', [
          for (var id = 1; id <= (audio == null ? 1 : 2); id++)
            ..._box('trex', [
              ..._be32(0), ..._be32(id), ..._be32(1), //
              ..._be32(0), ..._be32(0), ..._be32(0),
            ]),
        ]),
      ]),
    ]);
  }

  static Uint8List _soundEntry(_Track audio) {
    final (name, config) = switch (audio.codec) {
      'A_AC3' => ('ac-3', _box('dac3', audio.private)),
      'A_EAC3' => ('ec-3', _box('dec3', audio.private)),
      _ => ('mp4a', _box('esds', [
          ..._be32(0),
          ..._descriptor(3, [
            0, 2, 0, //
            ..._descriptor(4, [
              0x40, 0x15, 0, 0, 0, ..._be32(0), ..._be32(0), //
              ..._descriptor(5, audio.private),
            ]),
            ..._descriptor(6, const [2]),
          ]),
        ])),
    };
    return _box(name, [
      ...List.filled(6, 0), 0, 1, ..._be64(0), //
      ..._be16(audio.channels), 0, 16, ..._be32(0),
      ..._be32(audio.sampleRate << 16),
      ...config,
    ]);
  }

  static List<int> _descriptor(int tag, List<int> body) =>
      [tag, 0x80, 0x80, 0x80, body.length, ...body];

  /// The description of a Dolby track, taken from the start of a frame.
  static Uint8List _dolbyConfig(_Track audio, Uint8List frame) {
    if (frame.length < 8 || frame[0] != 0x0b || frame[1] != 0x77) {
      return Uint8List(0);
    }
    var at = 16;
    int bits(int count) {
      var value = 0;
      for (var i = 0; i < count; i++, at++) {
        value = value << 1 | (frame[at >> 3] >> (7 - (at & 7))) & 1;
      }
      return value;
    }

    var packed = 0;
    var length = 0;
    void put(int value, int count) {
      packed = packed << count | value;
      length += count;
    }

    if (audio.codec == 'A_AC3') {
      at += 16; // checksum
      final rate = bits(2);
      final size = bits(6);
      final version = bits(5);
      final mode = bits(3);
      final channels = bits(3);
      if (channels & 1 != 0 && channels != 1) at += 2;
      if (channels & 4 != 0) at += 2;
      if (channels == 2) at += 2;
      final hasBass = bits(1);
      put(rate, 2);
      put(version, 5);
      put(mode, 3);
      put(channels, 3);
      put(hasBass, 1);
      put(size >> 1, 5);
      put(0, 5);
    } else {
      at += 5; // stream type and number
      final size = (bits(11) + 1) * 2;
      final rate = bits(2);
      final blocks = const [1, 2, 3, 6][bits(2)];
      final channels = bits(3);
      final hasBass = bits(1);
      final version = bits(5);
      audio.frameSamples = rate == 3 ? 1536 : blocks * 256;
      put(size * 8 * audio.sampleRate ~/ audio.frameSamples ~/ 1000, 13);
      put(0, 3);
      put(rate, 2);
      put(version, 5);
      put(0, 5);
      put(channels, 3);
      put(hasBass, 1);
      put(0, 8);
    }
    return Uint8List.fromList([
      for (var shift = length - 8; shift >= 0; shift -= 8) packed >> shift & 255,
    ]);
  }

  // ── Bytes ─────────────────────────────────────────────────────────────

  static List<int> _be16(int v) => [v >> 8 & 255, v & 255];
  static List<int> _be32(int v) =>
      [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];
  static List<int> _be64(int v) => [..._be32(v >> 32), ..._be32(v)];

  static Uint8List _box(String name, List<int> body) => Uint8List.fromList(
      [..._be32(body.length + 8), ...name.codeUnits, ...body]);
}

/// A number in Matroska's variable length, and how many bytes it took.
(int, int) _vint(Uint8List b, int at, {required bool keepMarker}) {
  final first = b[at];
  if (first == 0) throw const FormatException('bad Matroska number');
  var length = 1;
  while (first & (0x80 >> (length - 1)) == 0) {
    length++;
  }
  var value = keepMarker ? first : first & (0xff >> length);
  for (var i = 1; i < length; i++) {
    value = value << 8 | b[at + i];
  }
  return (value, length);
}

int _uint(Uint8List b) => b.fold(0, (value, byte) => value << 8 | byte);

double _float(Uint8List b) => switch (b.length) {
      4 => ByteData.sublistView(b).getFloat32(0),
      8 => ByteData.sublistView(b).getFloat64(0),
      _ => 0,
    };

List<(int, Uint8List)> _children(Uint8List body) {
  final found = <(int, Uint8List)>[];
  var at = 0;
  while (at < body.length) {
    final (id, idLength) = _vint(body, at, keepMarker: true);
    final (size, sizeLength) = _vint(body, at + idLength, keepMarker: false);
    final start = at + idLength + sizeLength;
    if (start + size > body.length) break;
    found.add((id, Uint8List.sublistView(body, start, start + size)));
    at = start + size;
  }
  return found;
}

class _Element {
  final int id;
  final int start;

  /// Null when the file was written without knowing it.
  final int? size;
  const _Element(this.id, this.start, this.size);

  int get end => start + (size ?? 0);
}

/// Reads forward through the file in large bites, so that going block by
/// block is not a request for each.
class _Reader {
  static const _bite = 1 << 20;

  /// As much as is asked for at once, for the sake of the phone's memory.
  static const _bigBite = 16 << 20;

  /// More than any index or picture; a damaged size must not ask for it.
  static const _maxBody = 64 << 20;

  final Future<Uint8List> Function(int start, int end) read;

  /// Where what is wanted ends, when that is known.
  final int? until;
  _Reader(this.read, {this.until});

  /// The last bite. Two segments read at once only make it less useful.
  ({int start, Uint8List bytes})? _held;

  Future<Uint8List> _take(int start, int length, {bool canBeShort = false}) async {
    var held = _held;
    if (held == null ||
        start < held.start ||
        start + length > held.start + held.bytes.length) {
      held = (
        start: start,
        bytes: await read(start, start + max(length, _biteAt(start))),
      );
      _held = held;
    }
    final from = start - held.start;
    final to = min(from + length, held.bytes.length);
    if (from >= held.bytes.length || (!canBeShort && to - from < length)) {
      throw RangeError('past the end of the file');
    }
    return Uint8List.sublistView(held.bytes, from, to);
  }

  /// The end is where the next segment's cluster starts, and its first picture
  /// is looked at too.
  int _biteAt(int start) => until == null
      ? _bite
      : (until! + _bite - start).clamp(_bite, _bigBite);

  Future<_Element> element(int at) async {
    final b = await _take(at, 12, canBeShort: true);
    final (id, idLength) = _vint(b, 0, keepMarker: true);
    final (size, sizeLength) = _vint(b, idLength, keepMarker: false);
    final isUnknown = size == (1 << (7 * sizeLength)) - 1;
    return _Element(id, at + idLength + sizeLength, isUnknown ? null : size);
  }

  Future<Uint8List> body(_Element e) {
    if ((e.size ?? 0) > _maxBody) throw const FormatException('too large');
    return _take(e.start, e.size ?? 0);
  }
}

class _Track {
  int number = 0;
  int type = 0;
  String codec = '';
  Uint8List private = Uint8List(0);
  String language = 'eng';
  bool isDefault = true;
  double? frameSeconds;
  int width = 0, height = 0, displayWidth = 0, displayHeight = 0;
  int sampleRate = 8000;
  int channels = 1;

  /// Sound samples in one frame.
  int frameSamples = 1024;

  /// Bytes every frame starts with, left out of the file to save room.
  Uint8List stripped = Uint8List(0);

  /// False for one packed or encrypted in a way not undone here.
  bool isReadable = true;

  bool get isApple =>
      codec == 'A_AC3' ||
      codec == 'A_EAC3' ||
      (codec.startsWith('A_AAC') && private.isNotEmpty);

  static _Track parse(Uint8List body) {
    final t = _Track();
    String text(Uint8List b) =>
        String.fromCharCodes(b.where((c) => c != 0)).trim();
    for (final (id, part) in _children(body)) {
      switch (id) {
        case 0xd7:
          t.number = _uint(part);
        case 0x83:
          t.type = _uint(part);
        case 0x86:
          t.codec = text(part);
        case 0x63a2:
          t.private = Uint8List.fromList(part);
        case 0x22b59c || 0x22b59d:
          t.language = text(part).toLowerCase();
        case 0x88:
          t.isDefault = _uint(part) == 1;
        case 0x23e383:
          t.frameSeconds = _uint(part) / 1e9;
        case 0xe0:
          for (final (id, v) in _children(part)) {
            switch (id) {
              case 0xb0:
                t.width = _uint(v);
              case 0xba:
                t.height = _uint(v);
              case 0x54b0:
                t.displayWidth = _uint(v);
              case 0x54ba:
                t.displayHeight = _uint(v);
            }
          }
        case 0xe1:
          for (final (id, v) in _children(part)) {
            if (id == 0xb5) t.sampleRate = _float(v).round();
            if (id == 0x9f) t.channels = _uint(v);
          }
        case 0x6d80:
          for (final (id, encoding) in _children(part)) {
            if (id != 0x6240) continue;
            for (final (id, how) in _children(encoding)) {
              if (id == 0x5035) t.isReadable = false;
              if (id != 0x5034) continue;
              final parts = {for (final c in _children(how)) c.$1: c.$2};
              final method = parts[0x4254];
              if (method != null && _uint(method) == 3) {
                t.stripped = Uint8List.fromList(parts[0x4255] ?? const []);
              } else {
                t.isReadable = false;
              }
            }
          }
      }
    }
    if (t.displayWidth == 0) t.displayWidth = t.width;
    if (t.displayHeight == 0) t.displayHeight = t.height;
    if (t.codec == 'A_AC3' || t.codec == 'A_EAC3') t.frameSamples = 1536;
    return t;
  }
}

class _Writer {
  final BytesBuilder _data = BytesBuilder();
  void u32(int v) => _data.add(MkvHls._be32(v));
  Uint8List get bytes => _data.toBytes();
}
