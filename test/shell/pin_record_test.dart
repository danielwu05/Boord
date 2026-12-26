import 'dart:convert';

import 'package:borrd/shell/pin_record.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('PBKDF2-HMAC-SHA256', () {
    test('matches RFC 7914 section 11', () {
      expect(
        _hex(pbkdf2(utf8.encode('passwd'), utf8.encode('salt'), 1, 64)),
        '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc'
        '49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783',
      );
      expect(
        _hex(pbkdf2(utf8.encode('Password'), utf8.encode('NaCl'), 80000, 64)),
        '4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56'
        'a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d',
      );
    });

    test('cuts the output to the asked length', () {
      expect(
        _hex(pbkdf2(utf8.encode('password'), utf8.encode('salt'), 4096, 32)),
        'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
      );
      expect(pbkdf2(utf8.encode('p'), utf8.encode('s'), 1, 20), hasLength(20));
    });

    test('the comparison needs equal length and content', () {
      expect(sameBytes([1, 2], [1, 2]), isTrue);
      expect(sameBytes([1, 2], [1, 3]), isFalse);
      expect(sameBytes([1, 2], [1, 2, 0]), isFalse);
    });
  });
}
