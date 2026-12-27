import 'dart:io';

import 'package:borrd/platform/autostart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('on Linux', () {
    late Directory home;
    late File file;
    setUp(() {
      home = Directory.systemTemp.createTempSync('borrd_autostart');
      file = File(
        '${home.path}/.config/autostart/io.github.danielwu05.borrd.desktop',
      );
    });
    tearDown(() => home.deleteSync(recursive: true));
    LinuxAutostart autostart([String app = '/opt/borrd/borrd']) =>
        LinuxAutostart(app: app, environment: {'HOME': home.path});

    test('goes on and off', () {
      expect(autostart().isOn, isFalse);
      autostart().set(false);
      autostart().set(true);
      expect(autostart().isOn, isTrue);
      expect(file.readAsStringSync(), contains('Exec="/opt/borrd/borrd"\n'));
      autostart().set(false);
      expect(autostart().isOn, isFalse);
      expect(file.existsSync(), isFalse);
    });

    test('is off for a borrd in another place, until it is set again', () {
      autostart('/old/borrd').set(true);
      expect(autostart().isOn, isFalse);
      autostart().set(true);
      expect(autostart().isOn, isTrue);
    });

    test('is off when the desktop turned it off', () {
      for (final line in ['Hidden=true', 'X-GNOME-Autostart-enabled=false']) {
        autostart().set(true);
        file.writeAsStringSync('$line\n', mode: FileMode.append);
        expect(autostart().isOn, isFalse, reason: line);
      }
    });

    test('escapes special characters in the path', () {
      autostart(r'/a b/50%/$x/borrd').set(true);
      expect(file.readAsStringSync(), contains(r'Exec="/a b/50%%/\\$x/borrd"'));
      expect(autostart(r'/a b/50%/$x/borrd').isOn, isTrue);
    });

    test('uses XDG_CONFIG_HOME', () {
      LinuxAutostart(
        app: '/borrd',
        environment: {'HOME': '/nowhere', 'XDG_CONFIG_HOME': home.path},
      ).set(true);
      expect(Directory('${home.path}/autostart').listSync(), hasLength(1));
    });
  }, skip: Platform.isWindows);

  test('on Windows it goes on and off in the registry', () {
    WindowsAutostart autostart([String app = r'C:\a b\borrd.exe']) =>
        WindowsAutostart(app: app, name: 'borrd test');
    addTearDown(() => autostart().set(false));
    expect(autostart().isOn, isFalse);
    autostart().set(false);
    autostart().set(true);
    expect(autostart().isOn, isTrue);
    expect(autostart(r'C:\other\borrd.exe').isOn, isFalse);
    autostart().set(false);
    expect(autostart().isOn, isFalse);
  }, skip: !Platform.isWindows);
}
