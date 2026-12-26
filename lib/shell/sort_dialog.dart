import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../data/repo.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'capture_parser.dart';
import 'confirm.dart';
import 'day_input.dart';
import 'format.dart';
import 'quick_capture.dart';
import 'registry.dart';

/// Lets the user turn an inbox item into what it is meant to be. The item
/// leaves the inbox in the same commit, and stays in it when they close this.
Future<void> openSortDialog(BuildContext context, InboxItem item) =>
    showBorrdDialog<void>(
      context,
      title: 'Sort this item',
      builder: (_) => _Sort(item: item),
    );

/// When [item] was captured, which its id begins with, or null for other ids.
/// Words such as "tomorrow" count from then.
DateTime? capturedAt(InboxItem item) {
  final id = item.id.replaceAll('-', '');
  if (id.length != 32 || id[12] != '7') return null;
  final ms = int.tryParse(id.substring(0, 12), radix: 16);
  return ms == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}

enum _Part { title, back, day, time, minutes }

class _Sort extends ConsumerStatefulWidget {
  const _Sort({required this.item});

  final InboxItem item;

  @override
  ConsumerState<_Sort> createState() => _SortState();
}

class _SortState extends ConsumerState<_Sort> {
  static const _newTopic = '';

  late final _captured =
      capturedAt(widget.item) ?? ref.read(clockProvider).now();
  late var _kind = widget.item.kind;

  // The title also holds a card's front, a note, a diary text and the notes of
  // a study session.
  final _title = TextEditingController();
  final _back = TextEditingController();
  final _time = TextEditingController();
  final _minutes = TextEditingController();
  final _topicName = TextEditingController();
  Day? _day;
  String? _topicId;

  /// What the user changed, which another kind does not overwrite.
  final _edited = <_Part>{};
  String? _problem;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  @override
  void dispose() {
    for (final c in [_title, _back, _time, _minutes, _topicName]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill() {
    final text = widget.item.text;
    final time24 = ref.read(settingsProvider).time24;
    final guess = parseCapture(
      text,
      chosen: CaptureType.values.byName(_kind.name),
      now: _captured,
    );
    // The parser always makes a card of `a :: b`, and an event or a session of
    // a note with a date. Here the user decides, so then all words are kept.
    final fits = guess.type.name == _kind.name;
    final start = fits ? guess.start : null;
    var title = fits ? guess.title : text;
    // A task has a day but no time, which must not vanish.
    if (_kind == CaptureKind.task && start != null) {
      title = '$title, ${formatTime(start, time24: time24)}';
    }

    void set(_Part part, TextEditingController controller, String value) {
      if (!_edited.contains(part)) controller.text = value;
    }

    set(_Part.title, _title, title);
    set(_Part.back, _back, (fits ? guess.back : null) ?? '');
    set(
      _Part.time,
      _time,
      start == null ? '' : formatTime(start, time24: time24),
    );
    final minutes =
        (fits ? guess.minutes : null) ??
        switch (_kind) {
          CaptureKind.task => 15,
          CaptureKind.event => 60,
          _ => null,
        };
    set(_Part.minutes, _minutes, minutes == null ? '' : '$minutes');
    if (!_edited.contains(_Part.day)) {
      _day =
          (fits ? guess.due : null) ??
          (_kind == CaptureKind.task ? null : Day.of(_captured));
    }
  }

  void _create() {
    if (_done) return;
    final problem = _check();
    if (problem != null) return setState(() => _problem = problem);
    try {
      ref.read(reposProvider).commit(
        'Sorted an inbox item as ${captureKindName(_kind).toLowerCase()}',
        (batch) {
          _write(batch);
          batch.delete(widget.item);
        },
      );
    } catch (e) {
      return setState(
        () => _problem =
            'This could not be saved, so the item is still in the '
            'inbox. $e',
      );
    }
    _done = true;
    Navigator.pop(context);
  }

  /// What is missing, or null.
  String? _check() {
    if (_title.text.trim().isEmpty) {
      return _kind == CaptureKind.card ? 'Write the front.' : 'Write a text.';
    }
    if (_kind == CaptureKind.card && _back.text.trim().isEmpty) {
      return 'Write the back.';
    }
    if (_kind == CaptureKind.event && readTime(_time.text) == null) {
      return 'Write a start time, such as '
          '${ref.read(settingsProvider).time24 ? '15:00' : '3:00 pm'}.';
    }
    if (_hasMinutes) {
      final minutes = int.tryParse(_minutes.text.trim());
      if (minutes == null || minutes < 1 || minutes > 24 * 60) {
        return 'Write the minutes, from 1 to 1440.';
      }
    }
    if (_hasTopic) {
      final topics = ref.read(topicsProvider);
      if (topics.byId(_topicId) == null && _topicName.text.trim().isEmpty) {
        return topics.isEmpty || _topicId == _newTopic
            ? 'Name the new topic.'
            : 'Choose a topic.';
      }
    }
    final (type, id) = switch (_kind) {
      CaptureKind.note => (Topic.typeName, _topicId),
      CaptureKind.diary => (DiaryEntry.typeName, DiaryEntry.idFor(_day!)),
      _ => ('', null),
    };
    final twoVersions = ref
        .read(conflictsProvider)
        .any((conflict) => conflict.type == type && conflict.id == id);
    return twoVersions
        ? 'That text has two versions. Open it and choose one first.'
        : null;
  }

  void _write(Batch batch) {
    final title = _title.text.trim();
    final day = _day;
    final minutes = int.tryParse(_minutes.text.trim()) ?? 0;
    switch (_kind) {
      case CaptureKind.task:
        batch.save(Task(id: '', title: title, due: day, minutes: minutes));
      case CaptureKind.event:
        final time = readTime(_time.text)!;
        final start = day!.at(time.hour, time.minute);
        batch.save(
          CalEvent(
            id: '',
            title: title,
            start: start,
            end: start.add(Duration(minutes: minutes)),
          ),
        );
      case CaptureKind.card:
        batch.save(
          Flashcard(
            id: '',
            topicId: _topic(batch).id,
            front: title,
            back: _back.text.trim(),
          ),
        );
      case CaptureKind.session:
        batch.save(
          StudySession(
            id: '',
            topicId: _topic(batch).id,
            minutes: minutes,
            notes: title,
            at: day == Day.of(_captured) ? _captured : day!.at(12),
          ),
        );
      case CaptureKind.note:
        final topic = _topic(batch);
        batch.save(
          topic.copyWith(notes: _append(topic.notes, title)),
          base: topic,
        );
      case CaptureKind.diary:
        final entry =
            ref.read(diaryEntryRepoProvider).get(DiaryEntry.idFor(day!)) ??
            DiaryEntry(day: day);
        batch.save(
          entry.copyWith(text: _append(entry.text, title)),
          base: entry,
        );
    }
  }

  Topic _topic(Batch batch) {
    final topics = ref.read(topicsProvider);
    final name = _topicName.text.trim();
    for (final topic in topics) {
      final same = topic.name.toLowerCase() == name.toLowerCase();
      if (_isNewTopic(topics) ? same : topic.id == _topicId) return topic;
    }
    return batch.save(Topic(id: '', name: name));
  }

  static String _append(String text, String more) =>
      text.trim().isEmpty ? more : '${text.trimRight()}\n\n$more';

  bool get _hasMinutes =>
      _kind == CaptureKind.task ||
      _kind == CaptureKind.event ||
      _kind == CaptureKind.session;

  bool get _hasTopic =>
      _kind == CaptureKind.card ||
      _kind == CaptureKind.session ||
      _kind == CaptureKind.note;

  bool _isNewTopic(List<Topic> topics) =>
      topics.isEmpty || _topicId == _newTopic;

  Future<void> _delete() async {
    final sure = await confirm(
      context,
      title: 'Delete this item?',
      text: 'It is deleted without being sorted.',
      action: 'Delete',
    );
    if (!sure || !mounted || _done) return;
    ref
        .read(inboxItemRepoProvider)
        .delete(widget.item.id, message: 'Deleted an inbox item');
    _done = true;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    final hidden = ref.watch(privateHiddenProvider);
    if (hidden && widget.item.kind == CaptureKind.diary) {
      return const Empty('Diary items show here once the diary is unlocked.');
    }

    Widget text(
      String label,
      _Part part,
      TextEditingController controller, {
      int lines = 1,
      String? hint,
      TextInputType? keyboard,
    }) => Field(
      label: label,
      child: TextInput(
        controller: controller,
        maxLines: lines,
        hint: hint,
        keyboardType: keyboard,
        onChanged: (_) {
          _edited.add(part);
          if (_problem != null) setState(() => _problem = null);
        },
      ),
    );

    Widget day({String label = 'Day', bool canClear = false}) => Field(
      label: label,
      child: DayInput(
        value: _day,
        canClear: canClear,
        onChanged: (day) => setState(() {
          _day = day;
          _edited.add(_Part.day);
        }),
      ),
    );

    final minutes = text(
      'Minutes',
      _Part.minutes,
      _minutes,
      keyboard: TextInputType.number,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Seg(
          options: [
            for (final option in captureKinds)
              if (!hidden || option.$1 != CaptureKind.diary) option,
          ],
          value: _kind,
          onChanged: (kind) => setState(() {
            _kind = kind;
            _problem = null;
            _fill();
          }),
        ),
        const SizedBox(height: 14),
        ...switch (_kind) {
          CaptureKind.task => [
            text('Task', _Part.title, _title),
            day(label: 'Due', canClear: true),
            minutes,
          ],
          CaptureKind.event => [
            text('Event', _Part.title, _title),
            day(),
            text('Start', _Part.time, _time, hint: '15:00'),
            minutes,
          ],
          CaptureKind.card => [
            text('Front', _Part.title, _title, lines: 2),
            text('Back', _Part.back, _back, lines: 2),
          ],
          CaptureKind.session => [
            minutes,
            day(),
            text('Notes', _Part.title, _title, lines: 2),
          ],
          CaptureKind.note => [text('Note', _Part.title, _title, lines: 3)],
          CaptureKind.diary => [
            text('Text', _Part.title, _title, lines: 3),
            day(),
          ],
        },
        if (_hasTopic) ...[
          if (topics.isNotEmpty)
            Field(
              label: 'Topic',
              child: SelectInput<String>(
                options: [
                  (_newTopic, 'New topic'),
                  for (final topic in topics) (topic.id, topic.name),
                ],
                value: _topicId,
                hint: 'Choose a topic',
                onChanged: (id) => setState(() {
                  _topicId = id;
                  _problem = null;
                }),
              ),
            ),
          if (_isNewTopic(topics))
            Field(
              label: 'New topic',
              child: TextInput(controller: _topicName, hint: 'Name'),
            ),
        ],
        if (_kind == CaptureKind.note || _kind == CaptureKind.diary)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _kind == CaptureKind.note
                  ? "It is added to the end of the topic's notes."
                  : "It is added to the end of that day's entry.",
              style: body(
                context,
                size: 13.6,
                color: BorrdTheme.of(context).mute,
              ),
            ),
          ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _problem!,
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              switch (_kind) {
                CaptureKind.task => 'Create task',
                CaptureKind.event => 'Create event',
                CaptureKind.card => 'Create flashcard',
                CaptureKind.session => 'Log study session',
                CaptureKind.note => 'Add to topic',
                CaptureKind.diary => 'Add to diary',
              },
              primary: true,
              onPressed: _create,
            ),
            Btn('Delete', onPressed: _delete),
          ],
        ),
      ],
    );
  }
}
