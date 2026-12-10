// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// What a reader will spend on a file before it knows it holds a container.
///
/// A container over any bound is undetermined, never non-conformant, because
/// the bound is the reader's and not a property of the file (§6).
class Limits {
  /// Bounds for a read, each with a default.
  const Limits({
    this.flyleafBytes = 1024 * 1024,
    this.flyleafDepth = 64,
    this.members = 10000,
    this.contentBytes = 2 * 1024 * 1024 * 1024,
  });

  /// The most the flyleaf member may decompress to.
  final int flyleafBytes;

  /// The deepest nesting of arrays and inline tables the flyleaf may reach.
  final int flyleafDepth;

  /// The most entries the central directory may hold.
  final int members;

  /// The most the content file may decompress to when it is read.
  final int contentBytes;
}
