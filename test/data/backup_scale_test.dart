import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/backup.dart';
import 'package:borrd/data/markdown_export.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/data/zip.dart';
import 'package:borrd/features/settings/data_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Measures 50,000 commits: `SCALE=1 flutter test <this file>`.
void main() {
  test(
    'time and longest pause with 50,000 commits',
    skip: !Platform.environment.containsKey('SCALE'),
    timeout: const Timeout(Duration(minutes: 9)),
    () async {
      final folder = Directory.systemTemp.createTempSync('borrd');
      addTearDown(() => folder.deleteSync(recursive: true));
      final clock = FakeClock(DateTime.utc(2025));
      final from = Store.memory(clock: clock);
      addTearDown(from.close);
      final random = Random(1);
      for (var i = 0; i < 50000; i++) {
        clock.advance(const Duration(minutes: 10));
        from.commit('Reviewed a card', [
          switch (i % 10) {
            < 6 => Change.set(
              'review',
              'r$i',
              Review(
                id: 'r$i',
                itemId: 'c${random.nextInt(5000)}',
                kind: ItemKind.card,
                grade: 1 + random.nextInt(4),
                at: clock.now(),
                method: ReviewMethod.card,
              ).toFields(),
            ),
            6 => Change.set('card', 'c${i ~/ 10}', {
              'topicId': 't1',
              'front': 'Front $i',
              'back': 'Back $i',
              'tags': <String>[],
            }),
            7 => Change.set('task', 't${random.nextInt(3000)}', {
              'title': 'Task $i',
            }),
            _ => Change.set('diary', 'd${i ~/ 50}', {
              'text': 'What happened today. ' * (1 + random.nextInt(40)),
            }),
          },
        ]);
      }

      Future<T> timed<T>(String name, Future<T> Function() job) async {
        final watch = Stopwatch()..start();
        var last = Duration.zero, longest = Duration.zero;
        final ticker = Timer.periodic(const Duration(milliseconds: 1), (_) {
          final gap = watch.elapsed - last;
          if (gap > longest) longest = gap;
          last = watch.elapsed;
        });
        final result = await job();
        ticker.cancel();
        // ignore: avoid_print
        print(
          '$name: ${watch.elapsedMilliseconds} ms, longest pause '
          '${longest.inMilliseconds} ms',
        );
        return result;
      }

      final bytes = await timed('backup', () => exportBackup(from));
      // ignore: avoid_print
      print('${bytes.length ~/ 1000} kB');

      await timed('Markdown', () async {
        final files = exportMarkdown(from);
        await Future<void>.delayed(Duration.zero);
        final zip = zipTexts(files, clock.now());
        // ignore: avoid_print
        print('${files.length} files, ${zip.length ~/ 1000} kB');
      });

      final plain = Store.open('${folder.path}/plain.db', clock: clock);
      addTearDown(plain.close);
      final result = await timed('restore', () => restoreBackup(plain, bytes));
      // Writing the same text again makes no commit.
      expect(result.added, inInclusiveRange(49000, 50000));
      await timed('restore again', () => restoreBackup(plain, bytes));

      // The same with the lists and the review queue on screen.
      final shown = Store.open('${folder.path}/shown.db', clock: clock);
      final container = ProviderContainer(
        overrides: [
          storeProvider.overrideWithValue(shown),
          clockProvider.overrideWithValue(clock),
        ],
      );
      container.listen(reviewQueueProvider, (_, _) {});
      container.listen(diaryEntriesProvider, (_, _) {});
      container.listen(tasksProvider, (_, _) {});
      await timed('restore on screen', () => restoreInto(container, bytes));
      await timed('reading it all again', () async {
        container.read(reviewQueueProvider);
      });
      container.dispose();
      shown.close();
    },
  );
}
