// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

// ignore_for_file: public_member_api_docs

import 'dart:convert';
import 'dart:typed_data';

import 'package:toml/toml.dart';

import 'problems.dart';

class ParsedFlyleaf {
  ParsedFlyleaf(this.text, this.document);

  final String text;
  final Map<String, dynamic> document;
}

ParsedFlyleaf parseFlyleaf(Uint8List bytes, int maxDepth) {
  var body = bytes;
  if (body.length >= 3 && body[0] == 0xEF && body[1] == 0xBB && body[2] == 0xBF) {
    body = Uint8List.sublistView(body, 3);
  }
  final String text;
  try {
    text = utf8.decode(body);
  } on FormatException {
    throw const NotAContainer('the flyleaf is not UTF-8');
  }
  final depth = nestingDepth(text);
  if (depth > maxDepth) {
    throw LimitExceeded(
      'the flyleaf nests $depth levels deep, more than the $maxDepth this reader allows',
    );
  }
  try {
    return ParsedFlyleaf(text, TomlDocument.parse(text).toMap());
  } on TomlException catch (e) {
    throw NotAContainer('the flyleaf is not valid TOML: $e', flyleafText: text);
  } on FormatException catch (e) {
    throw NotAContainer('the flyleaf is not valid TOML: ${e.message}', flyleafText: text);
  }
}

int nestingDepth(String text) {
  var depth = 0, deepest = 0, i = 0;
  final n = text.length;
  bool at(String s) => text.startsWith(s, i);
  while (i < n) {
    final c = text[i];
    if (c == '#') {
      while (i < n && text[i] != '\n') {
        i++;
      }
    } else if (at('"""') || at("'''")) {
      final quote = text.substring(i, i + 3);
      i += 3;
      while (i < n && !at(quote)) {
        i += quote == '"""' && text[i] == r'\' ? 2 : 1;
      }
      while (i < n && text[i] == quote[0]) {
        i++;
      }
      continue;
    } else if (c == '"' || c == "'") {
      i++;
      while (i < n && text[i] != c && text[i] != '\n') {
        i += c == '"' && text[i] == r'\' ? 2 : 1;
      }
    } else if (c == '[' || c == '{') {
      depth++;
      if (depth > deepest) deepest = depth;
    } else if (c == ']' || c == '}') {
      if (depth > 0) depth--;
    }
    i++;
  }
  return deepest;
}
