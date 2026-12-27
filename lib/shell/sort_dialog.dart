import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../data/repo.dart';
import '../data/settings.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'capture_parser.dart';
import 'confirm.dart';
import 'day_input.dart';
import 'format.dart';
import 'problem.dart';
import 'quick_capture.dart';
import 'registry.dart';
import 'unsaved.dart';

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

/// What an item can hold besides its title, in the order it is added to that.
enum _Part { back, day, time, minutes }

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
  late final _controllers = {
    _Part.back: _back,
    _Part.time: _time,
    _Part.minutes: _minutes,
  };
  Day? _day;
  String? _topicId;

  /// Whether the user corrected anything. From then on another kind starts from
  /// what the fields say, and before that from the captured text.
  bool _edited = false;

  /// The fields whose value was captured or typed, and is not just a default.
  final _known = <_Part>{};

  /// What the title ends with because the kind has no field for it.
  final _added = <({_Part part, Object value, String text})>[];
  String? _problem;
  bool _done = false;
  late final VoidCallback _unwatch;

  @override
  void initState() {
    super.initState();
    _choose(_kind);
    _unwatch = ref.read(unsavedProvider).watch(() => _edited && !_done);
  }

  @override
  void dispose() {
    _unwatch();
    for (final c in [_title, _back, _time, _minutes, _topicName]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The parts that have a field of their own. The title takes the others.
  static Set<_Part> _fieldsOf(CaptureKind kind) => switch (kind) {
    CaptureKind.task => const {_Part.day, _Part.minutes},
    CaptureKind.event => const {_Part.day, _Part.time, _Part.minutes},
    CaptureKind.card => const {_Part.back},
    CaptureKind.session => const {_Part.minutes, _Part.day},
    CaptureKind.note => const {},
    CaptureKind.diary => const {_Part.day},
  };

  /// What [text] says when it is captured as [kind].
  ({String title, Map<_Part, Object> parts}) _read(
    String text,
    CaptureKind kind,
  ) {
    final guess = parseCapture(
      text,
      chosen: CaptureType.values.byName(kind.name),
      now: _captured,
    );
    // The parser may prefer another kind, such as a card for `a :: b`. Here the
    // user decides, so then all words are kept.
    if (guess.type.name != kind.name) return (title: text, parts: {});
    return (
      title: guess.title,
      parts: {
        _Part.back: ?guess.back,
        _Part.day: ?guess.due,
        if (guess.start case final start?)
          _Part.time: formatTime(
            start,
            time24: ref.read(settingsProvider).time24,
          ),
        if (guess.minutes case final minutes?) _Part.minutes: '$minutes',
      },
    );
  }

  void _choose(CaptureKind kind) {
    if (!_edited) {
      final (:title, :parts) = _read(widget.item.text, kind);
      return _show(kind, title, parts);
    }

    var title = _title.text.trim();
    final fields = _fieldsOf(_kind);
    final parts = <_Part, Object>{
      for (final part in fields)
        if (_known.contains(part)) part: ?_valueOf(part),
    };
    // One that was changed inside the title is part of the title from now on.
    for (final added in _added.reversed) {
      final start = _placeOf(added, title);
      if (start == null) continue;
      title = title.replaceRange(start, start + added.text.length, '');
      parts[added.part] = added.value;
    }
    // The parser does not know dates, and would take today for a lone time.
    if (!parts.containsKey(_Part.day) &&
        !fields.contains(_Part.day) &&
        _fieldsOf(kind).contains(_Part.day)) {
      if (_dateIn(title) case final date?) {
        title = title.replaceRange(date.start, date.end, '');
        parts[_Part.day] = date.day;
      }
    }
    // The title may also hold parts that the last kind had no field for. They
    // stay there when that would leave two values for one part.
    if (!parts.containsKey(_Part.back)) {
      final read = _read(title, kind);
      final isNew = read.parts.keys.every(
        (part) => !parts.containsKey(part) && !fields.contains(part),
      );
      if (isNew) {
        title = read.title;
        parts.addAll(read.parts);
      }
    }
    _show(kind, title, parts);
  }

  /// Where the title still holds [added] as it was, or null.
  static int? _placeOf(
    ({_Part part, Object value, String text}) added,
    String title,
  ) {
    if (title.endsWith(added.text)) return title.length - added.text.length;
    // Everything after the mark is the back of a card.
    if (added.part == _Part.back) return null;
    final found = RegExp(
      // Not when it became a part of something longer, such as a range.
      '${RegExp.escape(added.text)}(?=[\\s,;)]|[.!?](?:\\s|\$))'
      '(?!\\s*[-–]|\\s+to\\s)',
    ).allMatches(title);
    return found.length == 1 ? found.single.start : null;
  }

  /// The only date in [title], written in the order that the user chose, with
  /// the space and comma before it.
  ({Day day, int start, int end})? _dateIn(String title) {
    final order = ref.read(settingsProvider).dateFormat;
    final found = RegExp(
      order == DateOrder.ymd
          ? r'(?:,? )?(?<!\d|[-/])(\d{4})-(\d{2})-(\d{2})(?!\d|[-/])'
          : r'(?:,? )?(?<!\d|[-/])(\d{1,2})/(\d{1,2})/(\d{4})(?!\d|[-/])',
    ).allMatches(title);
    if (found.length != 1) return null;
    final match = found.single;
    final [a, b, c] = [for (var i = 1; i < 4; i++) int.parse(match[i]!)];
    final (year, month, date) = switch (order) {
      DateOrder.dmy => (c, b, a),
      DateOrder.mdy => (c, a, b),
      DateOrder.ymd => (a, b, c),
    };
    final real = DateTime.utc(year, month, date);
    if (real.month != month || real.day != date) return null;
    return (day: Day(year, month, date), start: match.start, end: match.end);
  }

  Object? _valueOf(_Part part) {
    if (part == _Part.day) return _day;
    final text = _controllers[part]!.text.trim();
    return text.isEmpty ? null : text;
  }

  /// Fills in the fields of [kind]. Parts without a field go to the end of the
  /// title, so that nothing that was captured or typed vanishes.
  void _show(CaptureKind kind, String title, Map<_Part, Object> parts) {
    final fields = _fieldsOf(kind);
    _kind = kind;
    _known
      ..clear()
      ..addAll(fields.where(parts.containsKey));
    _added.clear();
    for (final part in _Part.values) {
      final value = parts[part];
      if (value == null || fields.contains(part)) continue;
      final words = switch (value) {
        final Day day => formatDate(day, ref.read(settingsProvider).dateFormat),
        _ when part == _Part.minutes => '$value min',
        _ => '$value',
      };
      final text = title.isEmpty
          ? words
          : '${part == _Part.back ? ' :: ' : ', '}$words';
      title += text;
      _added.add((part: part, value: value, text: text));
    }
    _title.text = title;
    for (final MapEntry(key: part, value: controller) in _controllers.entries) {
      controller.text = fields.contains(part) ? '${parts[part] ?? ''}' : '';
    }
    if (_minutes.text.isEmpty) {
      _minutes.text = switch (kind) {
        CaptureKind.task => '15',
        CaptureKind.event => '60',
        _ => '',
      };
    }
    _day =
        parts[_Part.day] as Day? ??
        (kind == CaptureKind.task ? null : Day.of(_captured));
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
    try {
      ref
          .read(inboxItemRepoProvider)
          .delete(widget.item.id, message: 'Deleted an inbox item');
    } catch (e) {
      return setState(
        () => _problem = 'This could not be deleted, so it is still here. $e',
      );
    }
    _done = true;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    final hidden = ref.watch(privateHiddenProvider);
    // Also what is only on its way there. The fields keep their text.
    if (hidden &&
        (widget.item.kind == CaptureKind.diary || _kind == CaptureKind.diary)) {
      return const Empty('Diary items show here once the diary is unlocked.');
    }

    Widget text(
      String label,
      TextEditingController controller, {
      _Part? part,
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
          _edited = true;
          if (part != null) _known.add(part);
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
          _edited = true;
          _known.add(_Part.day);
        }),
      ),
    );

    final minutes = text(
      'Minutes',
      _minutes,
      part: _Part.minutes,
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
            _problem = null;
            _choose(kind);
          }),
        ),
        const SizedBox(height: 14),
        ...switch (_kind) {
          CaptureKind.task => [
            text('Task', _title),
            day(label: 'Due', canClear: true),
            minutes,
          ],
          CaptureKind.event => [
            text('Event', _title),
            day(),
            text('Start', _time, part: _Part.time, hint: '15:00'),
            minutes,
          ],
          CaptureKind.card => [
            text('Front', _title, lines: 2),
            text('Back', _back, part: _Part.back, lines: 2),
          ],
          CaptureKind.session => [
            minutes,
            day(),
            text('Notes', _title, lines: 2),
          ],
          CaptureKind.note => [text('Note', _title, lines: 3)],
          CaptureKind.diary => [text('Text', _title, lines: 3), day()],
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
        if (_problem != null) Problem(_problem!),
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
