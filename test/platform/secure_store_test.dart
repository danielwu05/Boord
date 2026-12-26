import 'dart:async';
import 'dart:io';

import 'package:borrd/platform/secure_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the native side of flutter_secure_storage, so no test ever
/// reaches the real keyring.
class _Native {
  final values = <String, String>{};
  final options = <Map<Object?, Object?>>[];
  PlatformException? error;
  bool dropsWrites = false;

  bool readsFail = false;

  /// Reads fail once something was written.
  bool unreadableAfterWrite = false;
  bool _written = false;

  /// The next read after a write is held too.
  bool get hangsAfterWrite => _hangsAfterWrite;
  bool _hangsAfterWrite = false;
  set hangsAfterWrite(bool on) {
    _hangsAfterWrite = on;
    _written = false;
  }

  /// Methods that take effect and answer only after [release].
  final hangs = <String>{};
  final _held = <Completer<void>>[];

  /// Lets the held calls through, in order, as a keyring that wakes up does.
  Future<void> release() async {
    hangs.clear();
    for (final call in _held) {
      call.complete();
      await pumpEventQueue();
    }
    _held.clear();
  }

  Future<Object?> handle(MethodCall call) async {
    final args = call.arguments as Map<Object?, Object?>;
    options.add(args['options']! as Map<Object?, Object?>);
    if (hangs.contains(call.method) ||
        call.method == 'read' && hangsAfterWrite && _written) {
      final held = Completer<void>();
      _held.add(held);
      await held.future;
    }
    if (error case final error?) throw error;
    if (call.method == 'read' &&
        (readsFail || unreadableAfterWrite && _written)) {
      throw PlatformException(code: 'Libsecret error');
    }
    final key = args['key']! as String;
    switch (call.method) {
      case 'read':
        return values[key];
      case 'write':
        _written = true;
        if (!dropsWrites) values[key] = args['value']! as String;
      case 'delete':
        if (!dropsWrites) values.remove(key);
      default:
        throw MissingPluginException(call.method);
    }
    return null;
  }
}

const _platforms = [
  TargetPlatform.android,
  TargetPlatform.iOS,
  TargetPlatform.linux,
  TargetPlatform.macOS,
  TargetPlatform.windows,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final keyringMissing = PlatformException(
    code: 'Libsecret error',
    message: 'secret_service_get_sync: no such name',
  );
  late _Native native;
  late Directory folder;
  late PluginSecureStore store;

  setUp(() async {
    native = _Native();
    messenger.setMockMethodCallHandler(channel, native.handle);
    folder = await Directory.systemTemp.createTemp('borrd_store');
    store = PluginSecureStore(folder: () async => folder);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    await folder.delete(recursive: true);
  });

  Matcher fails([String? text]) => throwsA(
    isA<SecureStoreException>().having(
      (e) => e.message,
      'message',
      contains(text ?? ''),
    ),
  );

  test('a written value reads back, and null removes it', () async {
    expect(await store.read('k'), isNull);
    await store.write('k', 'one');
    expect(await store.read('k'), 'one');
    await store.write('k', null);
    expect(await store.read('k'), isNull);
    expect(native.values, isEmpty);
  });

  test('a missing keyring refuses a write with a readable reason', () async {
    native.error = keyringMissing;
    await expectLater(store.write('k', 'v'), fails('keyring is not available'));
    expect(await store.read('k'), isNull, reason: 'nothing was ever stored');
  });

  test('a locked keyring says so', () async {
    native.error = PlatformException(code: 'KeyringLocked');
    await expectLater(store.write('k', 'v'), fails('keyring is locked'));
  });

  test('a write the platform drops is reported', () async {
    native.dropsWrites = true;
    await expectLater(store.write('k', 'v'), fails());
    expect(await store.read('k'), isNull);
  });

  test('a removal the platform drops is reported and still known', () async {
    await store.write('k', 'v');
    native.dropsWrites = true;
    await expectLater(store.write('k', null), fails());
    native.error = keyringMissing;
    await expectLater(store.read('k'), fails());
  });

  test('a stored value that cannot be read is an error, not null', () async {
    await store.write('k', 'v');
    native.error = keyringMissing;
    final restarted = PluginSecureStore(folder: () async => folder);
    await expectLater(restarted.read('k'), fails('keyring is not available'));
  });

  for (final platform in _platforms) {
    test(
      'a stored value that vanished on ${platform.name} is an error',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        await store.write('k', 'v');
        native.values.clear();
        await expectLater(store.read('k'), fails('lost'));
        await store.write('k', 'again');
        expect(await store.read('k'), 'again');
      },
    );

    test('an error without a mark on ${platform.name}', () async {
      debugDefaultTargetPlatformOverride = platform;
      native.error = PlatformException(code: 'broken');
      if (platform == TargetPlatform.linux) {
        expect(await store.read('k'), isNull);
      } else {
        await expectLater(store.read('k'), fails('not available'));
      }
    });
  }

  group('a failed write without a mark', () {
    // As after a crash between storing the value and marking it.
    setUp(() => native.values['k'] = 'old');

    test('puts the earlier value back when it cannot be checked', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      native.unreadableAfterWrite = true;
      await expectLater(store.write('k', 'new'), fails());
      expect(native.values, {'k': 'old'});
      native.unreadableAfterWrite = false;
      expect(await store.read('k'), 'old');
    });

    test('keeps the earlier value when the write is dropped', () async {
      native.dropsWrites = true;
      await expectLater(store.write('k', 'new'), fails());
      native.dropsWrites = false;
      expect(await store.read('k'), 'old');
    });

    test('never deletes what could not be read before', () async {
      native
        ..readsFail = true
        ..dropsWrites = true;
      await expectLater(store.write('k', 'new'), fails());
      native.dropsWrites = false;
      await expectLater(store.write('k', 'new'), fails());
      expect(native.values, isNotEmpty);
    });
  });

  test('a new value that cannot be checked is taken out again', () async {
    native.unreadableAfterWrite = true;
    await expectLater(store.write('k', 'new'), fails());
    expect(native.values, isEmpty);
  });

  test('a call that never answers ends in an error', () async {
    store = PluginSecureStore(
      folder: () async => folder,
      patience: const Duration(milliseconds: 20),
    );
    await store.write('k', 'v');
    native.hangs.add('read');
    await expectLater(store.read('k'), fails('did not answer'));
    await expectLater(store.write('k', 'w'), fails('did not answer'));
    expect(native.values, {'k': 'v'}, reason: 'nothing was written');
    native.hangs
      ..clear()
      ..add('write');
    await expectLater(store.write('k', 'w'), fails('did not answer'));
    native.hangs.clear();
    expect(await store.read('k'), 'v');
  });

  for (final platform in [TargetPlatform.linux, TargetPlatform.android]) {
    group('a call that answers late on ${platform.name}', () {
      const patience = Duration(milliseconds: 40);

      setUp(() {
        debugDefaultTargetPlatformOverride = platform;
        store = PluginSecureStore(
          folder: () async => folder,
          patience: patience,
        );
      });

      /// What a restarted app finds after every late step has run.
      Future<String?> afterRestart() async {
        await native.release();
        await Future<void>.delayed(patience * 4);
        await pumpEventQueue();
        final restarted = PluginSecureStore(folder: () async => folder);
        await restarted.read('k');
        return restarted.read('k');
      }

      test('removal times out, retry succeeds', () async {
        await store.write('k', 'v');
        native.hangs.addAll(['write', 'delete']);
        await expectLater(store.write('k', null), fails('in time'));
        native.hangs.clear();
        await store.write('k', null);
        expect(await afterRestart(), isNull);
        expect(native.values, isEmpty);
      });

      test('removal times out while the retry waits', () async {
        await store.write('k', 'v');
        native.hangs.add('delete');
        await expectLater(store.write('k', null), fails('in time'));
        await native.release();
        await store.write('k', null);
        expect(await afterRestart(), isNull);
      });

      test('a change times out, another one succeeds', () async {
        await store.write('k', 'old');
        native.hangs.add('write');
        await expectLater(store.write('k', 'first'), fails('in time'));
        native.hangs.clear();
        await store.write('k', 'second');
        expect(await afterRestart(), 'second');
      });

      test('a first value times out, then nothing is wanted', () async {
        native.hangs.add('write');
        await expectLater(store.write('k', 'first'), fails('in time'));
        native.hangs.clear();
        await store.write('k', null);
        expect(await afterRestart(), isNull);
      });

      test('a failed change or removal is taken back', () async {
        await store.write('k', 'old');
        for (final value in ['new', null]) {
          native.hangs.addAll(['write', 'delete']);
          await expectLater(store.write('k', value), fails('in time'));
          expect(await afterRestart(), 'old', reason: '$value');
        }
      });

      test('a check that times out is taken back too', () async {
        await store.write('k', 'old');
        native.hangsAfterWrite = true;
        await expectLater(store.write('k', 'new'), fails('in time'));
        native.hangsAfterWrite = false;
        expect(await afterRestart(), 'old');
      });
    });
  }

  test('only a lost or missing value is reported as lasting', () async {
    Future<bool> temporary() => store
        .read('k')
        .then<bool>((_) => fail('no error'))
        .onError<SecureStoreException>((error, _) => error.temporary);

    store = PluginSecureStore(
      folder: () async => folder,
      patience: const Duration(milliseconds: 20),
    );
    await store.write('k', 'v');
    native.error = keyringMissing;
    expect(await temporary(), isFalse);
    native.error = PlatformException(code: 'KeyringLocked');
    expect(await temporary(), isTrue);
    await expectLater(store.read('k'), fails('Unlock it'));
    native.error = null;
    native.hangs.add('read');
    expect(await temporary(), isTrue);
    await expectLater(store.read('k'), fails('Unlock it'));
    await native.release();
    native.values.clear();
    expect(await temporary(), isFalse);
  });

  test('the mark path is offered on Linux while a value is marked', () async {
    expect(await store.markPath('k'), isNull);
    await store.write('k', 'v');
    final path = await store.markPath('k');
    expect(path, '${folder.path}/secure_store/k.stored');
    native.error = keyringMissing;
    await expectLater(store.read('k'), fails());
    await File(path!).delete();
    expect(await store.read('k'), isNull, reason: 'deleting it resets the key');
    native.error = null;
    await store.write('k', 'v');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await store.markPath('k'), isNull);
  });

  test('iOS keeps the marks in a folder that backups leave out', () async {
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final asked = <String>[];
    messenger.setMockMethodCallHandler(paths, (call) async {
      asked.add(call.method);
      return folder.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await PluginSecureStore().write('k', 'v');
    expect(asked.toSet(), {'getApplicationCacheDirectory'});
  });

  test('a value found without a mark is marked again', () async {
    native.values['k'] = 'v';
    expect(await store.read('k'), 'v');
    native.error = keyringMissing;
    await expectLater(store.read('k'), fails());
  });

  test('Android never erases what it cannot decrypt', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await store.read('k');
    expect(native.options.single['resetOnError'], 'false');
  });

  test('macOS uses the keychain that needs no provisioning profile', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await store.read('k');
    expect(native.options.single['usesDataProtectionKeychain'], 'false');
    expect(native.options.single['accessibility'], 'unlocked_this_device');
  });

  test('the fake behaves like the real store', () async {
    final fake = FakeSecureStore();
    fake.problem = 'No keyring.';
    expect(await fake.read('k'), isNull);
    await expectLater(fake.write('k', 'v'), fails('No keyring.'));
    fake.problem = null;
    await fake.write('k', 'v');
    expect(await fake.read('k'), 'v');
    fake.problem = 'No keyring.';
    await expectLater(fake.read('k'), fails('No keyring.'));
  });
}
