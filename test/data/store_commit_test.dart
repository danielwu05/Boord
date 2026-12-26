import 'dart:convert';

import 'package:borrd/core/hlc.dart';
import 'package:borrd/data/commit.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

Commit sample({
  Object? value = 'x',
  String field = 'title',
  List<Hlc> base = const [],
  String device = 'a',
}) => Commit.create(
  parents: const [],
  device: device,
  hlc: Hlc(1000, 0, 'a'),
  message: 'Add task',
  ops: [Op(type: 'task', id: '1', field: field, value: value, base: base)],
);

void main() {
  test('canonical JSON ignores key order at every depth', () {
    expect(
      canonicalJson({
        'b': [
          {'d': 1, 'c': null},
        ],
        'a': 1.5,
      }),
      '{"a":1.5,"b":[{"c":null,"d":1}]}',
    );
  });

  test('canonical JSON refuses what is not JSON', () {
    for (final bad in [
      double.nan,
      double.infinity,
      DateTime(2026),
      {1: 'a'},
      {'a'},
    ]) {
      expect(() => canonicalJson(bad), throwsArgumentError, reason: '$bad');
    }
  });

  test('JSON equality compares values, not order or number type', () {
    expect(
      jsonEquals(
        {
          'a': 1,
          'b': [2],
        },
        {
          'b': [2.0],
          'a': 1,
        },
      ),
      isTrue,
    );
    expect(jsonEquals([1, 2], [2, 1]), isFalse);
    expect(jsonEquals({'a': null}, {'b': null}), isFalse);
    expect(jsonEquals('1', 1), isFalse);
    expect(jsonEquals(null, false), isFalse);
  });

  test('id is the SHA-256 of the canonical content', () {
    final commit = sample();
    final content = {...commit.toJson()}..remove('id');
    expect(
      commit.id,
      sha256.convert(utf8.encode(canonicalJson(content))).toString(),
    );
    expect(
      sample(value: {'a': 1, 'b': 2}).id,
      sample(value: {'b': 2, 'a': 1}).id,
    );
    expect(sample(value: 'y').id, isNot(commit.id));
  });

  test('survives a trip through JSON text', () {
    for (final value in <Object?>[
      null,
      1,
      1.0,
      -0.0,
      1e300,
      'é\u0000\u{1F600}',
      '\ud800',
      {
        'z': [true],
      },
    ]) {
      final commit = sample(value: value);
      final back = Commit.fromJson(jsonDecode(jsonEncode(commit.toJson())));
      back.validate();
      expect(back.toJson(), commit.toJson());
    }
  });

  test('an op that removes a field differs from one that sets null', () {
    final removal = Commit.create(
      parents: const [],
      device: 'a',
      hlc: Hlc(1000, 0, 'a'),
      message: 'Add task',
      ops: [const Op.remove(type: 'task', id: '1', field: 'title')],
    );
    expect(removal.id, isNot(sample(value: null).id));
    final back = Commit.fromJson(jsonDecode(jsonEncode(removal.toJson())));
    expect(back.ops.single.removed, isTrue);
    back.validate();
  });

  test('validate refuses commits that break the rules', () {
    final good = sample();
    good.validate();
    final tampered = Commit(
      id: good.id,
      parents: good.parents,
      device: good.device,
      hlc: good.hlc,
      message: 'Something else',
      ops: good.ops,
    );
    final twice = Commit.create(
      parents: const [],
      device: 'a',
      hlc: good.hlc,
      message: '',
      ops: [...good.ops, ...good.ops],
    );
    for (final bad in [
      tampered,
      twice,
      sample(device: 'b'),
      sample(field: ''),
      sample(field: '_other'),
      sample(field: '_deleted', value: 'yes'),
      sample(base: [good.hlc]),
      sample(base: [Hlc(2000, 0, 'b')]),
    ]) {
      expect(bad.validate, throwsFormatException);
    }
  });

  test('fromJson refuses malformed input', () {
    final json = sample().toJson();
    for (final bad in <Object?>[
      null,
      [],
      {},
      {...json, 'hlc': 'x'},
      {
        ...json,
        'parents': [1],
      },
      {...json, 'ops': 'x'},
      {
        ...json,
        'ops': [{}],
      },
    ]) {
      expect(() => Commit.fromJson(bad), throwsFormatException);
    }
  });
}
