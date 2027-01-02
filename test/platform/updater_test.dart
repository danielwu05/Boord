@TestOn('linux')
library;

import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:borrd/platform/updater.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the running app, which the helper waits for.
class _Updater extends LinuxUpdater {
  _Updater(this.running, {super.app, super.home, super.exit});

  final int running;

  @override
  Future<(String, List<String>)> helper(File file) async {
    final (program, arguments) = await super.helper(file);
    return (program, [for (final a in arguments) a == '$pid' ? '$running' : a]);
  }
}

void main() {
  late Directory home;
  late File app, archive;
  late Process running;

  setUp(() async {
    home = Directory.systemTemp.createTempSync("borrd test's home ");
    addTearDown(() => home.deleteSync(recursive: true));
    app = File('${home.path}/.local/opt/borrd/borrd')
      ..createSync(recursive: true)
      ..writeAsStringSync('old');
    final files = Directory('${home.path}/files/borrd-9.0.0-linux-x64/app')
      ..createSync(recursive: true);
    final started = File(
      '${files.path}/borrd',
    )..writeAsStringSync('#!/bin/sh\necho new > "\$(dirname "\$0")/started"\n');
    Process.runSync('chmod', ['+x', started.path]);
    for (final name in ['install.sh', 'borrd.png']) {
      File('linux/package/$name').copySync('${files.parent.path}/$name');
    }
    final download = Directory('${home.path}/download')..createSync();
    archive = File('${download.path}/borrd-9.0.0-linux-x64.tar.gz');
    final packed = Process.runSync('tar', [
      '-C',
      files.parent.parent.path,
      '-czf',
      archive.path,
      'borrd-9.0.0-linux-x64',
    ]);
    expect(packed.exitCode, 0);
    running = await Process.start('sleep', ['60']);
    addTearDown(running.kill);
  });

  test('only the installed app can update itself', () {
    expect(
      LinuxUpdater(app: app.path, home: home.path).fileFor('9.0.0'),
      'borrd-9.0.0-linux-x64.tar.gz',
    );
    expect(
      LinuxUpdater(app: '/usr/bin/borrd', home: home.path).fileFor('9.0.0'),
      isNull,
    );
  });

  test('the new version takes the place of the old one and starts', () async {
    await _Updater(
      running.pid,
      app: app.path,
      home: home.path,
      exit: () async => AppExitResponse.exit,
    ).install(archive);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(app.readAsStringSync(), 'old', reason: 'the app still runs');

    running.kill();
    final started = File('${app.parent.path}/started');
    for (var i = 0; i < 100 && !started.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(started.existsSync(), isTrue);
    expect(app.readAsStringSync(), contains('new'));
    expect(archive.parent.existsSync(), isFalse);
  });

  test('nothing happens when the app may not close', () async {
    final updater = _Updater(
      running.pid,
      app: app.path,
      home: home.path,
      exit: () async => AppExitResponse.cancel,
    );
    await expectLater(
      updater.install(archive),
      throwsA(isA<UpdateException>()),
    );
    running.kill();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(app.readAsStringSync(), 'old');
  });

  test('a broken archive is refused before the app closes', () async {
    archive.writeAsStringSync('not an archive');
    var closed = false;
    final updater = _Updater(
      running.pid,
      app: app.path,
      home: home.path,
      exit: () async {
        closed = true;
        return AppExitResponse.exit;
      },
    );
    await expectLater(
      updater.install(archive),
      throwsA(isA<UpdateException>()),
    );
    expect(closed, isFalse);
  });
}
