import 'dart:typed_data';

/// Finds what has to be changed in an MP4 for Apple's players to show it.
///
/// HEVC pictures go in an MP4 under two names: `hvc1`, and `hev1` when what is
/// needed to decode them may come among the pictures too. Apple's players only
/// take the first, and refuse the second without looking further, though most
/// of those files would do under either. Dolby Vision has the same pair.
abstract final class Mp4Names {
  static const _apples = {'hev1': 'hvc1', 'dvhe': 'dvh1'};
  static const _holders = {'moov', 'trak', 'mdia', 'minf', 'stbl'};

  /// More than any file has before and inside its index.
  static const _maxBoxes = 2000;

  /// What is read at once: many boxes are a few bytes from each other.
  static const _bite = 128 << 10;

  /// The bytes to give in place of those of the file, by where they are.
  /// [read] gives the bytes from `start` to `end`, fewer at the file's end.
  static Future<Map<int, int>> changes(
    Future<Uint8List> Function(int start, int end) read,
  ) async {
    final found = <int, int>{};
    var heldAt = 0;
    var held = Uint8List(0);
    var boxes = 0;

    Future<ByteData> take(int at, int length) async {
      if (at < heldAt || at + length > heldAt + held.length) {
        held = await read(at, at + _bite);
        heldAt = at;
      }
      final from = at - heldAt;
      final to = (from + length).clamp(from, held.length);
      return ByteData.sublistView(held, from, to);
    }

    /// Goes through the boxes from [at] to [end]; true once the index is read.
    Future<bool> walk(int at, int? end, {bool isSamples = false}) async {
      while ((end == null || at + 8 <= end) && boxes++ < _maxBoxes) {
        final head = await take(at, 16);
        if (head.lengthInBytes < 8) return false;
        final name = String.fromCharCodes([
          for (var i = 4; i < 8; i++) head.getUint8(i),
        ]);
        var size = head.getUint32(0);
        var start = at + 8;
        if (size == 1 && head.lengthInBytes == 16) {
          size = head.getUint64(8);
          start = at + 16;
        }
        if (isSamples) {
          final better = _apples[name];
          for (var i = 0; better != null && i < 4; i++) {
            if (better.codeUnitAt(i) != name.codeUnitAt(i)) {
              found[at + 4 + i] = better.codeUnitAt(i);
            }
          }
        } else if (name == 'stsd') {
          // A version and a count come before what it holds.
          await walk(start + 8, at + size, isSamples: true);
        } else if (_holders.contains(name)) {
          await walk(start, size == 0 ? end : at + size);
          if (name == 'moov') return true;
        }
        if (size < 8) return false; // To the end of the file, or damaged.
        at += size;
      }
      return false;
    }

    await walk(0, null);
    return found;
  }

  /// [bytes], which come from [at] in the file, with [changes] made.
  static List<int> apply(List<int> bytes, int at, Map<int, int> changes) {
    final here = {
      for (final MapEntry(:key, :value) in changes.entries)
        if (key >= at && key < at + bytes.length) key - at: value,
    };
    if (here.isEmpty) return bytes;
    final changed = Uint8List.fromList(bytes);
    here.forEach((i, value) => changed[i] = value);
    return changed;
  }
}
