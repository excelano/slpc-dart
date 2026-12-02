// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'cp437.dart';
import 'crc32.dart';
import 'limits.dart';
import 'problems.dart';
import 'source.dart';

// One parser reads both the member list and the member bytes. Two parsers
// that resolve a directory differently let a container be validated over one
// set of members and served from another; with one there is nothing to split.

const _eocdSignature = 0x06054B50;
const _zip64LocatorSignature = 0x07064B50;
const _zip64EocdSignature = 0x06064B50;
const _centralSignature = 0x02014B50;
const _localSignature = 0x04034B50;

const _eocdLength = 22;
const _maxEocdSearch = _eocdLength + 0xFFFF;

enum EntryKind { regular, directory, symlink, other }

class Entry {
  Entry._({
    required this.nameBytes,
    required this.utf8Flag,
    required this.name,
    required this.kind,
    required this.flags,
    required this.method,
    required this.crc,
    required this.compressedSize,
    required this.size,
    required this.localOffset,
  });

  final Uint8List nameBytes;
  final bool utf8Flag;

  /// The name decoded as §2.1 says, or null where a name flagged UTF-8 is not
  /// UTF-8 and so has no decoding and equals nothing.
  final String? name;

  final EntryKind kind;
  final int flags;
  final int method;
  final int crc;
  final int compressedSize;
  final int size;
  final int localOffset;

  bool get encrypted => flags & 1 != 0;

  bool get supportedMethod => method == 0 || method == 8;
}

int _u16(Uint8List b, int at) => b[at] | b[at + 1] << 8;

int _u32(Uint8List b, int at) => _u16(b, at) | _u16(b, at + 2) << 16;

int _u64(Uint8List b, int at) => _u32(b, at) + _u32(b, at + 4) * 0x100000000;

class Archive {
  Archive._(this._source, this.entries, this._directoryStart);

  final ByteSource _source;
  final List<Entry> entries;
  final int _directoryStart;

  static Archive read(ByteSource source, Limits limits) {
    try {
      return _read(source, limits);
    } on RangeError {
      throw const NotAContainer('the archive ends before its own records say it does');
    }
  }

  static Archive _read(ByteSource source, Limits limits) {
    final end = source.length;
    if (end < _eocdLength) {
      throw const NotAContainer('not a ZIP archive');
    }
    final window = end < _maxEocdSearch ? end : _maxEocdSearch;
    final from = end - window;
    final tail = source.read(from, window);

    var at = -1;
    for (var i = tail.length - _eocdLength; i >= 0; i--) {
      if (_u32(tail, i) == _eocdSignature) {
        at = i;
        break;
      }
    }
    if (at < 0) {
      throw const NotAContainer('not a ZIP archive: no end of central directory record');
    }

    final thisDisk = _u16(tail, at + 4);
    final directoryDisk = _u16(tail, at + 6);
    final here = _u16(tail, at + 8);
    var count = _u16(tail, at + 10);
    var size = _u32(tail, at + 12);
    var offset = _u32(tail, at + 16);
    final commentLength = _u16(tail, at + 20);
    final eocdStart = from + at;

    if (eocdStart + _eocdLength + commentLength != end) {
      throw const NotAContainer('the end of central directory record does not end the file');
    }
    if (here != count) {
      throw NotAContainer(
        'the end of central directory record says $here entries on this disk '
        'and $count in total; a container is a single-disk archive',
      );
    }
    if (thisDisk != 0 || directoryDisk != 0) {
      throw const NotAContainer(
        'the archive is split across disks; a container is a single-disk archive',
      );
    }

    var directoryEnd = eocdStart;
    if (at >= 20 && _u32(tail, at - 20) == _zip64LocatorSignature) {
      final zipAt = _u64(tail, at - 20 + 8);
      final locatorDisk = _u32(tail, at - 20 + 4);
      final disks = _u32(tail, at - 20 + 16);
      final record = source.read(zipAt, 56);
      if (_u32(record, 0) != _zip64EocdSignature) {
        throw const NotAContainer('the Zip64 locator does not point at a Zip64 record');
      }
      final zDisk = _u32(record, 16);
      final zDirectoryDisk = _u32(record, 20);
      final zHere = _u64(record, 24);
      final zCount = _u64(record, 32);
      final zSize = _u64(record, 40);
      final zOffset = _u64(record, 48);
      if (zHere != zCount || zDisk != 0 || zDirectoryDisk != 0 || locatorDisk != 0 || disks != 1) {
        throw const NotAContainer('the Zip64 record describes more than one disk');
      }
      // §2.1: where both records are present they must agree. A field the
      // plain record leaves at its sentinel defers to the Zip64 one.
      final agree =
          (count == 0xFFFF || count == zCount) &&
          (size == 0xFFFFFFFF || size == zSize) &&
          (offset == 0xFFFFFFFF || offset == zOffset);
      if (!agree) {
        throw const NotAContainer(
          'the Zip64 record and the end of central directory record disagree about the directory',
        );
      }
      count = zCount;
      size = zSize;
      offset = zOffset;
      directoryEnd = zipAt;
    }

    if (offset + size != directoryEnd) {
      throw const NotAContainer(
        'the central directory does not lie where the end of central directory record places it',
      );
    }
    if (count > limits.members) {
      throw LimitExceeded(
        'the archive holds $count members, more than the ${limits.members} this reader allows',
      );
    }

    final directory = source.read(offset, size);
    final entries = <Entry>[];
    var p = 0;
    for (var i = 0; i < count; i++) {
      if (p + 46 > directory.length || _u32(directory, p) != _centralSignature) {
        throw const NotAContainer('the central directory ends before it says it does');
      }
      final versionMadeBy = _u16(directory, p + 4);
      final flags = _u16(directory, p + 8);
      final method = _u16(directory, p + 10);
      final crc = _u32(directory, p + 16);
      var compressedSize = _u32(directory, p + 20);
      var uncompressedSize = _u32(directory, p + 24);
      final nameLength = _u16(directory, p + 28);
      final extraLength = _u16(directory, p + 30);
      final commentLength = _u16(directory, p + 32);
      final external = _u32(directory, p + 38);
      var localOffset = _u32(directory, p + 42);
      final nameStart = p + 46;
      final extraStart = nameStart + nameLength;
      final next = extraStart + extraLength + commentLength;
      if (next > directory.length) {
        throw const NotAContainer('the central directory ends before it says it does');
      }
      final nameBytes = Uint8List.fromList(directory.sublist(nameStart, extraStart));
      final extra = Uint8List.sublistView(directory, extraStart, extraStart + extraLength);

      var e = 0;
      while (e + 4 <= extra.length) {
        final tag = _u16(extra, e);
        final length = _u16(extra, e + 2);
        final body = e + 4;
        if (body + length > extra.length) break;
        if (tag == 0x7075) {
          throw const NotAContainer(
            'a member carries extra field 0x7075, which replaces the name '
            'recorded for it; a container\'s members are named once (§2.1)',
          );
        }
        if (tag == 0x0001) {
          var z = body;
          int take() {
            if (z + 8 > body + length) {
              throw const NotAContainer(
                'a Zip64 extra field is shorter than the sizes it stands for',
              );
            }
            final v = _u64(extra, z);
            z += 8;
            return v;
          }

          if (uncompressedSize == 0xFFFFFFFF) uncompressedSize = take();
          if (compressedSize == 0xFFFFFFFF) compressedSize = take();
          if (localOffset == 0xFFFFFFFF) localOffset = take();
        }
        e = body + length;
      }

      final utf8Flag = flags & (1 << 11) != 0;
      String? name;
      if (utf8Flag) {
        try {
          name = utf8.decode(nameBytes);
        } on FormatException {
          name = null;
        }
      } else {
        name = decodeCp437(nameBytes);
      }

      entries.add(
        Entry._(
          nameBytes: nameBytes,
          utf8Flag: utf8Flag,
          name: name,
          kind: _kind(versionMadeBy >> 8, external, name),
          flags: flags,
          method: method,
          crc: crc,
          compressedSize: compressedSize,
          size: uncompressedSize,
          localOffset: localOffset,
        ),
      );
      p = next;
    }
    if (p != directory.length) {
      throw const NotAContainer('the central directory holds more than its record counts');
    }
    return Archive._(source, entries, offset);
  }

  static EntryKind _kind(int host, int external, String? name) {
    const unix = 3, macos = 19;
    final mode = external >>> 16;
    if ((host == unix || host == macos) && mode != 0) {
      switch (mode & 0xF000) {
        case 0x0000 || 0x8000:
          return EntryKind.regular;
        case 0x4000:
          return EntryKind.directory;
        case 0xA000:
          return EntryKind.symlink;
        default:
          return EntryKind.other;
      }
    }
    if (external & 0x10 != 0 || (name?.endsWith('/') ?? false)) {
      return EntryKind.directory;
    }
    return EntryKind.regular;
  }

  /// The entries whose decoded name is [want], compared exactly as §2.1 says.
  List<Entry> named(String want) => [
    for (final e in entries)
      if (e.name == want) e,
  ];

  /// The member's bytes, inflated, in chunks, refusing past [limit] bytes.
  ///
  /// Throws [LimitExceeded] past the limit and [FormatException] when the
  /// bytes are damaged: a bad local header, a failed inflate, a size or CRC
  /// that disagrees with the central directory.
  Iterable<Uint8List> chunks(Entry entry, int limit) sync* {
    if (entry.size > limit) {
      throw LimitExceeded(
        'the member declares ${entry.size} bytes, more than the $limit this reader allows',
      );
    }
    final Uint8List local;
    try {
      local = _source.read(entry.localOffset, 30);
    } on RangeError {
      throw const FormatException('a member\'s local header lies outside the archive');
    }
    if (_u32(local, 0) != _localSignature) {
      throw const FormatException('a member\'s local header is missing');
    }
    final dataStart = entry.localOffset + 30 + _u16(local, 26) + _u16(local, 28);
    if (dataStart + entry.compressedSize > _directoryStart) {
      throw const FormatException('a member\'s data runs into the central directory');
    }

    final crc = Crc32();
    var produced = 0;
    const step = 64 * 1024;

    if (entry.method == 0) {
      if (entry.compressedSize != entry.size) {
        throw const FormatException('a stored member records two different sizes');
      }
      for (var at = 0; at < entry.size; at += step) {
        final n = entry.size - at < step ? entry.size - at : step;
        final bytes = Uint8List.fromList(_source.read(dataStart + at, n));
        crc.add(bytes);
        produced += n;
        yield bytes;
      }
    } else {
      final out = <Uint8List>[];
      final sink = ZLibDecoder(raw: true).startChunkedConversion(_CollectSink(out));
      for (var at = 0; at < entry.compressedSize; at += step) {
        final n = entry.compressedSize - at < step ? entry.compressedSize - at : step;
        try {
          sink.add(_source.read(dataStart + at, n));
        } catch (e) {
          throw FormatException('a member failed to inflate: $e');
        }
        for (final chunk in out) {
          produced += chunk.length;
          if (produced > limit) {
            throw LimitExceeded('the member inflates past the $limit bytes this reader allows');
          }
          crc.add(chunk);
          yield chunk;
        }
        out.clear();
      }
      try {
        sink.close();
      } catch (e) {
        throw FormatException('a member failed to inflate: $e');
      }
      for (final chunk in out) {
        produced += chunk.length;
        if (produced > limit) {
          throw LimitExceeded('the member inflates past the $limit bytes this reader allows');
        }
        crc.add(chunk);
        yield chunk;
      }
    }

    if (produced != entry.size) {
      throw const FormatException(
        'a member inflates to a different size than the directory records',
      );
    }
    if (crc.value != entry.crc) {
      throw const FormatException('a member\'s bytes do not match the CRC the directory records');
    }
  }

  Uint8List bytes(Entry entry, int limit) {
    final builder = BytesBuilder(copy: false);
    for (final chunk in chunks(entry, limit)) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}

class _CollectSink implements Sink<List<int>> {
  _CollectSink(this._out);

  final List<Uint8List> _out;

  @override
  void add(List<int> data) => _out.add(data is Uint8List ? data : Uint8List.fromList(data));

  @override
  void close() {}
}
