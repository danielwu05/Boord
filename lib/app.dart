import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/providers.dart';
import 'shell/app_frame.dart';
import 'shell/app_message.dart';
import 'shell/lock.dart';
import 'shell/notices.dart';
import 'shell/registry.dart';
import 'shell/shell.dart';
import 'theme/styles.dart';

/// The app, once its store is open.
class BorrdApp extends ConsumerStatefulWidget {
  const BorrdApp({super.key});

  @override
  ConsumerState<BorrdApp> createState() => _BorrdAppState();
}

class _BorrdAppState extends ConsumerState<BorrdApp> {
  late final AppLifecycleListener _lifecycle;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    // Timers stand still while the device sleeps, so the day may have changed.
    // At startup the provider reads the clock by itself.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.read(todayProvider.notifier).recheck();
        _wake();
      },
      onHide: () {
        for (final module in ref.read(modulesProvider)) {
          module.leave(ref);
        }
        unawaited(ref.read(noticeSenderProvider).update());
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => _wake());
  }

  void _wake() {
    if (!mounted) return;
    for (final module in ref.read(modulesProvider)) {
      module.wake(ref);
    }
    unawaited(ref.read(noticeSenderProvider).update());
  }

  @override
  void dispose() {
    _timer.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LockBackButton(
    child: MaterialApp(
      title: 'borrd',
      debugShowCheckedModeBanner: false,
      builder: (context, child) => Consumer(
        // Above the Navigator, so that it covers dialogs too, and below the theme.
        child: AppMessageHost(child: LockGate(child: child!)),
        builder: (context, ref, child) {
          final (theme, style, accent, font, corners, textSize) = ref.watch(
            settingsProvider.select(
              (s) =>
                  (s.theme, s.style, s.accent, s.font, s.corners, s.textSize),
            ),
          );
          return AppFrame(
            tokens: resolveStyle(
              id: style,
              brightness: switch (theme) {
                ThemeMode.light => Brightness.light,
                ThemeMode.dark => Brightness.dark,
                ThemeMode.system => MediaQuery.platformBrightnessOf(context),
              },
              accent: accent,
              font: font,
              corners: corners,
            ),
            textSize: textSize / 100,
            child: child!,
          );
        },
      ),
      home: const Shell(),
    ),
  );
}
