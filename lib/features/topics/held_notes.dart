import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/undo.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

/// Notes typed into a topic that was deleted on another device, with the topic
/// as the editor had it.
typedef Held = ({Topic base, String notes});

/// Kept by topic id while the app runs. When the app closes, the topics are
/// saved back, because the text would be lost otherwise.
final heldNotesProvider = NotifierProvider<HeldNotes, Map<String, Held>>(
  HeldNotes.new,
);

class HeldNotes extends Notifier<Map<String, Held>> {
  @override
  Map<String, Held> build() {
    final lifecycle = AppLifecycleListener(onDetach: saveBack);
    ref
      ..onDispose(lifecycle.dispose)
      ..onDispose(
        ref.read(unsavedProvider).watch(() {
          saveBack();
          return state.isNotEmpty;
        }),
      );
    // A topic that returns by itself takes its notes at once.
    ref.listen(topicsProvider, (_, topics) {
      if (state.keys.any((id) => topics.byId(id) != null)) {
        scheduleMicrotask(() {
          if (!ref.mounted) return;
          final back = ref.read(topicsProvider);
          _saveAll(state.keys.where((id) => back.byId(id) != null));
        });
      }
    });
    return const {};
  }

  void hold(Topic base, String notes) {
    if (!ref.mounted) return;
    state = {...state, base.id: (base: base, notes: notes)};
  }

  void discard(String id) => state = {...state}..remove(id);

  /// Saves the topic [id] with its held notes. Notes that were changed
  /// elsewhere too become a version to choose.
  void bringBack(String id) {
    final held = state[id];
    if (held == null) return;
    ref
        .read(topicRepoProvider)
        .save(
          held.base.copyWith(notes: held.notes),
          base: held.base,
          message: 'Brought back the topic "${held.base.name}" with its notes',
        );
    discard(id);
  }

  void saveBack() => _saveAll(state.keys);

  void _saveAll(Iterable<String> ids) {
    for (final id in ids.toList()) {
      try {
        bringBack(id);
      } catch (error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack, library: 'borrd'),
        );
      }
    }
  }
}

/// A row for each topic whose notes are held. It stays until the user decides.
class HeldTopics extends ConsumerStatefulWidget {
  const HeldTopics({super.key});

  @override
  ConsumerState<HeldTopics> createState() => _HeldTopicsState();
}

class _HeldTopicsState extends ConsumerState<HeldTopics> {
  String? _problem;

  void _bringBack(String id) {
    try {
      ref.read(heldNotesProvider.notifier).bringBack(id);
      setState(() => _problem = null);
    } catch (e) {
      setState(() => _problem = 'This could not be saved. $e');
    }
  }

  void _discard(Held held) {
    final notifier = ref.read(heldNotesProvider.notifier);
    showUndo(
      context,
      'Discarded the notes of "${held.base.name}"',
      () => notifier.hold(held.base, held.notes),
    );
    notifier.discard(held.base.id);
  }

  @override
  Widget build(BuildContext context) {
    final held = ref.watch(heldNotesProvider);
    if (held.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Block(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            for (final one in held.values)
              Column(
                key: ValueKey(one.base.id),
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '"${one.base.name}" was deleted on another device. '
                      'Your notes are kept.',
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Btn(
                        'Bring back the topic',
                        small: true,
                        onPressed: () => _bringBack(one.base.id),
                      ),
                      Btn(
                        'Discard',
                        small: true,
                        onPressed: () => _discard(one),
                      ),
                    ],
                  ),
                ],
              ),
            if (_problem != null)
              Text(_problem!, style: body(context, weight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
