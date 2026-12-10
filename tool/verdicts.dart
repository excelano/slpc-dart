// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// Prints each conformance case's id, this library's verdict and its reason,
/// tab-separated, in the shape slpc-rust's `corpus --verdicts` prints them.
///
///     dart run tool/verdicts.dart ../slipcase/conformance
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

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/verdicts.dart CONFORMANCE_DIR');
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
    final (verdict, reason) = _verdict('$corpus/cases/${c['filename'] ?? '$id.slpc'}');
    stdout.writeln('$id\t$verdict\t${reason.replaceAll(RegExp('[\t\n]'), ' ')}');
  }
}
