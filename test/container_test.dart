// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:slpc/slpc.dart';
import 'package:test/test.dart';

import 'zip_builder.dart';

final _cases = '${Platform.environment['SLIPCASE_CONFORMANCE'] ?? '../slipcase/conformance'}/cases';

Uint8List _case(String id) => File('$_cases/$id.slpc').readAsBytesSync();

String _unzip(String id, String member) =>
    Process.runSync('unzip', ['-p', '$_cases/$id.slpc', member], stdoutEncoding: latin1).stdout
        as String;

void main() {
  group('a conformant container', () {
    test('serves its content file and flyleaf', () {
      final c = Container.fromBytes(_case('accept/minimal'));
      expect(c.verdict, isA<Conformant>());
      expect(c.version, '1.1');
      expect(c.contentName, 'report.pdf');
      expect(c.flyleaf['content'], {'file': 'report.pdf'});
      expect(c.flyleafText, startsWith('slipcase_version = "1.1"'));
      expect(latin1.decode(c.readContentBytes()), _unzip('accept/minimal', 'report.pdf'));
      expect(c.contentSize, c.readContentBytes().length);
      expect(c.contentProblem, isNull);
    });

    test('inflates a deflated content file', () {
      final c = Container.fromBytes(_case('accept/deflated'));
      expect(latin1.decode(c.readContentBytes()), _unzip('accept/deflated', c.contentName));
    });

    test('lists other members and leaves out the flyleaf and content file', () {
      final c = Container.fromBytes(_case('accept/extra-member-arbitrary'));
      expect(c.otherMembers, ['notes.txt']);
    });

    test('keeps flyleaf keys in source order', () {
      final c = Container.fromBytes(_case('accept/flyleaf-key-order-reversed'));
      expect(c.flyleaf.keys.first, 'content');
    });

    test('with an encrypted content file opens, and says why it cannot serve it', () {
      final c = Container.fromBytes(_case('accept/encrypted-content-file'));
      expect(c.verdict, isA<Conformant>());
      expect(c.contentProblem, contains('encrypted'));
      expect(() => c.readContentBytes(), throwsA(isA<ContentUnavailable>()));
    });

    test('reads through a file as well as through bytes', () {
      final f = File('$_cases/accept/zip64.slpc').openSync();
      addTearDown(f.closeSync);
      expect(Container.fromFile(f).verdict, isA<Conformant>());
    });
  });

  group('damage', () {
    test('an unreadable 1.0 flyleaf is undetermined, not missing', () {
      const text = 'slipcase_version = "1.0"\n[payload]\nfile = "a.txt"\n';
      final bytes = storedZip({'slipcase.metadata.toml': text, 'a.txt': 'x'});
      expect(validate(BytesSource(bytes)), isA<OutOfScope>());
      final at = latin1.decode(bytes).indexOf(text);
      bytes[at] ^= 1;
      expect(validate(BytesSource(bytes)), isA<Undetermined>());
    });

    test('a 1.0 name over a flyleaf that does not declare 1.0 is no flyleaf', () {
      final bytes = storedZip({'slipcase.metadata.toml': 'title = 1\n', 'a.txt': 'x'});
      expect(
        validate(BytesSource(bytes)),
        isA<NonConformant>().having((v) => v.reason, 'reason', contains('no member named')),
      );
    });

    test('a count no directory could hold is non-conformant whatever the limit', () {
      final bytes = storedZip({
        'slipcase.flyleaf.toml': 'slipcase_version = "1.1"\n[content]\nfile = "a.txt"\n',
        'a.txt': 'x',
      });
      final eocd = bytes.length - 22;
      for (final at in [eocd + 8, eocd + 10]) {
        bytes[at] = 60000 & 0xFF;
        bytes[at + 1] = 60000 >> 8;
      }
      expect(
        validate(BytesSource(bytes)),
        isA<NonConformant>().having((v) => v.reason, 'reason', contains('ends before')),
      );
    });
  });

  group('limits', () {
    test('a flyleaf over the size bound is undetermined', () {
      final bytes = _case('accept/flyleaf-high-compression-ratio');
      expect(validate(BytesSource(bytes)), isA<Conformant>());
      expect(
        validate(BytesSource(bytes), limits: const Limits(flyleafBytes: 1024)),
        isA<Undetermined>(),
      );
      expect(
        () => Container.fromBytes(bytes, limits: const Limits(flyleafBytes: 1024)),
        throwsA(isA<LimitExceeded>()),
      );
    });

    test('the default flyleaf bound is slpc-rust\'s, 1 MiB', () {
      Uint8List container(int padding) => storedZip({
            'slipcase.flyleaf.toml':
                'slipcase_version = "1.1"\npad = "${'a' * padding}"\n[content]\nfile = "p.txt"\n',
            'p.txt': 'x',
          });
      expect(validate(BytesSource(container(400000))), isA<Conformant>());
      expect(validate(BytesSource(container(1024 * 1024 - 100))), isA<Conformant>());
      expect(validate(BytesSource(container(1024 * 1024))), isA<Undetermined>());
    });

    test('a content file over the content bound is refused when read', () {
      final c = Container.fromBytes(
        _case('accept/minimal'),
        limits: const Limits(contentBytes: 10),
      );
      expect(() => c.readContentBytes(), throwsA(isA<LimitExceeded>()));
    });

    test('a flyleaf nested past the depth bound is undetermined, never parsed', () {
      String flyleaf(int depth) =>
          'slipcase_version = "1.1"\ndeep = ${'[' * depth}${']' * depth}\n[content]\nfile = "a.txt"\n';
      Uint8List container(int depth) =>
          storedZip({'slipcase.flyleaf.toml': flyleaf(depth), 'a.txt': 'hi'});
      expect(validate(BytesSource(container(64))), isA<Conformant>());
      expect(validate(BytesSource(container(65))), isA<Undetermined>());
      expect(validate(BytesSource(container(100000))), isA<Undetermined>());
    });

    test('brackets inside strings and comments do not count toward depth', () {
      final text =
          'slipcase_version = "1.1"\n# [[[[[[[[\nnote = "${'[' * 200}"\n'
          "lit = '${'{' * 200}'\nml = \"\"\"\n${'[' * 200}\n\"\"\"\n[content]\nfile = \"a.txt\"\n";
      expect(
        validate(BytesSource(storedZip({'slipcase.flyleaf.toml': text, 'a.txt': 'hi'}))),
        isA<Conformant>(),
      );
    });

    test('too many members is undetermined', () {
      final v = validate(
        BytesSource(_case('accept/extra-members-tool-artifacts')),
        limits: const Limits(members: 2),
      );
      expect(v, isA<Undetermined>());
    });
  });

  test('a 1.0 container opens out of scope under its own names', () {
    final c = Container.fromBytes(_case('out-of-scope/version-1-0'));
    expect(c.verdict, isA<OutOfScope>());
    expect(c.version, '1.0');
    expect(c.flyleafMember, 'slipcase.metadata.toml');
    expect(c.contentProblem, isNull);
    expect(c.readContentBytes(), isNotEmpty);
  });

  test('a container declaring a later version opens with its content located', () {
    final c = Container.fromBytes(_case('out-of-scope/version-2-0'));
    expect(c.verdict, isA<OutOfScope>());
    expect(c.versionRecognised, isFalse);
    expect(c.readContentBytes(), isNotEmpty);
  });

  test('invalid TOML reports the flyleaf text with the error', () {
    try {
      Container.fromBytes(_case('reject/flyleaf-invalid-toml'));
      fail('opened');
    } on NotAContainer catch (e) {
      expect(e.flyleafText, isNotNull);
    }
  });

  group('displayName', () {
    test('escapes every bidirectional formatting character', () {
      for (final c in [
        0x061C,
        0x200E,
        0x200F,
        0x202A,
        0x202B,
        0x202C,
        0x202D,
        0x202E,
        0x2066,
        0x2067,
        0x2068,
        0x2069,
      ]) {
        final hex = c.toRadixString(16).toUpperCase().padLeft(4, '0');
        expect(displayName('a${String.fromCharCode(c)}b'), 'a\\u{$hex}b');
      }
    });

    test('leaves neighbouring characters alone', () {
      for (final c in [0x061B, 0x061D, 0x200D, 0x2010, 0x2029, 0x202F, 0x2060, 0x2065, 0x206A]) {
        final name = 'a${String.fromCharCode(c)}b';
        expect(displayName(name), name);
      }
    });

    test('cannot be made to look like an escape', () {
      expect(displayName('report\u202Efdp.exe'), isNot(displayName(r'report\u{202E}fdp.exe')));
    });
  });

  test('a damaged file is reported, never crashes the reader', () {
    final random = Random(20261201);
    final sources = Directory(
      _cases,
    ).listSync(recursive: true).whereType<File>().map((f) => f.readAsBytesSync()).toList();
    for (var round = 0; round < 3000; round++) {
      final bytes = Uint8List.fromList(sources[random.nextInt(sources.length)]);
      for (var k = 1 + random.nextInt(4); k > 0; k--) {
        bytes[random.nextInt(bytes.length)] = random.nextInt(256);
      }
      final Verdict v = validate(BytesSource(bytes));
      if (v is Conformant || v is OutOfScope) {
        try {
          Container.fromBytes(bytes).readContentBytes();
        } on SlipcaseException {
          continue;
        }
      }
    }
  });
}
