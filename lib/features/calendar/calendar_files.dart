import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/calendar_files/ics.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repeats.dart';
import '../../data/repo.dart';
import '../../platform/files.dart';
import '../../shell/format.dart';
import '../../shell/lock_providers.dart';
import '../../shell/new_tag.dart';
import '../../shell/problem.dart';
import '../../shell/tag_picker.dart';
import '../../shell/tags.dart';
import '../../shell/undo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../review/when.dart' show count;
import 'calendar_import.dart';
import 'calendar_text.dart' show reviews;
import 'day_plan.dart';
import 'feeds.dart';

enum _Tab { import, subscribe, export }

/// Import, subscriptions and export. [off] has the tags that the calendar
/// filters out.
Future<void> showCalendarFiles(BuildContext context, Set<String> off) =>
    showBorrdDialog<void>(
      context,
      title: 'Calendar files',
      builder: (_) => _Files(off),
    );

class _Files extends StatefulWidget {
  const _Files(this.off);

  final Set<String> off;

  @override
  State<_Files> createState() => _FilesState();
}

class _FilesState extends State<_Files> {
  _Tab _tab = _Tab.import;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      Seg<_Tab>(
        options: const [
          (_Tab.import, 'Import'),
          (_Tab.subscribe, 'Subscribe'),
          (_Tab.export, 'Export'),
        ],
        value: _tab,
        onChanged: (tab) => setState(() => _tab = tab),
      ),
      switch (_tab) {
        _Tab.import => const _Import(),
        _Tab.subscribe => const _Subscribe(),
        _Tab.export => _Export(widget.off),
      },
    ],
  );
}

TextStyle _quiet(BuildContext context) =>
    body(context, size: 13.6, color: BorrdTheme.of(context).mute);

/// The tags that a dialog gives to events, with one that is being typed.
class _Tags {
  List<String> ids = const [];
  String typed = '';
  int? color;

  bool get fits => typed.trim().length <= longestTag;

  /// With the typed tag, which is made when it is new.
  List<String> save(WidgetRef ref) {
    final name = typed.trim();
    if (name.isEmpty) return ids;
    final tag = ref
        .read(reposProvider)
        .commit(
          'Added the tag "$name"',
          (batch) => typedTag(batch, ref.read(tagsProvider), name, color),
        );
    typed = '';
    return ids = {...ids, tag.id}.toList();
  }

  Widget picker(void Function(VoidCallback) setState) => TagPicker(
    selected: ids,
    onChanged: (picked) => setState(() => ids = picked),
    text: typed,
    color: color,
    onTyped: (text) => setState(() => typed = text),
    onColor: (picked) => setState(() => color = picked),
  );
}

// Import.

class _Import extends ConsumerStatefulWidget {
  const _Import();

  @override
  ConsumerState<_Import> createState() => _ImportState();
}

class _ImportState extends ConsumerState<_Import> {
  List<IcsEvent>? _events;
  String _name = '';
  String? _problem, _done;
  bool _busy = false, _ownTags = true;
  final _tags = _Tags();

  Future<void> _choose() async {
    setState(() {
      _busy = true;
      _problem = _done = null;
    });
    try {
      // Android hides endings it does not know.
      final file = await ref.read(filesProvider).pick(const []);
      if (file != null) {
        final now = ref.read(clockProvider).now();
        final events = file.bytes.length < 200000
            ? _read((file.bytes, now))
            : await compute(_read, (file.bytes, now));
        if (!mounted) return;
        if (events == null) {
          _problem = 'This is not a calendar file.';
        } else if (events.isEmpty) {
          _problem = 'There are no events in this file.';
        } else {
          _events = events;
          _name = file.name;
        }
      }
    } on FilesException catch (error) {
      _problem = error.message;
    } catch (_) {
      _problem = 'This file could not be read.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _import() {
    final repos = ref.read(reposProvider);
    final EventImport done;
    try {
      done = importEvents(
        repos,
        _events!,
        tags: _tags.save(ref),
        ownTags: _ownTags,
        message: 'Imported events from "$_name"',
      );
    } catch (error) {
      setState(() => _problem = 'Nothing was imported. $error');
      return;
    }
    if (done.added.isEmpty) {
      return setState(() {
        _events = null;
        _done = 'All of these events were in your calendar already.';
      });
    }
    final root = Navigator.of(context, rootNavigator: true);
    root.pop();
    showUndo(
      root.context,
      '${count(done.added.length, 'event')} added'
      '${done.skipped == 0 ? '' : ', ${full(done.skipped)} skipped'}',
      () =>
          undoEventImport(repos, done, message: 'Undid the import of "$_name"'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final events = _events;
    final names = {
      for (final event in events ?? const <IcsEvent>[]) ...event.tags,
    };
    final (order, time24) = ref.watch(
      settingsProvider.select((s) => (s.dateFormat, s.time24)),
    );
    String when(IcsEvent event) {
      final start = event.start.toLocal();
      final day = formatDate(Day.of(start), order);
      final isDay = CalEvent(
        id: '',
        title: '',
        start: event.start,
        end: event.end,
      ).isAllDay;
      return isDay ? day : '$day · ${formatTime(start, time24: time24)}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (events == null)
          Text(
            'An .ics file from Google Calendar, Outlook, Apple Calendar or a '
            'timetable. Events that repeat are added up to a year ahead.',
            style: _quiet(context),
          )
        else ...[
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListRow(
                text: _name,
                sub: count(events.length, 'event'),
                trailing: Btn(
                  'Other file',
                  small: true,
                  onPressed: _busy ? null : _choose,
                ),
              ),
              for (final event in events.take(3))
                ListRow(
                  text: event.title.isEmpty ? 'Untitled event' : event.title,
                  sub: when(event),
                ),
              MoreLine(events.length - 3),
            ],
          ),
          Field(label: 'Tags for every event', child: _tags.picker(setState)),
          if (names.isNotEmpty)
            CheckRow(
              value: _ownTags,
              text: 'Use the categories of the file as tags',
              sub:
                  '${names.take(4).join(', ')}'
                  '${names.length > 4 ? ' + ${names.length - 4} more' : ''}',
              onChanged: (on) => setState(() => _ownTags = on),
            ),
          Text(
            'Events that are in your calendar already are skipped.',
            style: _quiet(context),
          ),
        ],
        if (_done case final done?)
          Semantics(liveRegion: true, child: Text(done)),
        if (_problem case final problem?) Problem(problem),
        Align(
          alignment: Alignment.centerLeft,
          child: events == null
              ? Btn(
                  _busy ? 'Reading the file' : 'Choose a file',
                  primary: true,
                  onPressed: _busy ? null : _choose,
                )
              : Btn(
                  'Import ${count(events.length, 'event')}',
                  primary: true,
                  onPressed: _busy || !_tags.fits ? null : _import,
                ),
        ),
      ],
    );
  }
}

List<IcsEvent>? _read((List<int>, DateTime) work) {
  final (bytes, now) = work;
  return readIcs(
    utf8.decode(bytes, allowMalformed: true),
    from: now.subtract(repeatReach),
    to: now.add(repeatReach),
  );
}

// Subscribe.

class _Subscribe extends ConsumerStatefulWidget {
  const _Subscribe();

  @override
  ConsumerState<_Subscribe> createState() => _SubscribeState();
}

class _SubscribeState extends ConsumerState<_Subscribe> {
  final _link = TextEditingController(), _name = TextEditingController();
  var _tags = _Tags();
  String? _problem;

  @override
  void dispose() {
    _link.dispose();
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final url = feedUrl(_link.text);
    if (url == null) {
      return setState(
        () => _problem = 'Paste a link that starts with webcal:// or https://.',
      );
    }
    final repo = ref.read(calFeedRepoProvider);
    if (ref.read(calFeedsProvider).any((feed) => feedUrl(feed.url) == url)) {
      return setState(() => _problem = 'You follow this calendar already.');
    }
    final name = _name.text.trim().isEmpty ? url.host : _name.text.trim();
    final CalFeed feed;
    try {
      feed = repo.save(
        CalFeed(id: '', name: name, url: '$url', tags: _tags.save(ref)),
        message: 'Subscribed to the calendar "$name"',
      );
    } catch (error) {
      return setState(() => _problem = 'This could not be saved. $error');
    }
    unawaited(ref.read(feedStatesProvider.notifier).download(feed));
    setState(() {
      _problem = null;
      _link.clear();
      _name.clear();
      _tags = _Tags();
    });
  }

  void _remove(CalFeed feed) {
    final repo = ref.read(calFeedRepoProvider);
    final states = ref.read(feedStatesProvider.notifier);
    try {
      repo.delete(
        feed.id,
        message: 'Stopped following the calendar "${feed.name}"',
      );
    } catch (error) {
      return setState(() => _problem = 'This could not be removed. $error');
    }
    states.forget(feed.id);
  }

  String _status(CalFeed feed, FeedState? state) {
    if (state == null || state.at == null && state.problem == null) {
      return 'Downloading';
    }
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    final today = ref.watch(todayProvider);
    final at = state.at;
    final day = at == null ? null : Day.of(at);
    return [
      if (state.problem != null) state.problem!,
      if (at != null)
        '${count(state.events.length, 'event')}, updated '
            '${day == today ? '' : '${formatShortDay(day!, order)}, '}'
            '${formatTime(at, time24: time24)}',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final feeds = ref.watch(calFeedsProvider);
    final states = ref.watch(feedStatesProvider);
    final repo = ref.read(calFeedRepoProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (feeds.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final feed in feeds)
                CheckRow(
                  key: ValueKey(feed.id),
                  value: feed.isOn,
                  text: feed.name,
                  sub: _status(feed, states[feed.id]),
                  onChanged: (on) => repo.save(
                    feed.copyWith(isOn: on),
                    base: feed,
                    message: on
                        ? 'Showed the calendar "${feed.name}"'
                        : 'Hid the calendar "${feed.name}"',
                  ),
                  trailing: Btn(
                    'Remove',
                    small: true,
                    onPressed: () => _remove(feed),
                  ),
                ),
            ],
          ),
        Field(
          label: 'Link to a calendar',
          child: TextInput(
            controller: _link,
            hint: 'webcal:// or https://',
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() => _problem = null),
            onSubmitted: (_) => _add(),
          ),
        ),
        if (_link.text.trim().isNotEmpty) ...[
          Field(
            label: 'Name',
            child: TextInput(
              controller: _name,
              hint: feedUrl(_link.text)?.host ?? 'University timetable',
              onSubmitted: (_) => _add(),
            ),
          ),
          Field(label: 'Tags for its events', child: _tags.picker(setState)),
        ],
        if (_problem case final problem?) Problem(problem),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              'Add calendar',
              primary: true,
              onPressed: _link.text.trim().isEmpty || !_tags.fits ? null : _add,
            ),
            if (feeds.isNotEmpty)
              Btn(
                'Update now',
                onPressed: states.values.any((state) => state.isLoading)
                    ? null
                    : () => ref
                          .read(feedStatesProvider.notifier)
                          .refresh(all: true),
              ),
          ],
        ),
        Text(
          'Your device downloads the calendar itself, when borrd opens and '
          'every 6 hours while it is open. Its events can be seen but not '
          'changed here.',
          style: _quiet(context),
        ),
      ],
    );
  }
}

// Export.

class _Export extends ConsumerStatefulWidget {
  const _Export(this.off);

  final Set<String> off;

  @override
  ConsumerState<_Export> createState() => _ExportState();
}

class _ExportState extends ConsumerState<_Export> {
  /// Null for everything.
  int? _months = 3;
  bool _filtered = false,
      _weekly = true,
      _reviews = false,
      _busy = false,
      _saved = false;
  String? _problem;

  bool _shown(List<String> tags) =>
      !_filtered || !tags.any(widget.off.contains);

  Day get _end {
    final Day today = ref.read(todayProvider);
    return Day(today.year, today.month + (_months ?? 3), today.date);
  }

  List<CalEvent> get _events {
    final from = ref.read(todayProvider).at(0), to = _end.at(0);
    return [
      for (final event in ref.read(calEventsProvider))
        if (_shown(event.tags) &&
            (_months == null || eventsBetween([event], from, to).isNotEmpty))
          event,
    ];
  }

  List<ScheduleBlock> get _blocks => [
    if (_weekly)
      for (final block in ref.read(scheduleBlocksProvider))
        if (_shown(block.tags)) block,
  ];

  /// The planned reviews up to [_end].
  Future<List<CalEvent>> _planned() async {
    final Day today = ref.read(todayProvider);
    final found = <CalEvent>[];
    // Kept for all days, so that the forecast is made once.
    final keep = ref.listenManual(
      dayQueueProvider(today.addDays(1)),
      (_, _) {},
    );
    try {
      for (var day = today; day.compareTo(_end) < 0; day = day.addDays(1)) {
        final plan = ref.read(dayPlanProvider(day));
        for (final item in plan.items.whereType<PlannedReview>()) {
          found.add(
            CalEvent(
              id: 'reviews-${day.key}-${item.part}',
              title: item.part == 0
                  ? 'Reviews · ${reviews(plan.reviewCount)}'
                  : 'Reviews, continued',
              start: item.start,
              end: item.end,
            ),
          );
        }
        // A day takes some time, and the button has to stay alive.
        await Future<void>.delayed(Duration.zero);
        if (!mounted) break;
      }
    } finally {
      keep.close();
    }
    return found;
  }

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _saved = false;
      _problem = null;
    });
    try {
      final events = _events, blocks = _blocks;
      if (_reviews) events.addAll(await _planned());
      if (!mounted) return;
      final text = writeIcs(
        events: events,
        blocks: blocks,
        tagNames: {for (final tag in ref.read(tagsProvider)) tag.id: tag.name},
        now: ref.read(clockProvider).now(),
      );
      _saved = await ref
          .read(filesProvider)
          .save('borrd calendar.ics', utf8.encode(text));
    } on FilesException catch (error) {
      _problem = error.message;
    } catch (_) {
      _problem = 'The file could not be made.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _set(VoidCallback change) => setState(() {
    change();
    _saved = false;
  });

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(calEventsProvider)
      ..watch(scheduleBlocksProvider)
      ..watch(todayProvider);
    final events = _events.length, blocks = _blocks.length;
    final hasBlocks = ref.watch(scheduleBlocksProvider).isNotEmpty;
    final off = [
      for (final tag in ref.watch(tagsProvider))
        if (widget.off.contains(tag.id)) tag,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Field(
          label: 'From today',
          child: Seg<int?>(
            options: const [
              (1, 'Next month'),
              (3, 'Next 3 months'),
              (null, 'All events'),
            ],
            value: _months,
            onChanged: (months) => _set(() => _months = months),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (off.isNotEmpty)
              CheckRow(
                value: _filtered,
                text: 'Only what the calendar shows now',
                trailing: OpensInFull(
                  child: TagChips(
                    ids: [for (final tag in off) tag.id],
                    tags: off,
                    most: 1,
                  ),
                ),
                sub: 'Without the tags that are off',
                onChanged: (on) => _set(() => _filtered = on),
              ),
            if (hasBlocks)
              CheckRow(
                value: _weekly,
                text: 'Weekly schedule',
                sub: 'Repeats every week in the other calendar',
                onChanged: (on) => _set(() => _weekly = on),
              ),
            CheckRow(
              value: _reviews,
              text: 'Planned reviews',
              sub: _months == null
                  ? 'For 3 months, as they are planned now'
                  : 'As they are planned now',
              onChanged: (on) => _set(() => _reviews = on),
            ),
          ],
        ),
        Text(
          [
            count(events, 'event'),
            if (blocks > 0) count(blocks, 'weekly block'),
            if (_reviews) 'planned reviews',
          ].join(' · '),
          style: _quiet(context),
        ),
        if (_problem case final problem?) Problem(problem),
        if (_saved)
          Semantics(
            liveRegion: true,
            child: const Text('Saved. Anyone who has the file can read it.'),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            _busy ? 'Making the file' : 'Export calendar',
            primary: true,
            onPressed: _busy || events + blocks == 0 && !_reviews
                ? null
                : _export,
          ),
        ),
      ],
    );
  }
}

/// Shows an event of a subscription, which cannot be changed.
Future<void> showFeedEvent(
  BuildContext context,
  CalEvent event,
) => showBorrdDialog<void>(
  context,
  title: event.title.trim().isEmpty ? 'Untitled event' : event.title,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final (order, time24) = ref.watch(
        settingsProvider.select((s) => (s.dateFormat, s.time24)),
      );
      final feed = ref.watch(calFeedsProvider).byId(feedOf(event));
      final tags = ref.watch(tagsProvider);
      final first = Day.of(event.start);
      // The end does not belong to it.
      final last = Day.of(
        event.end.isAfter(event.start)
            ? event.end.subtract(const Duration(seconds: 1))
            : event.end,
      );
      String time(DateTime at) => formatTime(at, time24: time24);
      final when = event.isAllDay
          ? [
              formatLongDay(first, order),
              if (last != first) formatLongDay(last, order),
            ].join(' – ')
          : first == last
          ? '${formatLongDay(first, order)}, '
                '${time(event.start)}–${time(event.end)}'
          : '${formatLongDay(first, order)}, ${time(event.start)} – '
                '${formatLongDay(last, order)}, ${time(event.end)}';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(when),
          if (event.tags.any((id) => tags.byId(id) != null))
            TagChips(ids: event.tags, tags: tags),
          if (event.notes.isNotEmpty) Text(event.notes),
          Text(
            'From the calendar "${feed?.name ?? 'removed'}", which can only be '
            'changed where it comes from.',
            style: _quiet(context),
          ),
        ],
      );
    },
  ),
);
