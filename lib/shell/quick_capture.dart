import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'capture_parser.dart';
import 'confirm.dart';
import 'registry.dart';
import 'sort_dialog.dart';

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

/// Captured text that is not saved yet. It stays when quick capture is closed.
typedef CaptureDraft = ({String text, CaptureKind kind});

final captureDraftProvider = NotifierProvider<CaptureDrafts, CaptureDraft>(
  CaptureDrafts.new,
);

class CaptureDrafts extends Notifier<CaptureDraft> {
  @override
  CaptureDraft build() {
    // A diary text must neither stay visible nor get lost when the diary is
    // locked, so it moves to the inbox, which hides it.
    ref.listen(privateHiddenProvider, (_, hidden) {
      if (hidden &&
          state.kind == CaptureKind.diary &&
          state.text.trim().isNotEmpty) {
        save();
      }
    });
    return (text: '', kind: CaptureKind.task);
  }

  void write(String text) => state = (text: text, kind: state.kind);

  void choose(CaptureKind kind) => state = (text: state.text, kind: kind);

  /// Puts the text in the inbox, exactly as it was typed, and clears it. It is
  /// kept when saving fails. Returns the kind it was saved as.
  CaptureKind save() {
    final guess = _guess(state, ref.read(clockProvider).now());
    final kind = CaptureKind.values.byName(guess.type.name);
    ref
        .read(inboxItemRepoProvider)
        .save(
          InboxItem(id: '', text: state.text.trim(), kind: kind),
          // Not the text itself, since the history may be open when the diary
          // is locked.
          message: 'Captured something in the inbox',
        );
    state = (text: '', kind: state.kind);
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
  String _message = '';

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    _focus.requestFocus();
    if (_text.text.trim().isEmpty) return;
    String message;
    try {
      final kind = ref.read(captureDraftProvider.notifier).save();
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
    final drafts = ref.read(captureDraftProvider.notifier);
    final hint = _guess(draft, ref.watch(clockProvider).now()).hint;
    final small = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Seg(
          options: captureKinds,
          value: draft.kind,
          onChanged: (kind) {
            drafts.choose(kind);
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
              drafts.write(text);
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
    ref.read(reposProvider).commit('Cleared the inbox', (batch) {
      items.forEach(batch.delete);
    });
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
