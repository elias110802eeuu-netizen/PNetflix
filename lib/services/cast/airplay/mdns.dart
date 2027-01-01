import 'dart:convert';
import 'dart:typed_data';

/// What a device says of a service it offers.
class MdnsService {
  final String name;
  final int? port;
  final Map<String, String> about;
  const MdnsService(this.name, this.port, this.about);
}

/// The way devices of a home network announce what they do (Bonjour).
///
/// Asked from a port other than the usual one, they answer to who asked and
/// not to everybody, and so it needs none of the permits Android wants for
/// listening to what is said to all.
abstract final class Mdns {
  static const group = '224.0.0.251';
  static const port = 5353;

  static Uint8List question(String service) {
    final out = BytesBuilder()..add([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    for (final label in service.split('.')) {
      final bytes = utf8.encode(label);
      out
        ..addByte(bytes.length)
        ..add(bytes);
    }
    // The end of the name, a pointer to services, and "answer me alone".
    out.add([0, 0, 12, 0x80, 1]);
    return out.toBytes();
  }

  /// The [service]s in an answer. None when [b] is anything else.
  static List<MdnsService> read(Uint8List b, String service) {
    try {
      return _read(b, service);
    } on RangeError {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  static List<MdnsService> _read(Uint8List b, String service) {
    final data = ByteData.sublistView(b);
    var at = 12;
    for (var i = data.getUint16(4); i > 0; i--) {
      at = _name(b, at).$2 + 4;
    }
    final names = <String>{};
    // The same name may come in capitals in one place and not in another.
    final owners = <String, String>{};
    final ports = <String, int>{};
    final texts = <String, Map<String, String>>{};
    final records =
        data.getUint16(6) + data.getUint16(8) + data.getUint16(10);
    for (var i = 0; i < records && at < b.length; i++) {
      final (owner, end) = _name(b, at);
      final type = data.getUint16(end);
      final start = end + 10;
      at = start + data.getUint16(end + 8);
      switch (type) {
        case 12 when _isSame(owner, service):
          names.add(_name(b, start).$1);
        case 33:
          owners[owner.toLowerCase()] = owner;
          ports[owner.toLowerCase()] = data.getUint16(start + 4);
        case 16:
          owners[owner.toLowerCase()] = owner;
          texts[owner.toLowerCase()] = _text(b, start, at);
      }
    }
    // Some leave out the pointer when asked on their own.
    final ending = '.$service'.toLowerCase();
    final pointed = {for (final name in names) name.toLowerCase()};
    for (final MapEntry(:key, :value) in owners.entries) {
      if (key.endsWith(ending) && !pointed.contains(key)) names.add(value);
    }
    return [
      for (final full in names)
        if (full.length > ending.length)
          MdnsService(
            full.substring(0, full.length - ending.length),
            ports[full.toLowerCase()],
            texts[full.toLowerCase()] ?? const {},
          ),
    ];
  }

  static bool _isSame(String a, String b) =>
      a.toLowerCase() == b.toLowerCase();

  /// The name at [at] and where what follows it begins. Names may go on
  /// somewhere else in the message.
  static (String, int) _name(Uint8List b, int at) {
    final labels = <String>[];
    int? after;
    for (var jumps = 0; b[at] != 0;) {
      final length = b[at];
      if (length >= 0xc0) {
        if (++jumps > 16) throw const FormatException('a name in circles');
        after ??= at + 2;
        at = (length & 0x3f) << 8 | b[at + 1];
      } else {
        labels.add(utf8.decode(
          b.sublist(at + 1, at + 1 + length),
          allowMalformed: true,
        ));
        at += 1 + length;
      }
    }
    return (labels.join('.'), after ?? at + 1);
  }

  static Map<String, String> _text(Uint8List b, int at, int end) {
    final values = <String, String>{};
    while (at < end) {
      final entry = utf8.decode(
        b.sublist(at + 1, at + 1 + b[at]),
        allowMalformed: true,
      );
      final equals = entry.indexOf('=');
      if (equals > 0) {
        values[entry.substring(0, equals).toLowerCase()] =
            entry.substring(equals + 1);
      }
      at += 1 + b[at];
    }
    return values;
  }
}
