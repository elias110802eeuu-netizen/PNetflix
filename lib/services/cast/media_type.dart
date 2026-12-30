import 'dart:convert';

/// The type of a video by its first bytes, or null when they say nothing.
///
/// A torrent's address carries no file name, so going by the address called
/// every one an MP4 and receivers picked the wrong reader.
String? mediaTypeOf(List<int> head) {
  bool at(int offset, List<int> bytes) {
    if (head.length < offset + bytes.length) return false;
    for (var i = 0; i < bytes.length; i++) {
      if (head[offset + i] != bytes[i]) return false;
    }
    return true;
  }

  if (at(0, const [0x1a, 0x45, 0xdf, 0xa3])) {
    final text = latin1.decode(head.take(64).toList());
    return text.contains('webm') ? 'video/webm' : 'video/x-matroska';
  }
  if (at(4, ascii.encode('ftyp'))) return 'video/mp4';
  if (at(0, ascii.encode('RIFF')) && at(8, ascii.encode('AVI '))) {
    return 'video/x-msvideo';
  }
  if (at(0, ascii.encode('#EXTM3U')) ||
      at(3, ascii.encode('#EXTM3U'))) {
    return 'application/x-mpegurl';
  }
  if (at(0, const [0x47]) && (head.length < 189 || head[188] == 0x47)) {
    return 'video/mp2t';
  }
  return null;
}
