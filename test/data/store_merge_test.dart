import 'dart:math';

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/hlc.dart';
import 'package:borrd/data/commit.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'store_helpers.dart';

void main() {
  late FakeClock clock;
  late Store a;
  late Store b;
  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 12, 26, 9));
    a = Store.memory(clock: clock, device: 'a');
    b = Store.memory(clock: clock, device: 'b');
    addTearDown(a.close);
    addTearDown(b.close);
  });

  test('edits to different fields are both kept', () {
    a.commit('Add', [
      set('1', {'x': 0, 'y': 0}),
    ]);
    sync(a, b);
    a.commit('A', [
      set('1', {'x': 1}),
    ]);
    b.commit('B', [
      set('1', {'y': 1}),
    ]);
    sync(a, b);
    expect(dump(a), {
      'task/1': {'x': 1, 'y': 1},
    });
    expect(dump(b), dump(a));
    final merged = a.commit('Next', [
      set('1', {'x': 2}),
    ])!;
    expect(merged.parents, hasLength(2));
    expect(merged.parents, [...merged.parents]..sort());
  });

  test('the later edit to a field wins and the other stays in history', () {
    a.commit('Add', [
      set('1', {'x': 0}),
    ]);
    sync(a, b);
    b.commit('Earlier', [
      set('1', {'x': 'b'}),
    ]);
    clock.advance(const Duration(seconds: 1));
    a.commit('Later', [
      set('1', {'x': 'a'}),
    ]);
    sync(a, b);
    for (final store in [a, b]) {
      expect(store.get('task', '1')!.fields, {'x': 'a'});
      expect(
        [
          for (final c in store.history(type: 'task', id: '1'))
            c.ops.single.value,
        ],
        ['a', 'b', 0],
      );
      expect(store.conflicts(), isEmpty);
    }
  });

  test('a new operation names every version it replaces', () {
    final first = a.commit('A', [
      set('1', {'x': 'a'}),
    ])!;
    final second = b.commit('B', [
      set('1', {'x': 'b'}),
    ])!;
    sync(a, b);
    final third = a.commit('Both', [
      set('1', {'x': 'c'}),
    ])!;
    expect(third.ops.single.base, [first.hlc, second.hlc]);
    expect(third.hlc.compareTo(second.hlc), greaterThan(0));
  });

  test('remote commits move the local clock forward', () {
    final ahead = Store.memory(
      clock: FakeClock(clock.current.add(const Duration(days: 9))),
      device: 'z',
    );
    addTearDown(ahead.close);
    final remote = ahead.commit('Ahead', [
      set('1', {'x': 'z'}),
    ])!;
    a.applyRemote([remote]);
    final local = a.commit('Edit', [
      set('1', {'x': 'a'}),
    ])!;
    expect(local.hlc.compareTo(remote.hlc), greaterThan(0));
    b.applyRemote([local]);
    b.applyRemote([remote]);
    expect(b.get('task', '1')!.fields, {'x': 'a'});
  });

  test('applying a commit twice does nothing', () {
    final commit = a.commit('Add', [
      set('1', {'x': 1}),
    ])!;
    b.applyRemote([commit, commit]);
    b.commit('Edit', [
      set('1', {'x': 2}),
    ]);
    b.applyRemote([commit]);
    expect(b.history(), hasLength(2));
    expect(b.get('task', '1')!.fields, {'x': 2});
    expect(
      b.commit('Next', [
        set('1', {'x': 3}),
      ])!.parents,
      hasLength(1),
    );
  });

  test('a commit can arrive before its parents', () {
    final one = a.commit('1', [
      set('1', {'x': 1, 'y': 1}),
    ])!;
    final two = a.commit('2', [
      set('1', {'x': 2}),
    ])!;
    final three = a.commit('3', [
      set('1', {'x': 3}),
    ])!;
    b.applyRemote([three]);
    expect(b.get('task', '1')!.fields, {'x': 3});
    b.applyRemote([one]);
    b.applyRemote([two]);
    expect(dump(b), dump(a));
    final next = b.commit('4', [
      set('1', {'x': 4}),
    ])!;
    expect(next.parents, [three.id]);
    expect(next.ops.single.base, [three.hlc]);
  });

  test('a bad commit refuses the whole batch', () async {
    final good = a.commit('Good', [
      set('1', {'x': 1}),
    ])!;
    final other = a.commit('Other', [
      set('1', {'x': 2}),
    ])!;
    final bad = Commit(
      id: other.id,
      parents: other.parents,
      device: other.device,
      hlc: other.hlc,
      message: 'Changed',
      ops: other.ops,
    );
    final events = <Set<String>>[];
    b.changes.listen(events.add);
    expect(() => b.applyRemote([good, bad]), throwsFormatException);
    await pumpEventQueue();
    expect(events, isEmpty);
    expect(b.history(), isEmpty);
    expect(b.all('task'), isEmpty);
    b.applyRemote([good]);
    expect(b.all('task'), hasLength(1));
  });

  group('text conflicts', () {
    Change diary(Map<String, Object?> fields) =>
        Change.set('diary', 'd', fields);

    void diverge() {
      a.commit('Start', [
        diary({'text': 'start', 'mood': 1}),
      ]);
      sync(a, b);
      a.commit('A', [
        diary({'text': 'from a'}),
      ]);
      clock.advance(const Duration(seconds: 1));
      b.commit('B', [
        diary({'text': 'from b'}),
      ]);
      sync(a, b);
    }

    test('list both texts, newest first, until one is saved', () {
      diverge();
      for (final store in [a, b]) {
        final conflict = store.conflicts().single;
        expect(
          (conflict.type, conflict.id, conflict.field),
          ('diary', 'd', 'text'),
        );
        expect(
          [for (final v in conflict.versions) v.value],
          ['from b', 'from a'],
        );
        expect([for (final v in conflict.versions) v.hlc.device], ['b', 'a']);
        expect(store.get('diary', 'd')!.fields['text'], 'from b');
      }
      a.commit('Join', [
        diary({'text': 'joined'}),
      ]);
      expect(a.conflicts(), isEmpty);
      sync(a, b);
      expect(b.conflicts(), isEmpty);
      expect(b.get('diary', 'd')!.fields['text'], 'joined');
    });

    test('are not reported for edits in a row while one is missing', () {
      final one = a.commit('1', [
        diary({'text': '1'}),
      ])!;
      final two = a.commit('2', [
        diary({'text': '2'}),
      ])!;
      final three = a.commit('3', [
        diary({'text': '3'}),
      ])!;
      b.applyRemote([one, three]);
      expect(b.conflicts(), isEmpty);
      expect(b.get('diary', 'd')!.fields['text'], '3');
      expect(b.history(type: 'diary', id: 'd'), hasLength(2));
      // There is no conflict to settle, so this is no change.
      expect(
        b.commit('Same', [
          diary({'text': '3'}),
        ]),
        isNull,
      );
      b.rebuild();
      expect(b.conflicts(), isEmpty);
      b.applyRemote([two]);
      expect(b.conflicts(), isEmpty);
      expect(dump(b), dump(a));
    });

    test('appear as soon as the missing commit arrives', () {
      final one = a.commit('1', [
        diary({'text': '1'}),
      ])!;
      final c = Store.memory(clock: clock, device: 'c');
      addTearDown(c.close);
      c.applyRemote([one]);
      final other = c.commit('C', [
        diary({'text': 'from c'}),
      ])!;
      final two = a.commit('2', [
        diary({'text': '2'}),
      ])!;
      clock.advance(const Duration(seconds: 1));
      final three = a.commit('3', [
        diary({'text': '3'}),
      ])!;

      // Without the missing commit nothing is hidden: the newest text shows
      // and every version that arrived is in the history.
      b.applyRemote([one, other, three]);
      expect(b.conflicts(), isEmpty);
      expect(b.get('diary', 'd')!.fields['text'], '3');
      expect([
        for (final commit in b.history(type: 'diary', id: 'd'))
          commit.ops.single.value,
      ], unorderedEquals(['3', 'from c', '1']));

      b.applyRemote([two]);
      expect(
        [for (final v in b.conflicts().single.versions) v.value],
        ['3', 'from c'],
      );
    });

    test('are only held back in the field with the missing commit', () {
      final one = a.commit('1', [
        diary({'text': 'x', 'mood': 1}),
      ])!;
      a.commit('2', [
        diary({'mood': 2}),
      ]);
      final three = a.commit('3', [
        diary({'mood': 3}),
      ])!;
      final other = b.commit('B', [
        diary({'text': 'y'}),
      ])!;
      final c = Store.memory(clock: clock, device: 'c');
      addTearDown(c.close);
      c.applyRemote([one, three, other]);
      expect(c.conflicts(), hasLength(1));
    });

    test('can be settled by keeping the text already shown', () {
      diverge();
      expect(
        a.commit('Keep', [
          diary({'text': 'from b'}),
        ]),
        isNotNull,
      );
      expect(a.conflicts(), isEmpty);
      expect(a.get('diary', 'd')!.fields['text'], 'from b');
      expect(
        a.commit('Keep', [
          diary({'text': 'from b'}),
        ]),
        isNull,
      );
    });

    test('stay open when another field is edited or restored', () {
      diverge();
      final mood = a.commit('Mood', [
        diary({'mood': 5}),
      ])!;
      a.commit('Mood', [
        diary({'mood': 6}),
      ]);
      expect(a.conflicts(), hasLength(1));
      a.restore(mood.id);
      expect(a.get('diary', 'd')!.fields['mood'], 5);
      expect(a.conflicts(), hasLength(1));
    });

    test('are settled by restoring one of the texts', () {
      diverge();
      final fromA = a.history().firstWhere((c) => c.message == 'A');
      a.restore(fromA.id);
      expect(a.get('diary', 'd')!.fields['text'], 'from a');
      expect(a.conflicts(), isEmpty);
    });

    test('exist only for long text, and only when the values differ', () {
      for (final (type, field) in [
        ('topic', 'notes'),
        ('event', 'notes'),
        ('session', 'notes'),
        ('task', 'notes'),
        ('diary', 'mood'),
      ]) {
        a.commit('A', [
          Change.set(type, '1', {field: 'a'}),
        ]);
        b.commit('B', [
          Change.set(type, '1', {field: 'b'}),
        ]);
      }
      a.commit('A', [
        diary({'text': 'same'}),
      ]);
      b.commit('B', [
        diary({'text': 'same'}),
      ]);
      sync(a, b);
      expect([
        for (final c in a.conflicts()) '${c.type}.${c.field}',
      ], unorderedEquals(['topic.notes', 'event.notes', 'session.notes']));
    });

    test('of a deleted record are not listed', () {
      diverge();
      a.commit('Delete', [const Change.delete('diary', 'd')]);
      expect(a.conflicts(), isEmpty);
      a.commit('Back', [
        diary({'mood': 2}),
      ]);
      expect(a.conflicts(), hasLength(1));
    });
  });

  group('a seen value', () {
    Change text(Object? value, {required Object? seen}) =>
        Change.set('diary', 'd', {'text': value}, seen: {'text': seen});
    List<Object?> texts(Store store) => [
      for (final conflict in store.conflicts())
        for (final version in conflict.versions) version.value,
    ];

    test('keeps a text that arrived while the user was typing', () {
      a.commit('Start', [text('start', seen: null)]);
      sync(a, b);
      clock.advance(const Duration(hours: 1));
      b.commit('B', [text('from b', seen: 'start')]);
      clock.advance(const Duration(hours: -1));
      sync(a, b);
      final mine = a.commit('A', [text('from a', seen: 'start')])!;
      // `start` was replaced by B already, and B's text was not seen.
      expect(mine.ops.single.base, isEmpty);
      expect(mine.toJson().toString(), isNot(contains('seen')));
      sync(a, b);
      for (final store in [a, b]) {
        expect(store.get('diary', 'd')!.fields['text'], 'from a');
        expect(texts(store), ['from a', 'from b']);
      }
    });

    test('lets autosave replace only its own text', () {
      a.commit('Start', [text('start', seen: null)]);
      sync(a, b);
      b.commit('B', [text('from b', seen: 'start')]);
      sync(a, b);
      final one = a.commit('A', [text('a', seen: 'start')])!;
      final two = a.commit('A', [text('a+', seen: 'a')])!;
      expect(two.ops.single.base, [one.hlc]);
      expect(a.commit('A', [text('a+', seen: 'a+')]), isNull);
      expect(texts(a), ['a+', 'from b']);
      a.commit('Settle', [
        const Change.set('diary', 'd', {'text': 'joined'}),
      ]);
      expect(texts(a), isEmpty);
      sync(a, b);
      expect(dump(b), dump(a));
      expect(dump(b), {
        'diary/d': {'text': 'joined'},
      });
    });

    test('replaces a version that equals it, also an older one', () {
      a.commit('A', [text('a', seen: null)]);
      clock.advance(const Duration(seconds: 1));
      b.commit('B', [text('b', seen: null)]);
      sync(a, b);
      expect(texts(a), ['b', 'a']);
      a.commit('A', [text('a+', seen: 'a')]);
      expect(texts(a), ['a+', 'b']);
      // Typing what is already shown still replaces the text it came from.
      b.commit('B', [text('b', seen: 'a')]);
      expect(texts(b), isEmpty);
    });

    test('that matches nothing replaces nothing', () {
      a.commit('A', [text('a', seen: null)]);
      a.commit('A', [text('b', seen: 'never written')]);
      expect(texts(a), ['b', 'a']);
      expect(a.commit('A', [text('b', seen: 'never written')]), isNull);
    });

    test('can be empty, so new entries on two devices conflict', () {
      for (final empty in ['', null]) {
        final id = 'new-$empty';
        Change first(String value) =>
            Change.set('diary', id, {'text': value}, seen: {'text': empty});
        b.commit('B', [first('from b')]);
        sync(a, b);
        a.commit('A', [first('from a')]);
        final conflict = a.conflicts().singleWhere((c) => c.id == id);
        expect(
          [for (final version in conflict.versions) version.value],
          ['from a', 'from b'],
        );
      }
    });

    test('that is empty replaces a text that is empty in any way', () {
      final one = a.commit('A', [text('', seen: null)])!;
      final two = a.commit('A', [text('x', seen: null)])!;
      expect(two.ops.single.base, [one.hlc]);
      a.commit('A', [text(null, seen: 'x')]);
      a.commit('A', [text('y', seen: '')]);
      expect(texts(a), isEmpty);
    });

    test('that is empty replaces the text of a deleted entry', () {
      a.commit('A', [text('old', seen: null)]);
      a.commit('Delete', [const Change.delete('diary', 'd')]);
      a.commit('New', [text('new', seen: '')]);
      expect(texts(a), isEmpty);
      expect(a.get('diary', 'd')!.fields['text'], 'new');
      a.commit('Delete', [const Change.delete('diary', 'd')]);
      a.commit('Edit', [text('mine', seen: 'something else')]);
      expect(texts(a), ['mine', 'new']);
    });

    test('changes nothing in fields that cannot conflict', () {
      final one = a.commit('A', [
        set('1', {'x': 1}),
      ])!;
      final two = a.commit('A', [
        const Change.set('task', '1', {'x': 2}, seen: {'x': 9}),
      ])!;
      expect(two.ops.single.base, [one.hlc]);
    });

    test('adds up over several changes in one commit', () {
      final one = a.commit('A', [text('a', seen: null)])!;
      final other = b.commit('B', [text('b', seen: null)])!;
      sync(a, b);
      final both = a.commit('Both', [
        text('b', seen: 'a'),
        text('b', seen: 'b'),
      ])!;
      expect(both.ops.single.base, [one.hlc, other.hlc]);
      b.commit('All', [
        text('c', seen: 'nothing'),
        const Change.set('diary', 'd', {'text': 'c'}),
      ]);
      expect(texts(b), isEmpty);
    });

    test('must be JSON', () {
      expect(
        () => a.commit('A', [text('a', seen: DateTime(2026))]),
        throwsArgumentError,
      );
      expect(a.history(), isEmpty);
    });
  });

  test('any arrival order gives the same records', () {
    var typed = 0;
    var withConflicts = 0;
    for (var seed = 0; seed < 5; seed++) {
      final random = Random(seed);
      final clocks = [
        for (var i = 0; i < 3; i++)
          FakeClock(clock.current.add(Duration(seconds: 40 * i))),
      ];
      final devices = [
        for (var i = 0; i < 3; i++)
          Store.memory(clock: clocks[i], device: 'd$i'),
      ];
      final types = ['task', 'diary'];
      for (var i = 0; i < 200; i++) {
        final n = random.nextInt(3);
        // Sometimes backwards, sometimes standing still.
        clocks[n].advance(Duration(seconds: random.nextInt(20) - 6));
        final type = types[random.nextInt(2)];
        final id = '${random.nextInt(4)}';
        switch (random.nextInt(12)) {
          case 0:
            devices[n].commit('Delete', [Change.delete(type, id)]);
          case 1:
            final history = devices[n].history();
            if (history.isNotEmpty) {
              devices[n].restore(history[random.nextInt(history.length)].id);
            }
          case 2:
            sync(devices[n], devices[(n + 1) % 3]);
          case 3 || 4 || 5:
            // An editor that saw the current text, an old one or none.
            final before = _live(devices[n].commitsSince({}), id);
            final wasDeleted = devices[n].get('diary', id)?.deleted ?? false;
            final seen = switch (random.nextInt(4)) {
              0 => null,
              1 => random.nextInt(50),
              _ => devices[n].get('diary', id)?.fields['text'],
            };
            final commit = devices[n].commit('Typed', [
              Change.set(
                'diary',
                id,
                {'text': random.nextInt(50)},
                seen: {'text': seen},
              ),
            ]);
            for (final op in commit?.ops ?? const <Op>[]) {
              if (op.field != 'text') continue;
              typed++;
              expect(op.base, [
                for (final (hlc, op) in before)
                  if (op.value == seen || wasDeleted && seen == null) hlc,
              ]);
            }
          default:
            devices[n].commit('Edit', [
              Change.set(type, id, {
                ['text', 'x', 'y'][random.nextInt(3)]: random.nextInt(50),
              }),
            ]);
        }
      }
      final commits = {
        for (final device in devices)
          for (final commit in device.commitsSince({})) commit.id: commit,
      }.values.toList();
      final expected = _model(commits);
      if (expected.keys.any((key) => key.startsWith('conflict'))) {
        withConflicts++;
      }
      for (final device in devices) {
        device.applyRemote(commits);
        expect(dump(device), expected);
        device.rebuild();
        expect(dump(device), expected);
        device.close();
      }
      for (var order = 0; order < 20; order++) {
        final store = Store.memory(clock: clock, device: 'fresh');
        final shuffled = [...commits]..shuffle(random);
        while (shuffled.isNotEmpty) {
          final size = min(shuffled.length, 1 + random.nextInt(9));
          store.applyRemote(shuffled.sublist(0, size));
          shuffled.removeRange(0, size);
        }
        expect(dump(store), expected, reason: 'seed $seed, order $order');
        final heads = store.commit('Next', [
          set('new', {'x': 1}),
        ])!.parents;
        final parents = {for (final c in commits) ...c.parents};
        expect(
          heads,
          [
            for (final c in commits)
              if (!parents.contains(c.id)) c.id,
          ]..sort(),
        );
        store.close();
      }
    }
    expect(typed, greaterThan(50));
    expect(withConflicts, greaterThan(0));
  });
}

/// The versions of a diary text that no commit has replaced, oldest first.
List<(Hlc, Op)> _live(List<Commit> commits, String id) {
  final ops = [
    for (final commit in commits)
      for (final op in commit.ops)
        if (op.type == 'diary' && op.id == id && op.field == 'text')
          (commit.hlc, op),
  ];
  final replaced = {for (final (_, op) in ops) ...op.base};
  return [
    for (final item in ops)
      if (!replaced.contains(item.$1)) item,
  ];
}

/// The merge rules written the slow, obvious way, in the shape of [dump].
Map<String, Object?> _model(List<Commit> commits) {
  final fields = <(String, String), Map<String, List<(Hlc, Op)>>>{};
  for (final commit in commits) {
    for (final op in commit.ops) {
      ((fields[(op.type, op.id)] ??= {})[op.field] ??= []).add((
        commit.hlc,
        op,
      ));
    }
  }
  final result = <String, Object?>{};
  final conflicts = <String, Object?>{};
  for (final (type, id) in fields.keys) {
    final values = <String, Object?>{};
    final texts = <Object?>[];
    fields[(type, id)]!.forEach((field, ops) {
      final replaced = {for (final (_, op) in ops) ...op.base};
      final live = [
        for (final item in ops)
          if (!replaced.contains(item.$1)) item,
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      if (!live.first.$2.removed) values[field] = live.first.$2.value;
      if (type == 'diary' && field == 'text') {
        texts.addAll({for (final (_, op) in live) op.value});
      }
    });
    final deleted = values.remove(deletedField) == true;
    result['$type/$id'] = deleted ? _deletedText(values) : values;
    if (texts.length > 1 && !deleted) {
      conflicts['conflict $type/$id/text'] = texts;
    }
  }
  return {...result, ...conflicts};
}

String _deletedText(Map<String, Object?> values) {
  final sorted = {
    for (final key in values.keys.toList()..sort()) key: values[key],
  };
  return 'deleted ${canonicalJson(sorted)}';
}
