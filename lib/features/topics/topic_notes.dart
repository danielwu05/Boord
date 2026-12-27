import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../data/store.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'held_notes.dart';
import 'note_versions.dart';

/// The notes of a topic. They are saved shortly after the last key and every
/// few seconds while typing goes on, when the field loses focus, when the app
/// is left or closed, and when this goes away.
class TopicNotes extends ConsumerStatefulWidget {
  const TopicNotes({super.key, required this.topic});

  final Topic topic;

  @override
  ConsumerState<TopicNotes> createState() => TopicNotesState();
}

class TopicNotesState extends ConsumerState<TopicNotes> {
  late final Repo<Topic> _repo;
  late final HeldNotes _held;
  late final AppLifecycleListener _lifecycle;
  late final VoidCallback _unwatch;
  late final TextEditingController _text;
  final _focus = FocusNode();
  String? _problem;

  /// Runs out when nothing was typed for a moment.
  Timer? _pause;

  /// Runs out some time after the first key that is not saved.
  Timer? _limit;

  /// The topic as this editor last loaded or saved it. The store keeps texts
  /// that arrived since then, as a conflict.
  late Topic _base;

  bool get _isTyped => _text.text != _base.notes;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(topicRepoProvider);
    // Taken now for dispose, where `ref` cannot be used.
    _held = ref.read(heldNotesProvider.notifier);
    _base = widget.topic;
    _text = TextEditingController(text: _base.notes);
    _focus.addListener(() {
      if (!_focus.hasFocus) save();
    });
    _lifecycle = AppLifecycleListener(
      onInactive: save,
      onHide: save,
      onPause: save,
      onDetach: _close,
    );
    _unwatch = ref.read(unsavedProvider).watch(() {
      _close();
      // The notes of a deleted topic were saved back with it.
      return _isTyped && _repo.get(_base.id)?.notes != _text.text;
    });
  }

  @override
  void didUpdateWidget(TopicNotes oldWidget) {
    super.didUpdateWidget(oldWidget);
    // While something is typed the notes of the base stay, so that saving does
    // not replace a text the user has not seen. The rest is taken over.
    if (_isTyped) {
      _base = _base.copyWith(
        name: widget.topic.name,
        buildsOn: widget.topic.buildsOn,
      );
      return;
    }
    _base = widget.topic;
    if (_isTyped) _text.text = _base.notes;
  }

  @override
  void dispose() {
    _unwatch();
    _stopTimers();
    _lifecycle.dispose();
    try {
      if (_isTyped) {
        if (_repo.get(_base.id) != null) {
          _write();
        } else {
          // Providers cannot change while widgets are removed.
          final held = _held, base = _base, notes = _text.text;
          scheduleMicrotask(() => held.hold(base, notes));
        }
      }
    } catch (error, stack) {
      // Too late to show it, and throwing would leave the page half removed.
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'borrd'),
      );
    }
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _stopTimers() {
    _pause?.cancel();
    _limit?.cancel();
    _pause = _limit = null;
  }

  void _write() => _base = _repo.save(
    _base.copyWith(notes: _text.text),
    base: _base,
    message: 'Edited the notes of "${_base.name}"',
  );

  void _close() {
    save();
    _held.saveBack();
  }

  /// The notes that are not saved yet, or null. They count as saved from now,
  /// because the caller keeps them.
  String? takeTyped() {
    if (!_isTyped) return null;
    _stopTimers();
    _base = _base.copyWith(notes: _text.text);
    return _base.notes;
  }

  void _onTyped(String _) {
    if (!_isTyped) {
      // Nothing is typed any more, so a text that arrived meanwhile shows.
      _stopTimers();
      final newest = _repo.get(_base.id);
      if (newest != null && newest.notes != _base.notes) {
        _base = newest;
        _text.text = newest.notes;
      }
      return;
    }
    _pause?.cancel();
    _pause = Timer(const Duration(seconds: 1), save);
    _limit ??= Timer(const Duration(seconds: 10), save);
  }

  /// Saves what is typed now. For a deleted topic, which saving would bring
  /// back, it is held instead.
  void save() {
    _stopTimers();
    if (!mounted || !_isTyped) return;
    String? problem;
    try {
      if (_repo.get(_base.id) == null) return _held.hold(_base, _text.text);
      _write();
    } catch (e) {
      problem =
          'These notes are not saved yet. Keep this page open; borrd tries '
          'again when you type. $e';
    }
    if (problem != _problem) setState(() => _problem = problem);
  }

  void _settle(FieldConflict conflict, String text) {
    try {
      ref
          .read(reposProvider)
          .commit(
            'Chose the notes of "${widget.topic.name}"',
            (batch) => batch.settle(conflict, text),
          );
    } catch (e) {
      return setState(() => _problem = 'This could not be saved. $e');
    }
    setState(() {
      _problem = null;
      // The editor goes on from the chosen text, or its next save would
      // conflict with it.
      _base = _repo.get(_base.id) ?? _base.copyWith(notes: text);
      _text.text = _base.notes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final conflict = ref
        .watch(conflictsProvider)
        .where((one) => one.type == Topic.typeName && one.id == _base.id)
        .firstOrNull;
    if (conflict != null && _isTyped) {
      // What is typed becomes one of the versions to choose from.
      WidgetsBinding.instance.addPostFrameCallback((_) => save());
    }
    return Block(
      title: 'Notes',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (conflict != null)
            NoteVersions(conflict, onChosen: (text) => _settle(conflict, text))
          else
            TextInput(
              controller: _text,
              focusNode: _focus,
              maxLines: 8,
              hint: 'What matters about this topic? Saved as you type.',
              onChanged: _onTyped,
            ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _problem!,
                  style: body(context, weight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
