// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:io';

import 'package:slpc/slpc.dart';
import 'package:test/test.dart';
import 'package:toml/toml.dart';

/// The corpus lives in excelano/slipcase. Point SLIPCASE_CONFORMANCE at its
/// `conformance/` directory, or check the repository out beside this one.
Directory _corpus() {
  final configured = Platform.environment['SLIPCASE_CONFORMANCE'];
  return Directory(configured ?? '../slipcase/conformance');
}

String _verdictName(Verdict v) => switch (v) {
  Conformant() => 'accept',
  NonConformant() => 'reject',
  Undetermined() => 'undetermined',
  OutOfScope() => 'out-of-scope',
};

void main() {
  final corpus = _corpus();
  final manifest = File('${corpus.path}/manifest.toml');
  if (!manifest.existsSync()) {
    test('conformance corpus', () {
      fail('no corpus at ${corpus.path}; set SLIPCASE_CONFORMANCE');
    });
    return;
  }
  if (!Directory('${corpus.path}/cases').existsSync()) {
    final run = Process.runSync('python3', ['generate.py'], workingDirectory: corpus.path);
    if (run.exitCode != 0) throw StateError('generate.py failed: ${run.stderr}');
  }

  final doc = TomlDocument.parse(manifest.readAsStringSync()).toMap();
  if (doc['spec_version'] != slipcaseVersion) {
    throw StateError('the corpus tests version ${doc['spec_version']}, not $slipcaseVersion');
  }

  for (final c in (doc['case'] as List).cast<Map<String, dynamic>>()) {
    final id = c['id'] as String;
    final expected = c['expect'] as String;
    final path = '${corpus.path}/cases/${c['filename'] ?? '$id.slpc'}';
    test(id, () {
      final file = File(path).openSync();
      try {
        final verdict = validate(FileSource(file));
        expect(_verdictName(verdict), expected, reason: '$verdict\n${c['note']}');
      } finally {
        file.closeSync();
      }
    });
  }
}
