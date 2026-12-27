import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../data/store.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'capture_parser.dart';
import 'confirm.dart';
import 'problem.dart';
import 'registry.dart';
import 'sort_dialog.dart';
import 'unsaved.dart';

/// The names of the kinds, in the order they are offered.
const captureKinds = [
  (CaptureKind.task, 'Task'),
  (CaptureKind.note, 'Note'),
  (CaptureKind.card, 'Flashcard'),
  (CaptureKind.event, 'Event'),
  (CaptureKind.diary, 'Diary'),
  (CaptureKind.session, 'Study session'),
];

String captureKindName(CaptureKind kind) =>
    captureKinds.firstWhere((option) => option.$1 == kind).$2;

const _examples = {
  CaptureKind.task: 'Finish problem set 4 by Friday',
  CaptureKind.note: 'Idea for the essay intro',
  CaptureKind.card: 'Front :: Back',
  CaptureKind.event: 'Group study tomorrow 15:00',
  CaptureKind.diary: 'Today I finally understood entropy',
  CaptureKind.session: 'Linear algebra 45 min',
};

/// Captured text that is not saved yet. It stays when quick capture is closed,
/// and on this device when borrd is.
typedef CaptureDraft = ({String text, CaptureKind kind});

final captureDraftProvider = NotifierProvider<CaptureDrafts, CaptureDraft>(
  CaptureDrafts.new,
);

class CaptureDrafts extends Notifier<CaptureDraft> {
  static const deviceKey = 'capture_draft';
  static const _keepAfter = Duration(milliseconds: 500);
  static const _empty = (text: '', kind: CaptureKind.task);

  late Store _store;
  Timer? _pause;

  /// What the device holds.
  String? _kept;

  /// Diary text that must not be shown now and is not in the inbox yet.
  String _withheld = '';

  @override
  CaptureDraft build() {
    _store = ref.watch(storeProvider);
    ref.listen(privateHiddenProvider, (_, hidden) {
      hidden ? putAway() : _bringBack();
    });
    final lifecycle = AppLifecycleListener(
      onInactive: _keep,
      onHide: _keep,
      onDetach: _keep,
    );
    ref.onDispose(
      ref.read(unsavedProvider).watch(() {
        final isKept = _keep();
        return !isKept && (_withheld + state.text).trim().isNotEmpty;
      }),
    );
    ref.onDispose(() {
      lifecycle.dispose();
      _pause?.cancel();
    });

    var draft = _readKept();
    if (ref.read(privateHiddenProvider) && _isDiary(draft)) {
      _withhold(draft.text);
      draft = _empty;
    }
    // Other providers cannot change while this one is being made.
    if (_withheld.isNotEmpty) scheduleMicrotask(_saveWithheld);
    return draft;
  }

  void write(String text) => _change((text: text, kind: state.kind));

  void choose(CaptureKind kind) => _change((text: state.text, kind: kind));

  void _change(CaptureDraft draft) {
    state = draft;
    _pause?.cancel();
    _pause = Timer(_keepAfter, _keep);
  }

  static bool _isDiary(CaptureDraft draft) =>
      draft.kind == CaptureKind.diary && draft.text.trim().isNotEmpty;

  /// A diary text must neither stay visible nor get lost while the diary is
  /// locked, so it moves to the inbox, which hides it. When that fails, it waits
  /// out of sight.
  void putAway() {
    if (!ref.mounted || !ref.read(privateHiddenProvider) || !_isDiary(state)) {
      return;
    }
    _withhold(state.text);
    state = (text: '', kind: state.kind);
    _saveWithheld();
  }

  void _withhold(String text) =>
      _withheld = _withheld.isEmpty ? text : '$_withheld\n\n$text';

  void _saveWithheld() {
    if (!ref.mounted || _withheld.isEmpty) return;
    try {
      _saveItem(_withheld, CaptureKind.diary);
      _withheld = '';
    } catch (_) {
      // It is tried again when the diary is locked or unlocked, and when borrd
      // starts.
    }
    _keep();
  }

  void _bringBack() {
    _saveWithheld();
    if (_withheld.isEmpty || state.text.trim().isNotEmpty) return;
    state = (text: _withheld, kind: CaptureKind.diary);
    _withheld = '';
    _keep();
  }

  CaptureDraft _readKept() {
    _withheld = '';
    _kept = _store.deviceValue(deviceKey);
    final Object? json;
    try {
      json = jsonDecode(_kept ?? '{}');
    } on FormatException {
      return _empty;
    }
    if (json is! Map<String, Object?>) return _empty;
    if (json['withheld'] case final String text) _withheld = text;
    final kind = CaptureKind.values.asNameMap()[json['kind']];
    return switch (json['text']) {
      final String text when kind != null => (text: text, kind: kind),
      _ => _empty,
    };
  }

  /// Whether the device has it now.
  bool _keep() {
    _pause?.cancel();
    final json = {
      if (state.text.trim().isNotEmpty) ...{
        'text': state.text,
        'kind': state.kind.name,
      },
      if (_withheld.isNotEmpty) 'withheld': _withheld,
    };
    final value = json.isEmpty ? null : jsonEncode(json);
    if (value == _kept) return true;
    try {
      _store.setDeviceValue(deviceKey, value);
      _kept = value;
      return true;
    } catch (_) {
      // The text is still on screen, and the next key tries again.
      return false;
    }
  }

  void _saveItem(String text, CaptureKind kind) => ref
      .read(inboxItemRepoProvider)
      .save(
        InboxItem(id: '', text: text.trim(), kind: kind),
        // Not the text itself, since the history may be open when the diary is
        // locked.
        message: 'Captured something in the inbox',
      );

  /// Puts the text in the inbox, exactly as it was typed, and clears it. It is
  /// kept when saving fails. Returns the kind it was saved as.
  CaptureKind save() {
    final guess = _guess(state, ref.read(clockProvider).now());
    final kind = CaptureKind.values.byName(guess.type.name);
    _saveItem(state.text, kind);
    state = (text: '', kind: state.kind);
    _keep();
    return kind;
  }
}

CaptureGuess _guess(CaptureDraft draft, DateTime now) => parseCapture(
  draft.text,
  chosen: CaptureType.values.byName(draft.kind.name),
  now: now,
);

/// The captured items that may be seen now, newest first.
final inboxProvider = Provider<List<InboxItem>>((ref) {
  final hidden = ref.watch(privateHiddenProvider);
  return List.unmodifiable([
    for (final item in ref.watch(inboxItemsProvider).reversed)
      if (!hidden || item.kind != CaptureKind.diary) item,
  ]);
});

/// Opens quick capture with the inbox below it.
Future<void> openQuickCapture(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Quick capture',
  builder: (_) => const _QuickCapture(),
);

class _QuickCapture extends ConsumerStatefulWidget {
  const _QuickCapture();

  @override
  ConsumerState<_QuickCapture> createState() => _QuickCaptureState();
}

class _QuickCaptureState extends ConsumerState<_QuickCapture> {
  late final _text = TextEditingController(
    text: ref.read(captureDraftProvider).text,
  );
  final _focus = FocusNode();
  late final CaptureDrafts _drafts;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _drafts = ref.read(captureDraftProvider.notifier);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    // Nothing may change while widgets are being removed.
    scheduleMicrotask(_drafts.putAway);
    super.dispose();
  }

  void _save() {
    _focus.requestFocus();
    if (_text.text.trim().isEmpty) return;
    String message;
    try {
      final kind = _drafts.save();
      message = 'Saved as ${captureKindName(kind).toLowerCase()}';
    } catch (e) {
      message = 'This could not be saved, so the text is still here. $e';
    }
    setState(() => _message = message);
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(captureDraftProvider);
    ref.listen(captureDraftProvider, (_, draft) {
      if (draft.text != _text.text) _text.text = draft.text;
    });
    final hint = _guess(draft, ref.watch(clockProvider).now()).hint;
    final small = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Seg(
          options: captureKinds,
          value: draft.kind,
          onChanged: (kind) {
            _drafts.choose(kind);
            setState(() => _message = '');
            _focus.requestFocus();
          },
        ),
        const SizedBox(height: 10),
        Semantics(
          label: 'What to capture',
          child: TextInput(
            controller: _text,
            focusNode: _focus,
            autofocus: true,
            hint: _examples[draft.kind],
            onChanged: (text) {
              _drafts.write(text);
              if (_message.isNotEmpty) setState(() => _message = '');
            },
            onSubmitted: (_) => _save(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Semantics(
            liveRegion: true,
            // Keeps its line when empty, so that nothing jumps while typing.
            child: Text(hint.isEmpty ? ' ' : hint, style: small),
          ),
        ),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Btn('Save to inbox', primary: true, onPressed: _save),
            if (_message.isNotEmpty)
              Semantics(liveRegion: true, child: Text(_message, style: small)),
          ],
        ),
        const SizedBox(height: 16),
        const InboxList(),
      ],
    );
  }
}

/// The inbox: what was captured and waits to be sorted.
class InboxList extends ConsumerStatefulWidget {
  const InboxList({super.key});

  @override
  ConsumerState<InboxList> createState() => _InboxListState();
}

class _InboxListState extends ConsumerState<InboxList> {
  static const _few = 6;
  bool _all = false;
  String? _problem;

  Future<void> _clear(List<InboxItem> items) async {
    final n = items.length;
    final sure = await confirm(
      context,
      title: 'Clear the inbox?',
      text: n == 1
          ? 'The item waiting here is deleted without being sorted.'
          : 'The ${full(n)} items waiting here are deleted without being '
                'sorted.',
      action: 'Clear',
    );
    if (!sure || !mounted) return;
    String? problem;
    try {
      ref.read(reposProvider).commit('Cleared the inbox', (batch) {
        items.forEach(batch.delete);
      });
    } catch (e) {
      problem =
          'The inbox could not be cleared, so everything is still here. $e';
    }
    setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(inboxProvider);
    final locked = ref.watch(inboxItemsProvider).length - items.length;
    final shown = _all ? items : items.sublist(0, min(items.length, _few));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Inbox',
                  style: display(context, weight: FontWeight.w700),
                ),
              ),
            ),
            Text(
              fmt(items.length),
              style: body(
                context,
                size: 13.6,
                color: BorrdTheme.of(context).mute,
              ),
            ),
            if (items.isNotEmpty)
              Btn('Clear', small: true, onPressed: () => _clear(items)),
          ],
        ),
        const SizedBox(height: 4),
        if (_problem case final problem?) Problem(problem),
        if (items.isEmpty)
          const Empty(
            'Nothing waiting. Captured items wait here until you sort them.',
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in shown)
                ListRow(
                  key: ValueKey(item.id),
                  leading: ChipLabel(captureKindName(item.kind)),
                  text: _short(item.text),
                  trailing: Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: BorrdTheme.of(context).mute,
                  ),
                  onTap: () => openSortDialog(context, item),
                ),
            ],
          ),
        if (shown.length < items.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Btn(
              'Show all ${full(items.length)}',
              small: true,
              onPressed: () => setState(() => _all = true),
            ),
          ),
        if (locked > 0)
          const Empty('Diary items show here once the diary is unlocked.'),
      ],
    );
  }
}

/// Rows wrap, so a whole pasted page would fill the list. Sorting shows it all.
String _short(String text) => text.characters.length <= 200
    ? text
    : '${text.characters.take(200).toString().trimRight()}…';
