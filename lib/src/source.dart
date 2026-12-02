// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:io';
import 'dart:typed_data';

/// Random access to the bytes of a file that may or may not be a container.
abstract interface class ByteSource {
  /// The number of bytes in the file.
  int get length;

  /// Exactly [count] bytes from [offset], or a [RangeError] where the source
  /// ends first.
  Uint8List read(int offset, int count);
}

/// A file already in memory.
class BytesSource implements ByteSource {
  /// A source over [_bytes].
  BytesSource(this._bytes);

  final Uint8List _bytes;

  @override
  int get length => _bytes.length;

  @override
  Uint8List read(int offset, int count) {
    RangeError.checkValidRange(offset, offset + count, _bytes.length);
    return Uint8List.sublistView(_bytes, offset, offset + count);
  }
}

/// A file read through a [RandomAccessFile] the caller owns and closes.
class FileSource implements ByteSource {
  /// A source over [_file], read from wherever its position is left.
  FileSource(this._file) : length = _file.lengthSync();

  final RandomAccessFile _file;

  @override
  final int length;

  @override
  Uint8List read(int offset, int count) {
    RangeError.checkValidRange(offset, offset + count, length);
    _file.setPositionSync(offset);
    final bytes = _file.readSync(count);
    if (bytes.length != count) {
      throw RangeError('the file ended $count bytes after $offset was asked for');
    }
    return bytes;
  }
}
