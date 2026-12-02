// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:io';
import 'dart:typed_data';

/// Random access to the bytes of a file that may or may not be a container.
abstract interface class ByteSource {
  int get length;

  /// Exactly [count] bytes from [offset], or a [RangeError] where the source
  /// ends first.
  Uint8List read(int offset, int count);
}

class BytesSource implements ByteSource {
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
