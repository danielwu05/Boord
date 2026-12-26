import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/clock.dart';
import 'data/providers.dart';
import 'data/store.dart';
import 'start_error.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await start();
}

/// Opens the database in the folder [support] gives and shows the app, or shows
/// why that failed.
Future<void> start({
  Future<Directory> Function() support = getApplicationSupportDirectory,
  Clock clock = const SystemClock(),
}) async => runApp(await openApp(support: support, clock: clock));

/// What [start] shows.
Future<Widget> openApp({
  required Future<Directory> Function() support,
  required Clock clock,
}) async {
  String? path;
  try {
    final folder = await support();
    path = '${folder.path}${Platform.pathSeparator}borrd.db';
    folder.createSync(recursive: true);
    final file = File(path);
    if (file.existsSync() && file.lengthSync() == 0) {
      // Opening it would quietly start a new database in its place.
      throw const FormatException(
        'The file is empty. If it had data in it, restore a copy of it. If '
        'you never used borrd on this device, delete the file.',
      );
    }
    final store = Store.open(path, clock: clock);
    return ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
      ],
      child: const BorrdApp(),
    );
  } catch (error) {
    return StartError(
      path: path,
      error: error,
      onRetry: () => start(support: support, clock: clock),
    );
  }
}
