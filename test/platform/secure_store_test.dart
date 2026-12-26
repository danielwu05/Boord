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

  Future<Object?> handle(MethodCall call) async {
    final args = call.arguments as Map<Object?, Object?>;
    options.add(args['options']! as Map<Object?, Object?>);
    if (error case final error?) throw error;
    final key = args['key']! as String;
    switch (call.method) {
      case 'read':
        return values[key];
      case 'write':
        if (!dropsWrites) values[key] = args['value']! as String;
      case 'delete':
        if (!dropsWrites) values.remove(key);
      default:
        throw MissingPluginException(call.method);
    }
    return null;
  }
}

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

  for (final platform in [TargetPlatform.linux, TargetPlatform.windows]) {
    test(
      'a stored value that vanished on ${platform.name} is an error',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        await store.write('k', 'v');
        native.values.clear();
        await expectLater(store.read('k'), fails());
        await store.write('k', 'again');
        expect(await store.read('k'), 'again');
      },
    );
  }

  test(
    'an empty answer is trusted on iOS, where a new phone has none',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await store.write('k', 'v');
      native.values.clear();
      expect(await store.read('k'), isNull);
    },
  );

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
