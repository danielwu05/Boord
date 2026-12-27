import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../core/day.dart';
import '../../data/backup.dart';
import '../../data/markdown_export.dart';
import '../../data/providers.dart';
import '../../data/zip.dart';
import '../../platform/files.dart';
import '../../shell/app_message.dart';
import '../../shell/confirm.dart';
import '../../shell/lock_providers.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

class DataSection extends ConsumerStatefulWidget {
  const DataSection({super.key});

  @override
  ConsumerState<DataSection> createState() => _DataSectionState();
}

/// Whether one of the actions below is running. It goes on when the page is
/// left, and nothing else may start meanwhile.
final _workingProvider = NotifierProvider<_Working, bool>(_Working.new);

class _Working extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool working) => state = working;
}

class _DataSectionState extends ConsumerState<DataSection> {
  String _message = '';

  /// Runs one action at a time and says what it returns, or why it failed:
  /// here, or over the whole app when this page is gone. So an action gets all
  /// that it needs as an argument. [fallback] is for errors nobody expected.
  Future<void> _run(
    Future<String> Function(_App app) action,
    String fallback,
  ) async {
    final app = _App(
      Navigator.of(context, rootNavigator: true),
      ProviderScope.containerOf(context, listen: false),
    );
    final working = app.read(_workingProvider.notifier);
    if (app.read(_workingProvider)) return;
    working.set(true);
    app.read(appMessageProvider.notifier).clear(_workingProvider);
    setState(() => _message = '');
    String message;
    try {
      message = await action(app);
    } on FilesException catch (error) {
      message = error.message;
    } on BackupException catch (error) {
      message = error.message;
    } catch (_) {
      message = fallback;
    }
    if (!app.navigator.mounted) return; // borrd is closing.
    working.set(false);
    if (mounted) {
      setState(() => _message = message);
    } else if (message.isNotEmpty) {
      app.read(appMessageProvider.notifier).show(_workingProvider, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final working = ref.watch(_workingProvider);
    VoidCallback? unlessBusy(
      Future<String> Function(_App app) action, [
      String fallback = 'Something went wrong. No file was saved.',
    ]) => working ? null : () => _run(action, fallback);
    return Block(
      title: 'Data',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Text(
            'A backup holds all your data and its history. The app lock is not '
            'in it. Restoring one adds what is missing and deletes nothing.',
            style: note,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn('Back up everything', onPressed: unlessBusy(_backUp)),
              Btn(
                'Restore a backup',
                onPressed: unlessBusy(
                  _restore,
                  'Something went wrong while restoring. Nothing that was here '
                  'is lost. You can restore the same file again.',
                ),
              ),
            ],
          ),
          Text(
            'Markdown files can be read in other apps. They hold what you '
            'wrote, but not your settings, review grades or history, and borrd '
            'cannot restore them.',
            style: note,
          ),
          Btn(
            'Export everything as Markdown',
            onPressed: unlessBusy(_exportMarkdown),
          ),
          Text(
            'These files are not encrypted. Anyone who has one can read it all, '
            'your diary too, so keep them in a safe place.',
            style: note.copyWith(color: BorrdTheme.of(context).ink),
          ),
          if (_message.isNotEmpty)
            Semantics(container: true, liveRegion: true, child: Text(_message)),
          Btn(
            'History',
            small: true,
            onPressed: () => goTo(context, 'history'),
          ),
        ],
      ),
    );
  }
}

/// What the actions need. It outlives the page.
class _App {
  const _App(this.navigator, this._container);

  final NavigatorState navigator;
  final ProviderContainer _container;

  BuildContext get context => navigator.context;

  T read<T>(ProviderListenable<T> provider) => _container.read(provider);

  String get today => Day.of(read(clockProvider).now()).key;
}

Future<String> _backUp(_App app) async {
  if (!await askToUnlock(app.context) || !app.navigator.mounted) return '';
  final store = app.read(storeProvider);
  final bytes = await _showWork(
    app.navigator,
    'Making the backup',
    (report) => exportBackup(store, onProgress: report),
  );
  // It may have locked meanwhile, and whoever is here now gets the file.
  final context = app.context;
  if (!context.mounted || !await askToUnlock(context)) {
    return 'No backup was saved.';
  }
  final saved = await app
      .read(filesProvider)
      .save('borrd backup ${app.today}.$backupExtension', bytes);
  return saved
      ? 'Backup saved. Anyone who has the file can read it.'
      : 'No backup was saved.';
}

Future<String> _exportMarkdown(_App app) async {
  if (!await askToUnlock(app.context) || !app.navigator.mounted) return '';
  final store = app.read(storeProvider);
  final now = app.read(clockProvider).now();
  final bytes = await _showWork(app.navigator, 'Making the Markdown files', (
    report,
  ) async {
    final files = await exportMarkdown(
      store,
      onProgress: (done) => report(done * 0.9),
    );
    return files.isEmpty ? null : await compute(_zip, (files, now));
  });
  if (bytes == null) return 'There is nothing to export yet.';
  final context = app.context;
  if (!context.mounted || !await askToUnlock(context)) {
    return 'No export was saved.';
  }
  final saved = await app
      .read(filesProvider)
      .save('borrd Markdown ${app.today}.zip', bytes);
  return saved
      ? 'Export saved. Anyone who has the file can read it.'
      : 'No export was saved.';
}

Future<String> _restore(_App app) async {
  if (!await askToUnlock(app.context) || !app.navigator.mounted) return '';
  // Any file, because systems hide endings that they do not know. The content
  // is checked anyway.
  final file = await app.read(filesProvider).pick(const [], start: backupStart);
  final context = app.context;
  if (file == null || !context.mounted) return '';
  final sure = await confirm(
    context,
    title: 'Restore this backup?',
    text:
        'borrd adds what is in “${file.name}” to what is on this device. '
        'Nothing here is deleted, and newer changes are kept.',
    action: 'Restore',
  );
  if (!sure || !context.mounted) return '';
  // It may have locked while the file was being chosen.
  if (!await askToUnlock(context) || !app.navigator.mounted) return '';
  final result = await _showWork(
    app.navigator,
    'Restoring the backup',
    (report) => restoreInto(app._container, file.bytes, onProgress: report),
  );
  if (!result.ok) return result.message;
  if (result.added == 0) return 'Everything in this backup was already here.';
  return 'Backup restored: ${full(result.added)} '
      '${result.added == 1 ? 'change' : 'changes'} added.';
}

Uint8List _zip((Map<String, String>, DateTime) work) =>
    zipTexts(work.$1, work.$2);

/// Restores a backup into the app's store.
///
/// Every list would be read again after each step of it, which takes most of
/// the time with a long history. So the lists stop following the store
/// meanwhile, and everything is read once at the end.
Future<BackupResult> restoreInto(
  ProviderContainer container,
  Uint8List bytes, {
  BackupProgress? onProgress,
}) async {
  final store = container.read(storeProvider);
  container.read(reposProvider).dispose();
  try {
    return await restoreBackup(store, bytes, onProgress: onProgress);
  } finally {
    container.invalidate(reposProvider);
  }
}

/// Runs [work] below a window that shows how far it is and cannot be closed, so
/// that nobody edits what is changing.
Future<T> _showWork<T>(
  NavigatorState navigator,
  String title,
  Future<T> Function(BackupProgress report) work,
) async {
  final progress = ValueNotifier(0.0);
  final route = RawDialogRoute<void>(
    barrierDismissible: false,
    barrierColor: const Color(0x730b1f4b),
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => PopScope(
      canPop: false,
      child: _Work(title: title, progress: progress),
    ),
  );
  unawaited(navigator.push(route));
  try {
    return await work((done) => progress.value = done);
  } finally {
    // It may be gone already, when another page was opened by a shortcut.
    if (route.isActive) navigator.removeRoute(route);
  }
}

class _Work extends StatelessWidget {
  const _Work({required this.title, required this.progress});

  final String title;
  final ValueListenable<double> progress;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: DefaultTextStyle(
          style: body(context),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: title,
            child: Block(
              title: title,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  const Text('Keep borrd open until this is done.'),
                  ValueListenableBuilder(
                    valueListenable: progress,
                    builder: (context, done, _) =>
                        ProgressBar(done, accent: true, label: title),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
