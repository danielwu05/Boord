import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/day_input.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'event_draft.dart';

/// What became of an event in the editor.
sealed class EventChange {
  const EventChange(this.event);

  final CalEvent event;
}

class EventSaved extends EventChange {
  const EventSaved(super.event);
}

/// Saving [event] again brings it back.
class EventDeleted extends EventChange {
  const EventDeleted(super.event);
}

enum _Choice { save, delete, discard }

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
/// result. Closing the dialog with changes asks what to do with them. Null when
/// nothing was stored.
Future<EventChange?> editEvent(BuildContext context, CalEvent event) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final repo = container.read(calEventRepoProvider);
  final base = event.id.isEmpty ? event : repo.get(event.id) ?? event;
  final draft = EventDraft(
    base,
    time24: container.read(settingsProvider).time24,
  );

  EventChange? save() {
    final result = draft.result;
    if (draft.isNew) {
      return EventSaved(
        repo.save(result, message: 'Added the event "${result.title}"'),
      );
    }
    if (result == base) return null;
    return EventSaved(
      repo.save(
        result,
        base: base,
        message: 'Changed the event "${result.title}"',
      ),
    );
  }

  while (true) {
    var choice = await showBorrdDialog<_Choice>(
      context,
      title: draft.isNew ? 'New event' : 'Edit event',
      builder: (_) => _Editor(draft),
    );
    if (choice == null) {
      if (!draft.isChanged) return null;
      if (!context.mounted) return draft.problem == null ? save() : null;
      choice = await _askAboutChanges(context, draft);
    }
    switch (choice) {
      case _Choice.save:
        return save();
      case _Choice.discard:
        return null;
      case _Choice.delete:
        final last = repo.get(base.id);
        if (last == null) return null;
        repo.delete(last.id, message: 'Deleted the event "${last.title}"');
        return EventDeleted(last);
      case null:
        break;
    }
    if (!context.mounted) return null;
  }
}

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
  const _Editor(this.draft);

  final EventDraft draft;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final draft = widget.draft;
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
      Navigator.pop(context, _Choice.save);
    } else {
      setState(() => _tried = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _tried ? draft.problem : null;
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
          label: 'Category',
          child: Seg<Category>(
            options: [
              (Category.classes, 'Class'),
              (Category.study, 'Study'),
              (Category.personal, 'Personal'),
              if (draft.event.category == Category.review)
                (Category.review, 'Review'),
            ],
            value: draft.category,
            onChanged: (c) => setState(() => draft.category = c),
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
          time: Field(
            label: 'Start time',
            child: TextInput(
              initialValue: draft.startTime,
              keyboardType: TextInputType.datetime,
              onChanged: (text) => _moveStart(() => draft.startTime = text),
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
          time: Field(
            label: 'End time',
            child: TextInput(
              controller: _end,
              keyboardType: TextInputType.datetime,
              onChanged: (text) => setState(() => draft.endTime = text),
              onSubmitted: (_) => _save(),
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
                onPressed: () => Navigator.pop(context, _Choice.delete),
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

  final Widget day, time;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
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
