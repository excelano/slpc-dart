// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:typed_data';

import 'package:slpc/src/crc32.dart';

/// A ZIP of stored members, built the plain way, for cases the corpus does
/// not carry.
Uint8List storedZip(Map<String, String> members) {
  final out = BytesBuilder();
  final directory = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, v >> 8 & 0xFF]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, v >> 8 & 0xFF, v >> 16 & 0xFF, v >> 24 & 0xFF]);

  members.forEach((name, text) {
    final n = utf8.encode(name);
    final data = utf8.encode(text);
    final crc = (Crc32()..add(data)).value;
    final offset = out.length;
    u32(out, 0x04034B50);
    for (final v in [20, 0x800, 0, 0, 0]) {
      u16(out, v);
    }
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, n.length);
    u16(out, 0);
    out.add(n);
    out.add(data);

    u32(directory, 0x02014B50);
    for (final v in [0x031E, 20, 0x800, 0, 0, 0]) {
      u16(directory, v);
    }
    u32(directory, crc);
    u32(directory, data.length);
    u32(directory, data.length);
    for (final v in [n.length, 0, 0, 0, 0]) {
      u16(directory, v);
    }
    u32(directory, 0x81A40000);
    u32(directory, offset);
    directory.add(n);
  });

  final start = out.length;
  final size = directory.length;
  out.add(directory.takeBytes());
  u32(out, 0x06054B50);
  for (final v in [0, 0, members.length, members.length]) {
    u16(out, v);
  }
  u32(out, size);
  u32(out, start);
  u16(out, 0);
  return out.takeBytes();
}
