// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// Validates a Slipcase container and prints what it describes.
///
///     dart run example/example.dart report.pdf.slpc
library;

import 'dart:io';

import 'package:slpc/slpc.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run example/example.dart CONTAINER');
    exit(2);
  }
  final file = File(args.single).openSync();
  try {
    final container = Container.fromFile(file);
    final verdict = switch (container.verdict) {
      Conformant() => 'conformant',
      NonConformant(:final reason) => 'non-conformant: $reason',
      Undetermined(:final reason) => 'undetermined: $reason',
      OutOfScope(:final version) => 'declares version $version, which this package does not read',
    };
    print('verdict: $verdict');
    print('content file: ${displayName(container.contentName)}');
    container.flyleaf.forEach((key, value) => print('$key = $value'));
  } on NotAContainer catch (e) {
    print('not a container: ${e.reason}');
  } on UndeterminedContainer catch (e) {
    print('cannot tell: ${e.reason}');
  } finally {
    file.closeSync();
  }
}
