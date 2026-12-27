import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// Opens the app by itself when the user logs in to this computer. This is
/// about the device, so the operating system keeps it and it never syncs.
abstract class Autostart {
  /// Whether this device can do it at all. Phones do not let apps open
  /// themselves.
  bool get isSupported;

  /// Whether this very app is set to open. Throws when that cannot be read.
  bool get isOn;

  /// Throws when the system refuses the change.
  void set(bool on);
}

/// The one for the system this runs on.
Autostart systemAutostart() => switch (defaultTargetPlatform) {
  TargetPlatform.linux when Platform.isLinux => LinuxAutostart(),
  TargetPlatform.windows when Platform.isWindows => WindowsAutostart(),
  // macOS needs native code of its own, which comes with its release.
  _ => const NoAutostart(),
};

class NoAutostart implements Autostart {
  const NoAutostart();

  @override
  bool get isSupported => false;

  @override
  bool get isOn => false;

  @override
  void set(bool on) => throw UnsupportedError('No autostart here');
}

/// A desktop entry in the autostart folder, as freedesktop.org describes it.
class LinuxAutostart implements Autostart {
  LinuxAutostart({String? app, Map<String, String>? environment})
    : _app = app ?? Platform.resolvedExecutable,
      _environment = environment ?? Platform.environment;

  static const _id = 'io.github.danielwu05.borrd';

  final String _app;
  final Map<String, String> _environment;

  File get _file {
    final config = _environment['XDG_CONFIG_HOME'] ?? '';
    // The standard says to ignore a relative path.
    final folder = config.startsWith('/')
        ? config
        : '${_environment['HOME']}/.config';
    return File('$folder/autostart/$_id.desktop');
  }

  /// The path in quotes, escaped first for the command and then for the file.
  String get _exec {
    final quoted = _app
        .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
        .replaceAll('%', '%%')
        .replaceAll(r'\', r'\\');
    return 'Exec="$quoted"';
  }

  @override
  bool get isSupported => true;

  @override
  bool get isOn {
    if (!_file.existsSync()) return false;
    final lines = _file.readAsLinesSync().map((line) => line.trim()).toList();
    // Desktops turn an entry off with one of the last two.
    return lines.contains(_exec) &&
        !lines.contains('Hidden=true') &&
        !lines.contains('X-GNOME-Autostart-enabled=false');
  }

  @override
  void set(bool on) {
    if (!on) {
      if (_file.existsSync()) _file.deleteSync();
      return;
    }
    _file.parent.createSync(recursive: true);
    _file.writeAsStringSync('''
[Desktop Entry]
Type=Application
Name=borrd
Comment=Planner and study app
$_exec
Icon=$_id
Terminal=false
''', flush: true);
  }
}

/// A value under the `Run` key of the user's registry.
class WindowsAutostart implements Autostart {
  WindowsAutostart({String? app, this._name = 'borrd'})
    : _app = app ?? Platform.resolvedExecutable;

  static const _key = r'Software\Microsoft\Windows\CurrentVersion\Run';
  static const _currentUser = -0x7fffffff; // HKEY_CURRENT_USER
  static const _text = 1; // REG_SZ
  static const _onlyText = 2; // RRF_RT_REG_SZ
  static const _notFound = 2; // ERROR_FILE_NOT_FOUND
  static const _moreData = 234; // ERROR_MORE_DATA

  static final _registry = DynamicLibrary.open('advapi32.dll');
  static final _get = _registry
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Pointer<Uint32>,
          Pointer<Void>,
          Pointer<Uint32>,
        ),
        int Function(
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Uint32>,
          Pointer<Void>,
          Pointer<Uint32>,
        )
      >('RegGetValueW');
  static final _set = _registry
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Pointer<Void>,
          Uint32,
        ),
        int Function(
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Void>,
          int,
        )
      >('RegSetKeyValueW');
  static final _delete = _registry
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>),
        int Function(int, Pointer<Utf16>, Pointer<Utf16>)
      >('RegDeleteKeyValueW');

  final String _app, _name;

  String get _command => '"$_app"';

  @override
  bool get isSupported => true;

  @override
  bool get isOn => using((arena) {
    const bytes = 65536;
    final value = arena<Uint8>(bytes);
    final size = arena<Uint32>()..value = bytes;
    final result = _get(
      _currentUser,
      _key.toNativeUtf16(allocator: arena),
      _name.toNativeUtf16(allocator: arena),
      _onlyText,
      nullptr,
      value.cast(),
      size,
    );
    if (result == _notFound || result == _moreData) return false;
    _check(result);
    return value.cast<Utf16>().toDartString().toLowerCase() ==
        _command.toLowerCase();
  });

  @override
  void set(bool on) => using((arena) {
    final key = _key.toNativeUtf16(allocator: arena);
    final name = _name.toNativeUtf16(allocator: arena);
    if (on) {
      _check(
        _set(
          _currentUser,
          key,
          name,
          _text,
          _command.toNativeUtf16(allocator: arena).cast(),
          // Two bytes each, with the zero at the end.
          (_command.length + 1) * 2,
        ),
      );
    } else {
      final result = _delete(_currentUser, key, name);
      if (result != _notFound) _check(result);
    }
  });

  static void _check(int result) {
    if (result != 0) throw WindowsException(result);
  }
}

/// An error code of Windows.
class WindowsException implements Exception {
  const WindowsException(this.code);

  final int code;

  @override
  String toString() => 'Windows error $code';
}

/// Keeps the choice in memory, for tests.
class FakeAutostart implements Autostart {
  FakeAutostart({this.fails = false});

  bool fails;

  @override
  bool isOn = false;

  @override
  bool get isSupported => true;

  @override
  void set(bool on) {
    if (fails) throw const FileSystemException('Read-only');
    isOn = on;
  }
}
