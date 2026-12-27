import 'package:flutter/material.dart';
import 'package:sqlite3/common.dart' show SqliteException;

import 'shell/app_frame.dart';
import 'theme/borrd_theme.dart';
import 'theme/styles.dart';
import 'ui/ui.dart';

/// Shown instead of the app when the user's data cannot be opened. There are no
/// settings to follow then, so it has the default style.
class StartError extends StatelessWidget {
  const StartError({
    super.key,
    required this.path,
    required this.error,
    required this.onRetry,
  });

  /// Null when not even the folder is known.
  final String? path;
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'borrd',
    debugShowCheckedModeBanner: false,
    builder: (context, child) => AppFrame(
      tokens: resolveStyle(
        id: StyleId.classic,
        brightness: MediaQuery.platformBrightnessOf(context),
      ),
      child: child!,
    ),
    home: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final reason = switch (error) {
      FormatException(:final message) => message,
      SqliteException(resultCode: 13) =>
        'The device has no free space left. Free some and try again.',
      SqliteException(:final message) => message,
      _ => '$error',
    };
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SelectionArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  const Wordmark(size: 29.6),
                  Text(
                    'Your data could not be opened',
                    style: display(context, size: 24, weight: FontWeight.w700),
                  ),
                  const Text('borrd did not change or replace anything.'),
                  Text('Reason: $reason'),
                  if (path != null) Text('File: $path'),
                  Btn('Try again', primary: true, onPressed: onRetry),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
