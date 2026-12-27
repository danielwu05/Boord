import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/commit.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/store.dart';
import '../../shell/confirm.dart';
import '../../shell/registry.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'commit_changes.dart';
import 'diary_privacy.dart';
import 'field_text.dart';

/// Shows what [commit] changed, and offers to restore it.
Future<void> showCommit(BuildContext context, Commit commit) =>
    showBorrdDialog<void>(
      context,
      title: 'What changed',
      builder: (_) => _CommitView(commit),
    );

class _CommitView extends ConsumerStatefulWidget {
  const _CommitView(this.commit);

  final Commit commit;

  @override
  ConsumerState<_CommitView> createState() => _CommitViewState();
}

class _CommitViewState extends ConsumerState<_CommitView> {
  late Commit _commit;
  late List<RecordChange> _changes;

  /// How restoring went.
  String? _result;

  @override
  void initState() {
    super.initState();
    _open(widget.commit);
  }

  void _open(Commit commit) {
    _commit = commit;
    _changes = changesOf(ref.read(storeProvider), commit);
    _result = null;
  }

  Future<void> _restore(String when, String what) async {
    final agreed = await confirm(
      context,
      title: 'Restore this version?',
      text:
          'This puts $what back to how it was right after this change, on '
          '$when. borrd writes that as a new change at the top of the history. '
          'Nothing is erased, so you can come back to how it is now.',
      action: 'Restore',
    );
    if (!agreed || !mounted) return;
    final store = ref.read(storeProvider);
    final privacy = _privacy(store);
    // It may have been locked while the question was open.
    if (privacy.locked && privacy.touchesDiary(_commit)) return;
    String? newest() => store.history(limit: 1).firstOrNull?.id;
    final before = newest();
    String result;
    try {
      store.restoreWith(
        _commit.id,
        instead: privacy.asDiaryNotes({
          for (final op in _commit.ops) (op.type, op.id),
        }),
      );
      result = newest() == before
          ? 'Everything already is as it was then, so nothing had to change.'
          : 'Restored. It is now the newest change in the history.';
    } on StateError {
      result =
          'Some earlier changes are not on this device, so borrd cannot tell '
          'exactly how this looked back then. Nothing was changed, and '
          'everything you have now is safe.';
    } on Exception {
      result =
          'borrd could not write the change, perhaps because the device is '
          'full. Nothing was changed.';
    }
    setState(() => _result = result);
  }

  DiaryPrivacy _privacy(Store store) => DiaryPrivacy(
    store,
    locked: ref.read(privateHiddenProvider),
    texts: ref.read(settingsProvider).diaryPreviews,
  );

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeProvider);
    final settings = ref.watch(settingsProvider);
    final privacy = DiaryPrivacy(
      store,
      locked: ref.watch(privateHiddenProvider),
      texts: settings.diaryPreviews,
    );
    final words = FieldText(store, settings, {
      for (final page in ref.watch(pagesProvider)) page.id: page.title,
    });
    final mute = BorrdTheme.of(context).mute;
    final count = recordCount(_commit);
    final when = words.time(_commit.hlc.time);
    final deletion = _changes.every((c) => c.action == ChangeAction.deleted);
    final diary = privacy.touchesDiary(_commit);
    final single = count == 1 ? _changes.single : null;
    final previous = single?.previous;
    final note = body(context, size: 13.6, color: mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 2,
          children: [
            Text(
              privacy.title(_commit),
              style: body(context, weight: FontWeight.w700),
            ),
            Text(
              _commit.device == store.device
                  ? when
                  : '$when, on another device',
              style: note,
            ),
          ],
        ),
        for (final change in _changes)
          _RecordView(
            change,
            words: words,
            privacy: privacy,
            isDiary: privacy.isDiary(change.record.type, change.record.id),
            // With one record the button is below, beside the other one.
            onPrevious: count == 1 || change.previous == null
                ? null
                : () => setState(() => _open(change.previous!)),
          ),
        MoreLine(count - _changes.length),
        if (_result case final result?)
          Semantics(liveRegion: true, child: Text(result))
        else if (diary && privacy.locked)
          Text('Unlock the diary to see or restore this change.', style: note)
        else ...[
          if (deletion)
            Text(
              _changes.every((c) => c.previous == null)
                  ? 'What was here before is not on this device.'
                  : 'To bring something back, open the version before it was '
                        'deleted and restore that one.',
              style: note,
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (previous != null)
                Btn(
                  'Version before',
                  primary: deletion,
                  onPressed: () => setState(() => _open(previous)),
                ),
              if (!deletion)
                Btn(
                  'Restore this version',
                  primary: true,
                  onPressed: () => _restore(
                    when,
                    count == 1 ? 'this item' : 'these ${full(count)} items',
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _RecordView extends StatelessWidget {
  const _RecordView(
    this.change, {
    required this.words,
    required this.privacy,
    required this.isDiary,
    required this.onPrevious,
  });

  final RecordChange change;
  final FieldText words;
  final DiaryPrivacy privacy;
  final bool isDiary;

  /// Opens the version before this change.
  final VoidCallback? onPrevious;

  @override
  Widget build(BuildContext context) {
    final record = change.record;
    final mute = BorrdTheme.of(context).mute;
    final hidesText = isDiary && !privacy.showsTexts;
    final locked = isDiary && privacy.locked;
    // The name of an inbox item is its text.
    final title = locked || hidesText && record.type == InboxItem.typeName
        ? null
        : words.title(record.type, record.id, record.fields);
    final action = switch (change.action) {
      ChangeAction.added => 'added',
      ChangeAction.changed => 'changed',
      ChangeAction.deleted => 'deleted',
      ChangeAction.broughtBack => 'brought back',
    };
    return Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${typeName(record.type)} $action',
                style: body(context, size: 13.6, color: mute),
              ),
              if (title != null && title.isNotEmpty)
                Text(title, style: body(context, weight: FontWeight.w700)),
            ],
          ),
          if (!locked)
            for (final field in change.fields)
              if (_shows(field))
                _FieldView(
                  name: fieldName(field.field),
                  before: _before(field, hidesText),
                  after: _value(field, field.after, hidesText),
                ),
          if (hidesText &&
              !locked &&
              change.fields.any((f) => DiaryPrivacy.isText(f.field)))
            Text(
              'Diary text is hidden here. You can turn on diary text in '
              'previews in the settings.',
              style: body(context, size: 13.6, color: mute),
            ),
          if (!locked && onPrevious != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Btn('Version before', small: true, onPressed: onPrevious),
            ),
        ],
      ),
    );
  }

  /// An item that is new has no "before", and its empty fields say nothing.
  bool _shows(FieldChange field) =>
      change.action != ChangeAction.added ||
      words.value(change.record.type, field.field, field.after) != null;

  /// Null leaves "before" out.
  String? _before(FieldChange field, bool hidesText) {
    if (change.action == ChangeAction.added) return null;
    return switch (field.before) {
      KnownBefore(:final value) => _value(field, value, hidesText),
      UnknownBefore() => 'Not on this device',
    };
  }

  String _value(FieldChange field, Object? value, bool hidesText) {
    final text = words.value(change.record.type, field.field, value);
    if (text == null) return 'Nothing';
    return hidesText && DiaryPrivacy.isText(field.field) ? 'Hidden' : text;
  }
}

class _FieldView extends StatelessWidget {
  const _FieldView({
    required this.name,
    required this.before,
    required this.after,
  });

  final String name;
  final String? before;
  final String after;

  @override
  Widget build(BuildContext context) {
    final mute = BorrdTheme.of(context).mute;
    Widget value(String label, String text, {bool old = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: body(context, size: 12, color: mute)),
        Text(text, style: body(context, color: old ? mute : null)),
      ],
    );
    final before = this.before;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: before == null
          ? [value(name, after)]
          : [
              Text(name, style: body(context, size: 14.4)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(child: value('Before', before, old: true)),
                  Expanded(child: value('After', after)),
                ],
              ),
            ],
    );
  }
}
