import 'dart:convert';
import 'dart:typed_data';

/// Apple's binary property lists, which AirPlay speaks in: maps, lists, text,
/// numbers, booleans and bytes.
Uint8List encodeBplist(Object value) {
  final objects = <Object>[];
  final children = <int, List<int>>{};
  int add(Object v) {
    final index = objects.length;
    objects.add(v);
    if (v is Map) {
      final keys = [for (final k in v.keys) add(k as String)];
      final values = [for (final x in v.values) add(x as Object)];
      children[index] = [...keys, ...values];
    } else if (v is List && v is! Uint8List) {
      children[index] = [for (final x in v) add(x as Object)];
    }
    return index;
  }

  add(value);
  final refSize = objects.length < 256 ? 1 : 2;
  final out = BytesBuilder()..add(ascii.encode('bplist00'));
  final offsets = <int>[];

  void number(int v, int size) {
    for (var shift = (size - 1) * 8; shift >= 0; shift -= 8) {
      out.addByte(v >> shift & 255);
    }
  }

  void integer(int v) {
    final size = v < 0 || v > 0xffffffff ? 8 : (v > 0xffff ? 4 : (v > 255 ? 2 : 1));
    out.addByte(0x10 | const {1: 0, 2: 1, 4: 2, 8: 3}[size]!);
    number(v, size);
  }

  void marker(int type, int count) {
    if (count < 15) {
      out.addByte(type | count);
    } else {
      out.addByte(type | 15);
      integer(count);
    }
  }

  for (final (i, v) in objects.indexed) {
    offsets.add(out.length);
    switch (v) {
      case bool():
        out.addByte(v ? 9 : 8);
      case int():
        integer(v);
      case double():
        out
          ..addByte(0x23)
          ..add((ByteData(8)..setFloat64(0, v)).buffer.asUint8List());
      case Uint8List():
        marker(0x40, v.length);
        out.add(v);
      case String():
        if (v.codeUnits.every((c) => c < 128)) {
          marker(0x50, v.length);
          out.add(ascii.encode(v));
        } else {
          marker(0x60, v.length);
          for (final unit in v.codeUnits) {
            number(unit, 2);
          }
        }
      case Map():
        marker(0xd0, v.length);
        for (final c in children[i]!) {
          number(c, refSize);
        }
      case List():
        marker(0xa0, v.length);
        for (final c in children[i]!) {
          number(c, refSize);
        }
      default:
        throw ArgumentError.value(v, 'value', 'not for a property list');
    }
  }
  final table = out.length;
  for (final offset in offsets) {
    number(offset, 4);
  }
  out.add([0, 0, 0, 0, 0, 0, 4, refSize]);
  number(objects.length, 8);
  number(0, 8);
  number(table, 8);
  return out.toBytes();
}

/// Null when [b] is not a property list. Numbers that are dates or ids come
/// out as plain numbers.
Object? decodeBplist(Uint8List b) {
  if (b.length < 40 || ascii.decode(b.sublist(0, 6), allowInvalid: true) != 'bplist') {
    return null;
  }
  int read(int at, int size) {
    var v = 0;
    for (var i = 0; i < size; i++) {
      v = v << 8 | b[at + i];
    }
    return v;
  }

  final end = b.length - 32;
  final offsetSize = b[end + 6];
  final refSize = b[end + 7];
  final root = read(end + 16, 8);
  final table = read(end + 24, 8);

  Object? object(int index, int depth) {
    if (depth > 32) throw const FormatException('too deep');
    var at = read(table + index * offsetSize, offsetSize);
    final type = b[at] & 0xf0;
    final low = b[at] & 0x0f;
    at++;
    var count = low;
    if (low == 15 && type >= 0x40) {
      final size = 1 << (b[at] & 0x0f);
      count = read(at + 1, size);
      at += 1 + size;
    }
    Object? child(int i) => object(read(at + i * refSize, refSize), depth + 1);
    switch (type) {
      case 0x00:
        return switch (low) { 8 => false, 9 => true, _ => null };
      case 0x10 || 0x80:
        final size = type == 0x80 ? low + 1 : 1 << low;
        // Only the lower half of a 128-bit number means anything here.
        return size > 8 ? read(at + size - 8, 8) : read(at, size);
      case 0x20 || 0x30:
        final data = ByteData.sublistView(b, at);
        return low == 2 ? data.getFloat32(0) : data.getFloat64(0);
      case 0x40:
        return Uint8List.sublistView(b, at, at + count);
      case 0x50:
        return latin1.decode(b.sublist(at, at + count));
      case 0x60:
        return String.fromCharCodes(
          [for (var i = 0; i < count; i++) read(at + i * 2, 2)],
        );
      case 0xa0 || 0xc0:
        return [for (var i = 0; i < count; i++) child(i)];
      case 0xd0:
        return {
          for (var i = 0; i < count; i++) '${child(i)}': child(count + i),
        };
    }
    throw FormatException('unknown object $type');
  }

  try {
    return object(root, 0);
  } on RangeError {
    return null;
  } on FormatException {
    return null;
  }
}
