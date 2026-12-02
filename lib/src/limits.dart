// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// What a reader will spend on a file before it knows it holds a container.
///
/// Slipcase §6 requires a bound on the flyleaf's decompressed size and on the
/// depth it is parsed to, and leaves the numbers to the reader. A container
/// over any bound is undetermined, never non-conformant, because the bound is
/// the reader's and not a property of the file.
class Limits {
  const Limits({
    this.flyleafBytes = 256 * 1024,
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
