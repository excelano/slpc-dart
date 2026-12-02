// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// What a reader can say about a file under Slipcase §2.
sealed class Verdict {
  const Verdict();
}

final class Conformant extends Verdict {
  const Conformant();

  @override
  String toString() => 'conformant';
}

final class NonConformant extends Verdict {
  const NonConformant(this.reason);

  final String reason;

  @override
  String toString() => 'not a container: $reason';
}

/// §2.2 and §6: the flyleaf could not be read, so neither verdict applies.
final class Undetermined extends Verdict {
  const Undetermined(this.reason);

  final String reason;

  @override
  String toString() => 'undetermined: $reason';
}

/// §2.4: the container declares a version this library does not recognise.
final class OutOfScope extends Verdict {
  const OutOfScope(this.version);

  final String version;

  @override
  String toString() => 'declares slipcase_version "$version", which this reader does not recognise';
}

sealed class SlipcaseException implements Exception {
  const SlipcaseException(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

/// The file is not a container. Where the flyleaf member could be read as
/// text, [flyleafText] carries it, so a viewer can show what went wrong.
final class NotAContainer extends SlipcaseException {
  const NotAContainer(super.reason, {this.flyleafText});

  final String? flyleafText;
}

/// The flyleaf could not be read, so conformance cannot be established.
final class UndeterminedContainer extends SlipcaseException {
  const UndeterminedContainer(super.reason);
}

/// One of the reader's [Limits] was reached before anything was trusted.
final class LimitExceeded extends UndeterminedContainer {
  const LimitExceeded(super.reason);
}

/// The container is readable but its content file cannot be served.
final class ContentUnavailable extends SlipcaseException {
  const ContentUnavailable(super.reason);
}
