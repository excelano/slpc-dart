// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// Prints each conformance case's id, this library's verdict and its reason,
/// tab-separated, in the shape slpc-rust's `corpus --verdicts` prints them.
/// With `--files`, judges every file in a directory instead, as
/// `corpus --verdicts --files` does.
///
///     dart run tool/verdicts.dart ../slipcase/conformance
///     dart run tool/verdicts.dart --files DIR
library;

import 'dart:io';

import 'package:slpc/slpc.dart';
import 'package:toml/toml.dart';

(String, String) _verdict(String path) {
  final RandomAccessFile file;
  try {
    file = File(path).openSync();
  } on FileSystemException catch (e) {
    return ('unreadable', e.message);
  }
  try {
    return switch (validate(FileSource(file))) {
      Conformant() => ('accept', ''),
      NonConformant(:final reason) => ('reject', reason),
      Undetermined(:final reason) => ('undetermined', reason),
      OutOfScope(:final version) => ('out-of-scope', version),
    };
  } on Object catch (e) {
    return ('crashed', '$e');
  } finally {
    file.closeSync();
  }
}

void _line(String name, String path) {
  final (verdict, reason) = _verdict(path);
  stdout.writeln('$name\t$verdict\t${reason.replaceAll(RegExp('[\t\n]'), ' ')}');
}

void main(List<String> args) {
  if (args.length == 2 && args.first == '--files') {
    final files = Directory(args.last).listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      _line(f.uri.pathSegments.last, f.path);
    }
    return;
  }
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/verdicts.dart CONFORMANCE_DIR | --files DIR');
    exit(2);
  }
  final corpus = args.single;
  final manifest = File('$corpus/manifest.toml');
  if (!manifest.existsSync()) {
    stderr.writeln('verdicts: no manifest at ${manifest.path}');
    exit(1);
  }
  final doc = TomlDocument.parse(manifest.readAsStringSync()).toMap();
  for (final c in (doc['case'] as List).cast<Map<String, dynamic>>()) {
    final id = c['id'] as String;
    _line(id, '$corpus/cases/${c['filename'] ?? '$id.slpc'}');
  }
}
