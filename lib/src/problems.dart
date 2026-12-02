// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// What a reader can say about a file under Slipcase §2.
sealed class Verdict {
  /// A verdict.
  const Verdict();
}

/// The file is a conformant container.
final class Conformant extends Verdict {
  /// A conformant verdict.
  const Conformant();

  @override
  String toString() => 'conformant';
}

/// The file is not a container.
final class NonConformant extends Verdict {
  /// A non-conformant verdict, for [reason].
  const NonConformant(this.reason);

  /// Which requirement of §2 the file fails.
  final String reason;

  @override
  String toString() => 'not a container: $reason';
}

/// §2.2 and §6: the flyleaf could not be read, so neither verdict applies.
final class Undetermined extends Verdict {
  /// An undetermined verdict, for [reason].
  const Undetermined(this.reason);

  /// Why the flyleaf could not be read.
  final String reason;

  @override
  String toString() => 'undetermined: $reason';
}

/// §2.4: the container declares a version this library does not recognise.
final class OutOfScope extends Verdict {
  /// An out-of-scope verdict for a container declaring [version].
  const OutOfScope(this.version);

  /// The value of `slipcase_version`.
  final String version;

  @override
  String toString() => 'declares slipcase_version "$version", which this reader does not recognise';
}

/// A container could not be opened, or its content file could not be read.
sealed class SlipcaseException implements Exception {
  /// An exception for [reason].
  const SlipcaseException(this.reason);

  /// What went wrong, in a sentence.
  final String reason;

  @override
  String toString() => reason;
}

/// The file is not a container.
final class NotAContainer extends SlipcaseException {
  /// The file fails §2 for [reason].
  const NotAContainer(super.reason, {this.flyleafText});

  /// The flyleaf's text, where it could be read as text, so that a viewer can
  /// show what went wrong.
  final String? flyleafText;
}

/// The flyleaf could not be read, so conformance cannot be established.
final class UndeterminedContainer extends SlipcaseException {
  /// The flyleaf could not be read, for [reason].
  const UndeterminedContainer(super.reason);
}

/// One of the reader's [Limits] was reached before anything was trusted.
final class LimitExceeded extends UndeterminedContainer {
  /// A limit was reached, as [reason] says.
  const LimitExceeded(super.reason);
}

/// The container is readable but its content file cannot be served.
final class ContentUnavailable extends SlipcaseException {
  /// The content file cannot be served, for [reason].
  const ContentUnavailable(super.reason);
}
