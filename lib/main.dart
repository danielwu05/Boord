import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/clock.dart';
import 'data/providers.dart';
import 'data/store.dart';
import 'exit_binding.dart';
import 'shell/lock.dart';
import 'start_error.dart';

Future<void> main() async {
  BorrdBinding();
  await start();
}

/// Opens the database in the folder [support] gives and shows the app, or shows
/// why that failed.
Future<void> start({
  Future<Directory> Function() support = getApplicationSupportDirectory,
  Clock clock = const SystemClock(),
}) async => runApp(await openApp(support: support, clock: clock));

/// What [start] shows. Tests replace what comes from the system, such as the
/// keyring, with [overrides].
Future<Widget> openApp({
  required Future<Directory> Function() support,
  required Clock clock,
  List<Override> overrides = const [],
}) async {
  String? path;
  try {
    final folder = await support();
    path = '${folder.path}${Platform.pathSeparator}borrd.db';
    folder.createSync(recursive: true);
    final store = Store.open(path, clock: clock);
    if (WidgetsBinding.instance case final ExitBinding binding) {
      binding.onExit = store.close;
    }
    return ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
        lockedPages,
        ...overrides,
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
