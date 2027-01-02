import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

final updaterProvider = Provider<Updater>((ref) => systemUpdater());

class UpdateException implements Exception {
  const UpdateException(this.message);

  /// A sentence that can be shown to the user.
  final String message;

  @override
  String toString() => message;
}

/// Replaces this app with a newer version of itself.
abstract class Updater {
  /// The file of a release that [install] takes here, or null when this copy of
  /// the app cannot replace itself.
  String? fileFor(String version);

  /// What happens after the download, for the user.
  String get next;

  /// An empty folder for the download, which only this app can write to.
  Future<Directory> folder();

  /// Installs [file]. Where the app has to close for that, it closes, and the
  /// new version opens by itself. Throws an [UpdateException].
  Future<void> install(File file);
}

/// The one for the system this runs on.
Updater systemUpdater() => switch (defaultTargetPlatform) {
  TargetPlatform.android when Platform.isAndroid => AndroidUpdater(),
  TargetPlatform.linux when Platform.isLinux => LinuxUpdater(),
  TargetPlatform.windows when Platform.isWindows => WindowsUpdater(),
  _ => const NoUpdater(),
};

class NoUpdater implements Updater {
  const NoUpdater();

  @override
  String? fileFor(String version) => null;

  @override
  String get next => '';

  @override
  Future<Directory> folder() => throw UnsupportedError('No updates here');

  @override
  Future<void> install(File file) => throw UnsupportedError('No updates here');
}

/// Hands the file to Android, which asks the user and only takes it with the
/// same key as the installed app.
class AndroidUpdater implements Updater {
  static const _channel = MethodChannel('io.github.danielwu05.borrd/update');

  @override
  String? fileFor(String version) => 'borrd-$version.apk';

  @override
  String get next => 'Android then asks whether to install it.';

  /// `MainActivity` and `update_files.xml` know this folder.
  @override
  Future<Directory> folder() async =>
      _empty(Directory('${(await getTemporaryDirectory()).path}/update'));

  @override
  Future<void> install(File file) async {
    final bool? opened;
    try {
      opened = await _channel.invokeMethod<bool>('install', file.path);
    } on PlatformException {
      throw const UpdateException('Android could not open the update.');
    }
    if (opened != true) {
      throw const UpdateException(
        'Allow borrd to install apps in the settings that just opened. Then '
        'come back and press the button again.',
      );
    }
  }
}

/// Starts a small helper, closes the app, and lets the helper do the rest.
abstract class _DesktopUpdater implements Updater {
  _DesktopUpdater(this.app, this._exit);

  /// The file of the running app.
  final String app;
  final Future<AppExitResponse> Function() _exit;

  @override
  String get next => 'borrd then closes, and opens again as the new version.';

  /// The program, and its arguments, that waits until this app has ended and
  /// then installs [file] and opens the app.
  @visibleForOverriding
  Future<(String, List<String>)> helper(File file);

  /// Ends the helper again, before it did anything.
  @visibleForOverriding
  void cancel(int helper) => Process.killPid(helper);

  @override
  Future<Directory> folder() async =>
      Directory.systemTemp.createTemp('borrd-update-');

  @override
  Future<void> install(File file) async {
    final int helperId;
    try {
      final (program, arguments) = await helper(file);
      final process = await Process.start(
        program,
        arguments,
        mode: ProcessStartMode.detached,
        workingDirectory: Directory.systemTemp.path,
      );
      helperId = process.pid;
    } on IOException {
      throw const UpdateException('The update could not be started.');
    }
    if (await _exit() == AppExitResponse.cancel) {
      cancel(helperId);
      throw const UpdateException(
        'The update waits, because something you typed is not saved yet. Save '
        'it, then press the button again.',
      );
    }
  }
}

Future<AppExitResponse> _leave() =>
    ServicesBinding.instance.exitApplication(AppExitType.cancelable);

/// For the app that `install.sh` has put into the home folder.
class LinuxUpdater extends _DesktopUpdater {
  LinuxUpdater({
    String? app,
    String? home,
    Future<AppExitResponse> Function() exit = _leave,
  }) : _home = home ?? Platform.environment['HOME'] ?? '',
       super(app ?? Platform.resolvedExecutable, exit);

  final String _home;

  @override
  String? fileFor(String version) => app == '$_home/.local/opt/borrd/borrd'
      ? 'borrd-$version-linux-x64.tar.gz'
      : null;

  @override
  Future<(String, List<String>)> helper(File file) async {
    final folder = file.parent.path;
    // Unpacked while the app is still here to say when that fails.
    final name = file.uri.pathSegments.last.replaceFirst('.tar.gz', '');
    final unpacked = await Process.run('tar', [
      '-xzf',
      file.path,
      '-C',
      folder,
    ]);
    if (unpacked.exitCode != 0 ||
        !File('$folder/$name/install.sh').existsSync()) {
      throw const UpdateException('The update could not be unpacked.');
    }
    return (
      '/bin/sh',
      [
        '-c',
        r'''
n=0
while [ -e "/proc/$1/exe" ] && [ $n -lt 300 ]; do sleep 0.2; n=$((n + 1)); done
[ -e "/proc/$1/exe" ] && exit 1
HOME=$4 sh "$2/$3/install.sh" > /dev/null 2>&1
rm -rf "$2"
exec "$5" > /dev/null 2>&1
''',
        'borrd-update',
        '$pid',
        folder,
        name,
        _home,
        app,
      ],
    );
  }
}

/// For the app that the installer has put there.
class WindowsUpdater extends _DesktopUpdater {
  WindowsUpdater({
    String? app,
    Future<AppExitResponse> Function() exit = _leave,
  }) : super(app ?? Platform.resolvedExecutable, exit);

  @override
  String? fileFor(String version) =>
      File('${File(app).parent.path}\\unins000.exe').existsSync()
      ? 'borrd-$version-windows-x64-setup.exe'
      : null;

  @override
  Future<(String, List<String>)> helper(File file) async => (
    file.path,
    // borrd.iss waits for the process in the last argument, and opens the new
    // version because of it.
    ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/update=$pid'],
  );

  /// The installer runs as a child of the program that was started.
  @override
  void cancel(int helper) =>
      Process.runSync('taskkill', ['/F', '/T', '/PID', '$helper']);
}

Future<Directory> _empty(Directory folder) async {
  if (folder.existsSync()) await folder.delete(recursive: true);
  return folder.create(recursive: true);
}

/// For tests.
class FakeUpdater implements Updater {
  /// What [install] got.
  final installed = <String>[];
  String? problem;
  bool canInstall = true;
  final folders = <Directory>[];

  @override
  String? fileFor(String version) => canInstall ? 'borrd-$version.test' : null;

  @override
  String get next => 'Then it restarts.';

  @override
  Future<Directory> folder() async {
    final folder = Directory.systemTemp.createTempSync('borrd-test-');
    folders.add(folder);
    return folder;
  }

  @override
  Future<void> install(File file) async {
    if (problem case final problem?) throw UpdateException(problem);
    installed.add(file.readAsStringSync());
  }
}
