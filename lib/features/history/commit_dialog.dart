import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/commit.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings.dart';
import '../../data/store.dart';
import '../../shell/confirm.dart';
import '../../shell/registry.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'commit_changes.dart';
import 'diary_privacy.dart';
import 'field_text.dart';
import 'missing_parents.dart';
import 'settings_restore.dart';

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

  late final StreamSubscription<void> _changesHeard;

  /// How restoring went.
  String? _result;

  @override
  void initState() {
    super.initState();
    _open(widget.commit);
    // What arrives can turn a note into a part of the diary.
    _changesHeard = ref.read(storeProvider).changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _changesHeard.cancel();
    super.dispose();
  }

  void _open(Commit commit) {
    _commit = commit;
    _changes = changesOf(ref.read(storeProvider), commit);
    _result = null;
  }

  Future<void> _restore(String when) async {
    final settings = settingsRestored(
      ref.read(storeProvider),
      _words(),
      _commit,
    );
    final records = recordsOf(_commit);
    final items = records.where((r) => r.$1 != Settings.typeName).toList();
    final onlySettings = items.isEmpty;
    final what = switch (items) {
      [(PageLayout.typeName, final id)] =>
        'the blocks of the page '
            '${_words().title(PageLayout.typeName, id, const {})}',
      [_] => 'this item',
      _ => 'these ${full(items.length)} items',
    };
    final agreed = await confirm(
      context,
      title: 'Restore this version?',
      text: [
        if (!onlySettings)
          'This puts $what back to how it was right after this change, on '
              '$when.',
        if (settings.isNotEmpty) ...[
          'These settings go back to how they were right after this change, '
              'on $when. Other settings stay as they are.',
          ...settings,
        ] else if (onlySettings)
          'The settings of this change already are as they were then, on '
              '$when.',
        'borrd writes that as a new change at the top of the history. '
            'Nothing is erased, so you can come back to how it is now.',
      ].join('\n\n'),
      action: 'Restore',
    );
    if (!agreed) return;
    _write((store, instead) {
      final mark = store.arrivals;
      store.restoreWith(_commit.id, instead: instead);
      return store.arrivals == mark
          ? 'Everything already is as it was then, so nothing had to change.'
          : missingParents(store, _words(), records) == null
          ? 'Restored. It is now the newest change in the history.'
          : 'This is back, but something it belongs to is not.';
    }, records);
  }

  Future<void> _bringBack(String when, int count) async {
    final agreed = await confirm(
      context,
      title: 'Bring these back?',
      text:
          'This brings back the ${full(count)} items that this change deleted, '
          'as they were just before it, on $when. Items that are here again or '
          'were changed since stay as they are.\n\n'
          'borrd writes that as a new change at the top of the history.',
      action: 'Bring them back',
    );
    if (!agreed) return;
    _write((store, instead) {
      final (:back, :left) = store.bringBack(_commit.id, instead: instead);
      final stay = left == 1
          ? '1 is here again or was changed since, so it stays as it is.'
          : '${full(left)} are here again or were changed since, so they stay '
                'as they are.';
      return [
        if (back == 0)
          'Nothing had to come back.'
        else
          'Brought back ${full(back)} ${back == 1 ? 'item' : 'items'}.',
        if (left > 0) stay,
      ].join(' ');
    }, deletedBy(_commit));
  }

  /// Runs [change] and shows what it says, and which of [records] still lack
  /// what they belong to.
  void _write(
    String Function(Store store, RestoredFields instead) change,
    Set<(String, String)> records,
  ) {
    if (!mounted) return;
    final store = ref.read(storeProvider);
    final privacy = _privacy(store);
    // It may have been locked while the question was open.
    if (privacy.locked && privacy.touchesDiary(_commit)) return;
    String result;
    try {
      result = [
        change(store, privacy.asDiaryNotes(records)),
        ?missingParents(store, _words(), records),
      ].join(' ');
    } on StateError {
      result =
          'Some earlier changes are not on this device, so borrd cannot tell '
          'exactly how this looked back then. Nothing was changed, and '
          'everything you have now is safe.';
    } catch (error) {
      result = 'borrd could not write the change. Nothing was changed. $error';
    }
    setState(() => _result = result);
  }

  /// All settings are one record, so the commit before may be about another
  /// setting, and restoring it would not take this change back.
  Commit? _previousOf(RecordChange change) =>
      change.record.type == Settings.typeName ? null : change.previous;

  FieldText _words() {
    final pages = ref.read(pagesProvider);
    return FieldText(
      ref.read(storeProvider),
      ref.read(settingsProvider),
      {for (final page in pages) page.id: page.title},
      {
        for (final page in pages)
          page.id: {
            for (final block in ref.read(blocksProvider(page.id)))
              block.key: block.title,
          },
      },
    );
  }

  DiaryPrivacy _privacy(Store store) => DiaryPrivacy(
    store,
    locked: ref.read(privateHiddenProvider),
    texts: ref.read(settingsProvider).diaryPreviews,
  );

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeProvider);
    ref
      ..watch(settingsProvider)
      ..watch(privateHiddenProvider)
      ..watch(pagesProvider);
    final privacy = _privacy(store);
    final words = _words();
    final mute = BorrdTheme.of(context).mute;
    final count = recordsOf(_commit).length;
    final deleted = deletedBy(_commit).length;
    final when = words.time(_commit.hlc.time);
    final deletion = deleted == count;
    final diary = privacy.touchesDiary(_commit);
    final single = count == 1 ? _changes.single : null;
    final previous = single == null ? null : _previousOf(single);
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
            onPrevious: count == 1 || _previousOf(change) == null
                ? null
                : () => setState(() => _open(_previousOf(change)!)),
          ),
        MoreLine(count - _changes.length),
        if (diary && privacy.locked)
          Text('Unlock the diary to see or restore this change.', style: note)
        else if (_result case final result?)
          Semantics(liveRegion: true, child: Text(result))
        else ...[
          if (deletion && count > 1)
            Text(
              'To bring back only one of them, open the version before it was '
              'deleted and restore that one.',
              style: note,
            )
          else if (deletion)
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
              if (deleted > 1)
                Btn(
                  'Bring these back',
                  primary: true,
                  onPressed: () => _bringBack(when, deleted),
                ),
              if (previous != null)
                Btn(
                  'Version before',
                  primary: deletion,
                  onPressed: () => setState(() => _open(previous)),
                ),
              if (!deletion)
                Btn(
                  'Restore this version',
                  primary: deleted < 2,
                  onPressed: () => _restore(when),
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
      ChangeAction.moved => 'moved',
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
      words.value(
            change.record.type,
            field.field,
            field.after,
            id: change.record.id,
          ) !=
          null;

  /// Null leaves "before" out.
  String? _before(FieldChange field, bool hidesText) {
    if (change.action == ChangeAction.added) return null;
    return switch (field.before) {
      KnownBefore(:final value) => _value(field, value, hidesText),
      UnknownBefore() => 'Not on this device',
    };
  }

  String _value(FieldChange field, Object? value, bool hidesText) {
    final text = words.value(
      change.record.type,
      field.field,
      value,
      id: change.record.id,
    );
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
