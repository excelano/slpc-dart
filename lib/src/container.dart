// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:io';
import 'dart:typed_data';

import 'flyleaf.dart';
import 'limits.dart';
import 'names.dart';
import 'problems.dart';
import 'source.dart';
import 'zip.dart';

/// The version of the specification this library reads.
const slipcaseVersion = '1.1';

const _legacyFlyleafMember = 'slipcase.metadata.toml';

/// An open container.
///
/// Opening succeeds for a conformant container and for one that declares a
/// version this library does not recognise ([verdict] is then [OutOfScope]).
/// It throws [NotAContainer] for a file that is not a container and
/// [UndeterminedContainer] where the flyleaf cannot be read.
class Container {
  Container._(
    this._archive,
    this._limits,
    this.verdict,
    this.version,
    this.flyleafMember,
    this._flyleaf,
    this.contentName,
    this._content,
    this.contentProblem,
  );

  final Archive _archive;
  final Limits _limits;
  final ParsedFlyleaf _flyleaf;
  final Entry? _content;

  /// [Conformant], or [OutOfScope] for a version this library does not know.
  final Verdict verdict;

  /// The value of `slipcase_version`.
  final String version;

  /// The name of the flyleaf member: `slipcase.flyleaf.toml`, or the 1.0 name
  /// for a container declaring 1.0.
  final String flyleafMember;

  /// The name of the content file, as the flyleaf gives it. Pass it through
  /// [displayName] before showing it.
  final String contentName;

  /// Why the content file cannot be served, or null where it can.
  ///
  /// Always null for a conformant container whose content file is readable.
  /// For an out-of-scope container the content file is located on a best
  /// effort basis and this says where that failed.
  final String? contentProblem;

  static Container open(ByteSource source, {Limits limits = const Limits()}) =>
      _open(source, limits);

  static Container fromBytes(Uint8List bytes, {Limits limits = const Limits()}) =>
      _open(BytesSource(bytes), limits);

  /// Reads [file], which the caller keeps open for as long as the container
  /// is used and then closes.
  static Container fromFile(RandomAccessFile file, {Limits limits = const Limits()}) =>
      _open(FileSource(file), limits);

  bool get versionRecognised => verdict is Conformant;

  /// The flyleaf as nested maps and lists, keys in source order, unknown keys
  /// kept. TOML dates and times arrive as the `toml` package's value types.
  Map<String, dynamic> get flyleaf => _flyleaf.document;

  /// The flyleaf's source text, without a byte order mark.
  String get flyleafText => _flyleaf.text;

  /// The content file's size as the central directory records it.
  int? get contentSize => _content?.size;

  /// Every member other than the flyleaf and the content file, by decoded
  /// name. A name with no decoding is left out. Pass each through
  /// [displayName] before showing it.
  List<String> get otherMembers => [
    for (final e in _archive.entries)
      if (!identical(e, _content) && e.name != null && e.name != flyleafMember) e.name!,
  ];

  /// The content file's bytes in chunks, bounded by [Limits.contentBytes].
  ///
  /// Throws [ContentUnavailable] where [contentProblem] is set or the bytes
  /// turn out damaged, and [LimitExceeded] past the bound.
  Iterable<Uint8List> readContent() sync* {
    final entry = _content;
    if (entry == null || contentProblem != null) {
      throw ContentUnavailable(contentProblem ?? 'the content file cannot be read');
    }
    try {
      yield* _archive.chunks(entry, _limits.contentBytes);
    } on FormatException catch (e) {
      throw ContentUnavailable('the content file is damaged: ${e.message}');
    }
  }

  Uint8List readContentBytes() {
    final builder = BytesBuilder(copy: false);
    for (final chunk in readContent()) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}

/// The verdict §2 gives [source], without keeping anything open.
Verdict validate(ByteSource source, {Limits limits = const Limits()}) {
  try {
    return _open(source, limits).verdict;
  } on NotAContainer catch (e) {
    return NonConformant(e.reason);
  } on UndeterminedContainer catch (e) {
    return Undetermined(e.reason);
  }
}

Container _open(ByteSource source, Limits limits) {
  final archive = Archive.read(source, limits);

  final flyleaves = archive.named(flyleafMember);
  if (flyleaves.length > 1) {
    throw NotAContainer('the archive holds ${flyleaves.length} members named $flyleafMember');
  }
  if (flyleaves.isEmpty) {
    return _openLegacy(archive, limits);
  }

  final flyleaf = _readFlyleaf(archive, flyleaves.single, limits);
  final version = _requiredString(flyleaf, 'slipcase_version');
  final contentName = _requiredString(flyleaf, 'content', 'file');

  final (entry, problem) = _locate(archive, contentName);
  if (version != slipcaseVersion) {
    return Container._(
      archive,
      limits,
      OutOfScope(version),
      version,
      flyleafMember,
      flyleaf,
      contentName,
      entry,
      problem ?? _readability(entry!),
    );
  }
  if (problem != null) throw NotAContainer(problem, flyleafText: flyleaf.text);
  return Container._(
    archive,
    limits,
    const Conformant(),
    version,
    flyleafMember,
    flyleaf,
    contentName,
    entry,
    _readability(entry!),
  );
}

/// Appendix C: a 1.0 container names its flyleaf and content key differently.
/// It is out of scope, and opened so that a viewer can still show it.
Container _openLegacy(Archive archive, Limits limits) {
  final legacy = archive.named(_legacyFlyleafMember);
  if (legacy.length != 1) {
    throw const NotAContainer('the archive holds no member named $flyleafMember');
  }
  final ParsedFlyleaf flyleaf;
  try {
    flyleaf = _readFlyleaf(archive, legacy.single, limits);
  } on SlipcaseException {
    throw const NotAContainer('the archive holds no member named $flyleafMember');
  }
  final version = flyleaf.document['slipcase_version'];
  final payload = flyleaf.document['payload'];
  final contentName = payload is Map ? payload['file'] : null;
  if (version != '1.0' || contentName is! String) {
    throw const NotAContainer('the archive holds no member named $flyleafMember');
  }
  final (entry, problem) = _locate(archive, contentName);
  return Container._(
    archive,
    limits,
    const OutOfScope('1.0'),
    '1.0',
    _legacyFlyleafMember,
    flyleaf,
    contentName,
    entry,
    problem ?? _readability(entry!),
  );
}

ParsedFlyleaf _readFlyleaf(Archive archive, Entry entry, Limits limits) {
  if (entry.encrypted) {
    throw const UndeterminedContainer('the flyleaf is encrypted');
  }
  if (!entry.supportedMethod) {
    throw UndeterminedContainer(
      'the flyleaf is compressed with method ${entry.method}, '
      'which this reader cannot inflate',
    );
  }
  final Uint8List bytes;
  try {
    bytes = archive.bytes(entry, limits.flyleafBytes);
  } on FormatException catch (e) {
    throw UndeterminedContainer('the flyleaf cannot be read: ${e.message}');
  }
  return parseFlyleaf(bytes, limits.flyleafDepth);
}

String _requiredString(ParsedFlyleaf flyleaf, String key, [String? inner]) {
  final path = inner == null ? key : '$key.$inner';
  Object? value = flyleaf.document[key];
  if (inner != null) {
    if (value == null) {
      throw NotAContainer('the flyleaf has no $path key', flyleafText: flyleaf.text);
    }
    if (value is! Map) {
      throw NotAContainer('$key in the flyleaf is not a table', flyleafText: flyleaf.text);
    }
    value = value[inner];
  }
  if (value == null) {
    throw NotAContainer('the flyleaf has no $path key', flyleafText: flyleaf.text);
  }
  if (value is! String) {
    throw NotAContainer('$path in the flyleaf is not a string', flyleafText: flyleaf.text);
  }
  return value;
}

/// The single regular member named [contentName], or why §2 finds none.
(Entry?, String?) _locate(Archive archive, String contentName) {
  final problem = contentNameProblem(contentName);
  if (problem != null) return (null, problem);
  final matches = archive.named(contentName);
  if (matches.isEmpty) {
    return (null, 'the archive holds no member named ${displayName(contentName)}');
  }
  if (matches.length > 1) {
    return (null, 'the archive holds ${matches.length} members named ${displayName(contentName)}');
  }
  final entry = matches.single;
  if (entry.kind != EntryKind.regular) {
    return (null, 'the content file is not a regular file entry');
  }
  return (entry, null);
}

String? _readability(Entry entry) {
  if (entry.encrypted) return 'the content file is encrypted';
  if (!entry.supportedMethod) {
    return 'the content file is compressed with method ${entry.method}, which this reader cannot inflate';
  }
  return null;
}
