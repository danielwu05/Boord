import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/day_input.dart';
import '../../shell/format.dart';
import '../../shell/tag_picker.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'event_draft.dart';
import 'event_editing.dart';

export 'event_editing.dart'
    show DateDeleted, EventChange, EventDeleted, EventSaved;

enum _Choice { save, discard }

enum _Dates { one, all }

/// A new event of an hour, by default from the next full hour.
CalEvent newEvent(DateTime now, {DateTime? start}) {
  final local = now.toLocal();
  final from =
      start ?? DateTime(local.year, local.month, local.day, local.hour + 1);
  return CalEvent(
    id: '',
    title: '',
    start: from.toUtc(),
    end: from.add(const Duration(hours: 1)).toUtc(),
  );
}

/// Lets the user edit [event], or add it when its id is empty, and stores the
/// result. For a repeating event, [event] is the date that was opened, and the
/// user says whether to change only that one. Closing the dialog with changes asks what to do with them. Null when
/// nothing was stored.
Future<EventChange?> editEvent(BuildContext context, CalEvent event) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final repos = container.read(reposProvider);
  // The page can be gone when a dialog closes. This lasts, so what was typed
  // can still be shown again.
  final above = Navigator.of(context, rootNavigator: true).context;

  EventEditing open(CalEvent event, {bool saved = false}) => EventEditing(
    repos,
    event.id.isEmpty
        ? event
        : repos.of(RecordTypes.calEvent).get(event.id) ?? event,
    wasSaved: saved,
    time24: container.read(settingsProvider).time24,
  );

  var editing = open(event);
  EventChange? stored;
  final done = watchUnsaved(context, () => editing.draft.isChanged);
  try {
    final series = event.id.isEmpty
        ? null
        : repos.of(RecordTypes.calEvent).get(event.id);
    if (series?.repeat != null && above.mounted) {
      switch (await _askWhichDates(above, series!, event)) {
        case null:
          return null;
        case _Dates.all:
          if (!above.mounted) return null;
        case _Dates.one:
          if (!above.mounted) return null;
          editing = EventEditing(
            repos,
            series.copyWith(
              start: event.start,
              end: event.end,
              repeat: null,
              skipped: const [],
            ),
            wasSaved: false,
            time24: container.read(settingsProvider).time24,
            onlyDay: Day.of(event.start),
          );
      }
    }
    while (true) {
      if (!above.mounted) return stored;
      final draft = editing.draft;
      var done = await showBorrdDialog<EventDone>(
        above,
        title: draft.isNew
            ? 'New event'
            : editing.onlyDay != null
            ? 'Edit this date'
            : 'Edit event',
        builder: (_) => _Editor(editing),
      );
      if (done == null) {
        if (!draft.isChanged) return stored;
        if (!above.mounted) return stored;
        switch (await _askAboutChanges(above, draft)) {
          case _Choice.discard:
            return stored;
          case _Choice.save:
            done = editing.save();
          case null:
        }
        // Back to the editor, which says what went wrong.
        if (done == null) continue;
      }
      switch (done.change) {
        case null:
          return stored;
        case EventDeleted() || DateDeleted():
          return done.change;
        case EventSaved(:final event):
          stored = done.change;
          // The notes may have been changed on another device meanwhile.
          editing = open(event, saved: true);
          if (editing.conflict == null) return stored;
      }
    }
  } finally {
    done();
  }
}

/// Null to leave the event as it is.
Future<_Dates?> _askWhichDates(
  BuildContext context,
  CalEvent series,
  CalEvent date,
) => showBorrdDialog<_Dates>(
  context,
  title: series.title.trim().isEmpty ? 'Untitled event' : series.title,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
      final day = formatLongDay(Day.of(date.start), order);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Text(
            'This event repeats ${series.repeat!.words}. What do you want '
            'to change or delete?',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn(
                'Only $day',
                primary: true,
                onPressed: () => Navigator.pop(context, _Dates.one),
              ),
              Btn(
                'All dates',
                onPressed: () => Navigator.pop(context, _Dates.all),
              ),
            ],
          ),
        ],
      );
    },
  ),
);

/// Null to go on editing.
Future<_Choice?> _askAboutChanges(BuildContext context, EventDraft draft) =>
    showBorrdDialog<_Choice>(
      context,
      title: 'Keep your changes?',
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Text(
            draft.isNew
                ? 'This event is not saved yet.'
                : 'Your changes to this event are not saved yet.',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (draft.problem == null)
                Btn(
                  'Save',
                  primary: true,
                  onPressed: () => Navigator.pop(context, _Choice.save),
                ),
              Btn('Keep editing', onPressed: () => Navigator.pop(context)),
              Btn(
                'Discard',
                onPressed: () => Navigator.pop(context, _Choice.discard),
              ),
            ],
          ),
        ],
      ),
    );

class _Editor extends StatefulWidget {
  const _Editor(this.editing);

  final EventEditing editing;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final draft = widget.editing.draft;
  late final _end = TextEditingController(text: draft.endTime);

  /// Problems are shown once the user tried to save.
  bool _tried = false;

  @override
  void dispose() {
    _end.dispose();
    super.dispose();
  }

  void _moveStart(VoidCallback change) => setState(() {
    change();
    draft.moveEnd();
    if (_end.text != draft.endTime) _end.text = draft.endTime;
  });

  void _save() {
    if (draft.problem == null) {
      _finish(widget.editing.save);
    } else {
      setState(() => _tried = true);
    }
  }

  /// Closes the dialog once [store] has worked.
  void _finish(EventDone? Function() store) {
    final done = store();
    if (done == null) return setState(() {});
    Navigator.pop(context, done);
  }

  List<Widget> _repeat() {
    final unit = draft.unit;
    return [
      Field(
        label: 'Repeats',
        child: SelectInput<RepeatUnit?>(
          options: const [
            (null, 'Does not repeat'),
            (RepeatUnit.day, 'Daily'),
            (RepeatUnit.week, 'Weekly'),
            (RepeatUnit.month, 'Monthly'),
            (RepeatUnit.year, 'Yearly'),
          ],
          value: unit,
          hint: 'Does not repeat',
          onChanged: (unit) => setState(() => draft.unit = unit),
        ),
      ),
      if (unit != null)
        _DayAndTime(
          day: Field(
            label: 'Last date',
            child: DayInput(
              value: draft.until,
              hint: 'No end',
              canClear: true,
              onChanged: (day) => setState(() => draft.until = day),
            ),
          ),
          time: Field(
            label: 'Every how many ${unit.name}s',
            child: TextInput(
              initialValue: draft.every,
              keyboardType: TextInputType.number,
              onChanged: (text) => setState(() => draft.every = text),
              onSubmitted: (_) => _save(),
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final problem = (_tried ? draft.problem : null) ?? editing.failure;
    final happened = editing.wasSaved
        ? 'Your changes are saved, but the notes were changed on another '
              'device meanwhile.'
        : 'The notes were changed on several devices.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: 'Title',
          child: TextInput(
            initialValue: draft.title,
            hint: 'What is it?',
            autofocus: draft.isNew,
            onChanged: (text) => setState(() => draft.title = text),
            onSubmitted: (_) => _save(),
          ),
        ),
        Field(
          label: 'Tags',
          child: TagPicker(
            selected: draft.tags,
            onChanged: (ids) => setState(() => draft.tags = ids),
            text: draft.newTag,
            color: draft.newTagColor,
            onTyped: (text) => setState(() => draft.newTag = text),
            onColor: (color) => draft.newTagColor = color,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: CheckRow(
            value: draft.allDay,
            text: 'All day',
            sub: 'For a day without a time, such as when a bill is due',
            onChanged: (on) => setState(() => draft.setAllDay(on)),
          ),
        ),
        _DayAndTime(
          day: Field(
            label: 'Starts',
            child: DayInput(
              value: draft.startDay,
              onChanged: (day) => _moveStart(() => draft.startDay = day!),
            ),
          ),
          time: draft.allDay
              ? null
              : Field(
                  label: 'Start time',
                  child: TextInput(
                    initialValue: draft.startTime,
                    keyboardType: TextInputType.datetime,
                    onChanged: (text) =>
                        _moveStart(() => draft.startTime = text),
                    onSubmitted: (_) => _save(),
                  ),
                ),
        ),
        _DayAndTime(
          day: Field(
            label: 'Ends',
            child: DayInput(
              value: draft.endDay,
              onChanged: (day) => setState(() => draft.endDay = day!),
            ),
          ),
          time: draft.allDay
              ? null
              : Field(
                  label: 'End time',
                  child: TextInput(
                    controller: _end,
                    keyboardType: TextInputType.datetime,
                    onChanged: (text) => setState(() => draft.endTime = text),
                    onSubmitted: (_) => _save(),
                  ),
                ),
        ),
        if (editing.onlyDay == null) ..._repeat(),
        if (editing.conflict != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                '$happened All versions are below: keep what you want and '
                'save.',
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          ),
        Field(
          label: 'Notes',
          child: TextInput(
            initialValue: draft.notes,
            maxLines: 3,
            onChanged: (text) => setState(() => draft.notes = text),
          ),
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                problem,
                style: body(
                  context,
                  size: 14.4,
                  color: BorrdTheme.of(context).accent,
                ),
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              draft.isNew ? 'Add event' : 'Save',
              primary: true,
              onPressed: _save,
            ),
            if (!draft.isNew)
              Btn(
                'Delete',
                icon: Icons.delete_outline,
                onPressed: () => _finish(widget.editing.delete),
              ),
          ],
        ),
      ],
    );
  }
}

/// Side by side, or below each other where that is too tight.
class _DayAndTime extends StatelessWidget {
  const _DayAndTime({required this.day, required this.time});

  final Widget day;
  final Widget? time;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final time = this.time;
      if (time == null) return day;
      final em = MediaQuery.textScalerOf(context).scale(16);
      if (box.maxWidth < em * 21) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [day, time],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 10,
        children: [
          Expanded(flex: 3, child: day),
          Expanded(flex: 2, child: time),
        ],
      );
    },
  );
}
