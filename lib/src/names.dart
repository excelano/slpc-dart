// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// The name of the flyleaf member.
const flyleafMember = 'slipcase.flyleaf.toml';

/// Why [name] cannot be a `content.file` under §2.3, or null where it can.
String? contentNameProblem(String name) {
  if (name.isEmpty) return 'content.file is empty';
  if (name == '.' || name == '..') return 'content.file is "$name", which names a directory';
  if (name.contains('/') || name.contains(r'\')) return 'content.file contains a path separator';
  if (name.contains(':')) return 'content.file contains a colon';
  if (name.codeUnits.any((c) => c < 0x20 || c == 0x7F)) {
    return 'content.file contains a control character';
  }
  if (name == flyleafMember) return 'content.file names the flyleaf';
  return null;
}

bool _isBidiFormatting(int c) =>
    c == 0x061C ||
    (c >= 0x200E && c <= 0x200F) ||
    (c >= 0x202A && c <= 0x202E) ||
    (c >= 0x2066 && c <= 0x2069);

/// A member name as §3 requires it be shown: bidirectional formatting
/// characters escaped as `\u{XXXX}`, and the backslash doubled so that an
/// escape and a name that spells one cannot look alike.
String displayName(String name) {
  final out = StringBuffer();
  for (final rune in name.runes) {
    if (rune == 0x5C) {
      out.write(r'\\');
    } else if (_isBidiFormatting(rune)) {
      out.write('\\u{${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}}');
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}
