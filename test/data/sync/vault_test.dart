import 'dart:convert';
import 'dart:typed_data';

import 'package:borrd/data/sync/vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the passphrase opens the vault, and nothing else does', () async {
    final vault = await Vault.create('correct horse battery');
    final description = await vault.describe();
    final again = await Vault.open(description, 'correct horse battery');
    expect(again.key, vault.key);
    expect(again.id, vault.id);
    await expectLater(
      Vault.open(description, 'correct horse batterz'),
      throwsA(isA<SyncException>()),
    );
    final text = utf8.decode(description);
    expect(text, isNot(contains(base64Encode(vault.key))));
    expect(text, isNot(contains('horse')));
    expect(Vault.fromJson(vault.toJson()).key, vault.key);
  });

  test('a changed, renamed or foreign file does not open', () async {
    final vault = Vault(id: 'a', salt: Uint8List(16), key: randomBytes(32));
    final sealed = await vault.seal('one', [1, 2, 3]);
    expect(await vault.unseal('one', sealed), [1, 2, 3]);
    expect(await vault.unseal('two', sealed), isNull);
    expect(await vault.unseal('one', sealed.sublist(0, 20)), isNull);
    final other = Vault(id: 'b', salt: vault.salt, key: vault.key);
    expect(await other.unseal('one', sealed), isNull);
    sealed[30] ^= 1;
    expect(await vault.unseal('one', sealed), isNull);
    // Never the same twice, so a server sees no repetition.
    expect(await vault.seal('one', [1]), isNot(await vault.seal('one', [1])));
  });

  test('a damaged or newer description says so', () {
    for (final text in ['', '{}', '{"borrd sync":9,"id":"x"}']) {
      expect(
        () => Vault.idIn(utf8.encode(text)),
        throwsA(isA<SyncException>()),
      );
    }
  });

  // Made with libsodium and the reference version of Argon2.
  test('key and files are as other programs make them', () async {
    List<int> hex(String s) => [
      for (var i = 0; i < s.length; i += 2)
        int.parse(s.substring(i, i + 2), radix: 16),
    ];
    final key = await stretch(
      'correct horse battery',
      List.generate(16, (i) => i),
    );
    expect(
      key,
      hex('5995fc5ddabdb7f10fae2ad796270c269821d70b0efb8fb60262a81f1b6f0eb8'),
    );
    final text = await unsealWith(
      key,
      'v one',
      hex(
        '6465666768696a6b6c6d6e6f707172737475767778797a7b5eeafbca459c0ed1'
        'e8151e6c5ca26af2788ffab5e07be96a691ff575cc6c52cc',
      ),
    );
    expect(utf8.decode(text!), 'Hello from borrd');
  });
}
